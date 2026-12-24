require 'minitest/autorun'
require_relative 'server'
require_relative 'hosted/workspace'

# This test uses a disposable PTY and never launches or drives a model.
class HostedTest < Minitest::Test
  Host = Struct.new(:core, :address, :journal, :id)
  PROGRAM = <<~'RUBY'
    $stdout.sync = true
    puts 'Ready for test'
    while line = gets
      puts "Received #{line.strip}"
      print "\e]7501;state=working:app=demo\e\\"
      print "\e]7501;state=idle:app=demo\e\\" unless line.include?('pause')
      print "\e]7501;state=blocked:kind=permission:app=demo\e\\" if line.include?('pause')
    end
  RUBY

  def setup
    @dir = Dir.mktmpdir('rrcli','/tmp')
    @previous = ENV['RUSTYCANVAS_HOME']
    ENV['RUSTYCANVAS_HOME'] = @dir
    session = "rrtest-#{SecureRandom.hex(4)}"
    @env = {'HC_SESSION'=>session,'HC_SOCKET'=>nil,'HC_TERMINAL_ID'=>nil,'SHELL'=>'/bin/sh',
            'XDG_STATE_HOME'=>@dir,'XDG_RUNTIME_DIR'=>@dir,'XDG_CONFIG_HOME'=>@dir,'HOME'=>@dir}
    core = HerdrCore.new(session: session, env: @env)
    address = core.connect { |c| c.start(RbConfig.ruby, '-EUTF-8', '-e', PROGRAM, cwd: @dir) }
    @host = Host.new(core,address, File.join(@dir,'hooks.jsonl'), 'fixture')
    @view = HostedWorkspace.new(@host)
  end

  def teardown
    @view&.close
    system(@env,'hc','server','stop',out:File::NULL)
    ENV['RUSTYCANVAS_HOME'] = @previous
    FileUtils.remove_entry(@dir)
  end

  def wait_until
    Timeout.timeout(10) do
      loop do
        return if yield
        sleep 0.05
      end
    end
  end

  def screen_includes(text)
    buffer = ''.b
    wait_until do
      data = @view.terminal.pull
      buffer << Base64.decode64(data[:bytes]) if data[:bytes]
      buffer.include?(text)
    end
  end

  def state = JSON.parse(@view.state)

  def hook(type, **data)
    _, status = Open3.capture2(RbConfig.ruby, 'hosted/report.rb', @host.journal,
      stdin_data: JSON.generate(hook_event_name: type, **data))
    assert status.success?
  end

  # Yields a stream attached to a stand-in for Herdr, a way to send it output and
  # the pipe that carries its replies.
  def with_terminal_stream
    from_app, input = IO.pipe
    output, to_app = IO.pipe
    connection = Struct.new(:framed).new([input, output])
    core = Object.new
    core.define_singleton_method(:connect) { |&block| block.call(connection) }
    stream = TerminalStream.new(core, 'fixture', [100, 40])
    frame = ->(channel, data) { [channel, 0, data.bytesize].pack('L<CL<') + data.b }
    to_app.write(frame.(0, JSON.generate(id: 2, result: {channel: 7})))
    yield stream, ->(*pieces) { to_app.write(pieces.map { |data| frame.(7, data) }.join) }, from_app
  ensure
    stream&.close
    [from_app, input, output, to_app].compact.each(&:close)
  end

  def pulled(stream)
    Base64.strict_decode64(stream.pull.fetch(:bytes, ''))
  end

  def test_terminal_stream_sends_a_whole_redraw_at_once
    with_terminal_stream do |stream, send, from_app|
      send.("\e[?2026hone")
      late = Thread.new { sleep 0.005; send.("two\e[?2026l") }
      assert_equal "\e[?2026honetwo\e[?2026l", pulled(stream)
      late.join
      _, _, size = from_app.read(9).unpack('L<CL<')
      from_app.read(size)
      stream.pull
      # Herdr gets credit back for every byte in the joined reply.
      assert_equal [7, 1, 4, 22], from_app.read(13).unpack('L<CL<L<')
    end
  end

  # Runs one pull with the pieces already waiting, so timing cannot split them.
  def gather(pieces)
    with_terminal_stream do |stream, _, _|
      queue = stream.instance_variable_get(:@bytes)
      pieces.drop(1).each { |piece| queue << piece.b }
      late = Thread.new { sleep 0.005; queue << 'late'.b }
      result = stream.send(:gather, pieces.first)
      late.join
      result
    end
  end

  def test_terminal_stream_finds_update_markers_split_between_pieces
    start, finish = "\e[?2026h", "\e[?2026l"
    (1..7).each do |cut|
      open = [start[0, cut], start[cut..], 'one']
      assert_equal start + 'onelate', gather(open), "start cut at #{cut}"
      assert_equal start + 'one' + finish, gather([*open, finish[0, cut], finish[cut..]]), "end cut at #{cut}"
    end
    assert_equal start + 'late', gather(start.chars)
    assert_equal start + finish, gather((start + finish).chars)
  end

  def test_terminal_stream_limits_the_wait_for_a_missing_end_marker
    with_terminal_stream do |stream, send, _|
      send.("\e[?2026h")
      writing = true
      writer = Thread.new { (send.('x'); sleep 0.005) while writing }
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      watchdog = Thread.new { sleep 2; writing = false }
      text = pulled(stream)
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 1
      assert_match(/\A\e\[\?2026hx+\z/, text)
    ensure
      writing = false
      [writer, watchdog&.kill].compact.each(&:join)
    end
  end

  def test_terminal_stream_leaves_waiting_output_for_the_next_read_when_time_is_up
    with_terminal_stream do |stream, send, _|
      send.('a')
      queue = stream.instance_variable_get(:@bytes)
      Timeout.timeout(2) { sleep 0.001 while queue.empty? }
      %w[b c d].each { |piece| queue << piece.b }
      times = [0, 0.05, 0.2]
      stream.define_singleton_method(:now) { times.shift || 1 }
      assert_equal 'ab', pulled(stream)
      assert_equal 'cd', pulled(stream)
    end
  end

  def test_terminal_stream_keeps_every_byte_of_fragmented_output
    random = Random.new(2026)
    text = Array.new(6000) { ["\e[?2026h", "\e[?2026l", "\e[?20", random.bytes(random.rand(12))].sample(random: random).b }.join
    pieces, at = [], 0
    while at < text.bytesize
      pieces << text.byteslice(at, 1 + random.rand(9))
      at += pieces.last.bytesize
    end
    with_terminal_stream do |stream, send, _|
      writer = Thread.new { pieces.each_slice(50) { |slice| send.(*slice) } }
      received = +''.b
      received << pulled(stream) while received.bytesize < text.bytesize
      writer.join
      assert_equal text, received
    end
  end

  def test_interrupted_turn_recovers_when_herdr_reports_idle
    Report.append(@host.journal, 'working')
    wait_until { state['status'] == 'Claude working' }
    @view.report('state'=>'idle')
    wait_until { state['status'] == 'Ready' }
    @view.close
    @view = HostedWorkspace.new(@host)
    @view.report('state'=>'done')
    wait_until { state['status'] == 'Ready' }
  end

  def test_unconfirmed_delivery_keeps_choice_and_handles_a_late_prompt
    receipt = AnswerDelivery.new
    answers = [{'choice'=>'B','note'=>'please wait'}]
    receipt.start('message'=>'My answers — Q — B please wait','at'=>1,'answers'=>answers)
    assert receipt.expire(22)
    assert_equal 'unconfirmed', receipt.state[:status]
    assert_equal answers,receipt.state[:answers]
    assert_empty receipt.acknowledge('text'=>'I clicked Send')
    assert_equal answers,receipt.acknowledge('text'=>'My answers — Q — B please wait','at'=>23)
    assert_equal 'confirmed',receipt.state[:status]
    assert_empty receipt.acknowledge('text'=>'My answers — Q — B please wait','at'=>24)
  end

  def test_attaching_again_joins_lines_a_narrow_terminal_broke
    line = 'wide' * 30
    @view.attach([200, 30])
    screen_includes('Ready for test')
    @view.terminal.push('bytes'=>Base64.strict_encode64("#{line}\r"))
    screen_includes("Received #{line}")
    @view.attach([50, 30])
    screen_includes("Received #{line}"[0, 50] + "\r\n")
    @view.attach([200, 30])
    screen_includes("Received #{line}")
    assert_raises(ArgumentError) { @view.attach([1, 30]) }
    assert_raises(ArgumentError) { @view.attach('wide') }
  end

  def test_terminal_and_session
    @view.attach([85, 35])
    screen_includes('Ready for test')
    @view.terminal.push('size'=>[92,31])
    @view.terminal.push('bytes'=>Base64.strict_encode64("hello\r"))
    screen_includes('Received hello')
    pid = @host.core.connect { |c| c.get(@host.address).fetch('pid') }
    hook('UserPromptSubmit',prompt: 'Two diagrams')
    wait_until { state['status'] == 'Claude working' }
    @view.close
    @view = nil

    data = Fixture.new.call({chat: []}).except('reply','resolved')
    message = {jsonrpc: '2.0', id: 1, method:'tools/call', params:{name:'publish',arguments:data}}
    output, status = Open3.capture2(RbConfig.ruby, '-EUTF-8', 'hosted/tool.rb', @host.journal, stdin_data: JSON.generate(message))
    assert status.success?
    assert JSON.parse(output).key?('result')
    hook('Stop',last_assistant_message: 'Here are the diagrams.')
    @view = HostedWorkspace.new(@host)
    @view.attach([85, 35])
    screen_includes('Received hello')
    @host.core.connect do |c|
      assert_equal pid,c.get(@host.address).fetch('pid')
    end
    wait_until { !state['questions'].empty? }
    assert_equal 'Flow', state['brief']['now']
    assert_equal 2, @view.artifact(state['artifacts'].first['id']).scan('data-sw-mermaid-code').size
    assert_equal %w[progress canvas], state['trail'].map { |entry| entry['kind'] }
    assert_equal state['artifacts'].first['id'], state['trail'].last['artifact']
    assert_equal 1, state['findings'].size
    wait_until { state['status'] == 'Ready' }
    question = state['questions'].first
    assert @view.submit('answers'=>[{'id'=>question['id'],'choice'=>'Flow','note'=>'expand'}])
    screen_includes('Received My answers')
    wait_until { state.dig('delivery','status') == 'pending' }
    assert_empty state['decided']
    assert_equal 1, state['questions'].length
    refute @view.submit('answers'=>[{'id'=>question['id'],'choice'=>'Flow'}])
    hook('UserPromptSubmit', prompt: "My answers — #{question['question']} — Flow expand")
    wait_until { state['decided'].size == 1 }
    assert_equal 'confirmed', state.dig('delivery','status')
    assert_equal 'Flow expand', state['decided'].first['answer']
    assert_equal question['id'],state.dig('trail',0,'decision')
    assert_empty state['questions']
    @view.terminal.push('bytes'=>Base64.strict_encode64("pause\r"))
    wait_until { state['status'] == 'Waiting for permission in Claude' }
    refute @view.submit('answers'=>[{'id'=>question['id'],'choice'=>'Flow'}])
  end
end

class NormalProfileTest < Minitest::Test
  def test_cli_keeps_user_configuration
    host = HostedTerminal.allocate
    host.instance_variable_set(:@id,SecureRandom.uuid)
    host.instance_variable_set(:@journal,'/tmp/unused')
    args = host.arguments
    %w[--strict-mcp-config --no-chrome --tools --setting-sources --safe-mode --bare --permission-mode --dangerously-skip-permissions].each do |flag|
      refute_includes args,flag
    end
    assert_equal ['rustycanvas'],JSON.parse(args.fetch(args.index('--mcp-config')+1)).fetch('mcpServers').keys
    assert_includes JSON.parse(args.fetch(args.index('--settings')+1)).fetch('hooks').keys,'Stop'
    assert_equal %w[mcp__rustycanvas__publish mcp__rustycanvas__inspect_canvas],args.fetch(args.index('--allowedTools')+1).split(',')
  end
end

class GeaTest < Minitest::Test
  def setup
    @id = SecureRandom.uuid
    @session = {'session_id'=>@id, 'pid'=>123, 'alive'=>true, 'status'=>'idle','idle_h'=>3.2}
    @pulse = {'generated_at'=>Time.now.iso8601, 'sessions'=>[@session]}
    @row = {'match'=>'worker_session','closable'=>true,'closable_reason'=>'handback 7 acked and the session is idle'}
    @facts = {@id=>[@row]}
    @entry = @session.merge('state'=>'finished_but_live', 'new_work_since_handback'=>false,
                           'last_handback'=>{'id'=>7,'status'=>'acked'})
    @census = {'generated_at'=>(Time.now-600).iso8601, 'sessions'=>{@id=>@entry}}
  end

  def review(current: nil, terminals: [])
    Gea.summary(current, @facts, @pulse, @census, terminals)
  end

  def test_requires_both_sources_and_no_new_work
    assert_equal [@id],review[:review].map { |row| row[:id] }
    assert_empty review(current: @id)[:review]
    @entry['new_work_since_handback'] = true
    assert_empty review[:review]
    assert_equal 1,review[:keep].size
    @entry['new_work_since_handback'] = false
    @session['idle_h'] = 0.01
    assert_empty review[:review]
  end

  def test_no_guess_no_pending_or_old_evidence
    @row['match'] = 'name_guess'
    assert_empty review[:review]
    @row['match'] = 'worker_session'
    @row['handback_pending'] = true
    assert_empty review[:review]
    @row['handback_pending'] = false
    @entry['last_handback']['id'] = 8
    assert_empty review[:review]
    @entry['last_handback']['id'] = 7
    @census['generated_at'] = (Time.now-7205).iso8601
    assert_empty review[:review]
    refute review[:fresh]
  end

  def test_blocked_and_working_win_over_a_close_hint
    terminal = {'state'=>'live','address'=>'t1','pid'=>123,'labels'=>{'conversation'=>@id},'status'=>{'state'=>'blocked'}}
    assert_empty review(terminals:[terminal])[:review]
    assert_equal 1,review(terminals:[terminal])[:waiting].size
    terminal['status']['state'] = 'working'
    assert_empty review(terminals:[terminal])[:review]
  end
end

class HostedTest
  def test_abandoned_answer_and_manual_chat_reconcile_after_restart
    data = Fixture.new.call(chat: []).except('reply','resolved').merge('canvas'=>nil)
    data['questions'][0]['question'] = 'What does Brandon need the sandbox for?'
    Report.append(@host.journal,'prompt',text:'Sandbox')
    Report.append(@host.journal,'published',data:data)
    Report.append(@host.journal,'stop',text:'Which one?')
    wait_until { state['questions'].any? }
    id = state['questions'].first['id']
    index = SessionIndex.new(@host)
    Report.append(@host.journal,'answer_requested',request:'1',message:'My answers — missing',
                  answers:[{id:id, choice:'Flow'}])
    Report.append(@host.journal,'answer_failed',request:'1')
    hook('UserPromptSubmit',prompt:'I clicked send')
    Report.append(@host.journal,'published',data:data.merge('questions'=>[],
      'decisions'=>[{'id'=>id,'outcome'=>'answered','evidence'=>'developer sandbox'}]))
    Report.append(@host.journal,'stop',text:'Please confirm.')
    wait_until { state['questions'].first&.fetch('review',false) }
    index.refresh
    assert_nil index.summary[:reason]
    assert_nil @view.summary[:reason]
    assert_equal index.summary[:decision],@view.summary[:decision]
    assert_equal 'unconfirmed',state.dig('delivery','status')
    assert @view.submit('decision'=>id,'action'=>'snooze')
    wait_until { @view.summary[:questions].zero? }
    index.refresh
    assert_equal 0,index.summary[:questions]
    hook('UserPromptSubmit',prompt:'Local development')
    Report.append(@host.journal,'stop',text:'I will prepare the instructions.')
    wait_until { @view.summary[:questions] == 1 }
    assert @view.submit('decision'=>id,'action'=>'answered')
    wait_until { state['questions'].empty? }
    assert_nil state['delivery']
    @view.close
    @view = HostedWorkspace.new(@host)
    assert_equal 'Already answered in chat',state.dig('decided',0,'answer')
    entries = state['trail'].select { |item| item['kind']=='decision' }
    assert_equal [id],entries.map { |item| item['decision'] }
    assert_equal 'You',entries.first['actor']
    assert_equal 'answered',entries.first['outcome']
    refute @view.submit('decision'=>id,'action'=>'dismissed')
    index.refresh
    assert_equal 0,index.summary[:questions]
    assert_equal 3,File.readlines(@host.journal).count { |line| JSON.parse(line)['type']=='prompt' }
    @view.report('state'=>'blocked','kind'=>'permission')
    assert @view.summary[:blocked]
  end

  def test_agent_resolves_explicit_chat_answer_in_both_views
    data = Fixture.new.call(chat: []).except('reply','resolved').merge('canvas'=>nil)
    Report.append(@host.journal,'published',data:data)
    Report.append(@host.journal,'stop',text:'Which diagram?')
    wait_until { state['questions'].any? }
    id = state['questions'].first['id']
    hint = Open3.capture2(RbConfig.ruby,'-EUTF-8','hosted/report.rb',@host.journal,
      stdin_data: JSON.generate(hook_event_name:'UserPromptSubmit',prompt:'Expand Timing please')).first
    assert_includes hint,id
    data.merge!('questions'=>[], 'decisions'=>[{'id'=>id,'outcome'=>'answered','evidence'=>'Timing'}])
    msg = {jsonrpc:'2.0',id:1,method:'tools/call',params:{name:'publish',arguments:data}}
    output = Open3.capture2(RbConfig.ruby,'-EUTF-8','hosted/tool.rb',@host.journal,stdin_data:JSON.generate(msg)).first
    assert JSON.parse(output).key?('result')
    hook('Stop',last_assistant_message:'Expanded.')
    wait_until { state['decided'].any? }
    assert_equal 'agent',state.dig('decided',0,'source')
    assert_equal 'Answered in chat · Timing',state.dig('decided',0,'answer')
    index = SessionIndex.new(@host)
    index.refresh
    assert_equal 0,index.summary[:questions]
    assert_empty state['questions']
  end
end
