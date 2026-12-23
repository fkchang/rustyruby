require 'minitest/autorun'
require 'stringio'
require_relative 'server'

class ReaderTest < Minitest::Test
  def test_native_reader_reports_progress_before_reply_without_exposing_content
    Open3.popen2(CanvasAgent::READER) do |input, output, reader|
      input.puts JSON.generate(type:'thread.started', thread_id:'private')
      input.puts JSON.generate(type:'item.started', item:{type:'reasoning', text:'private'})
      input.puts JSON.generate(type:'turn.started')
      Timeout.timeout(3) do
        assert_equal "thread.started\n", output.gets
        assert_equal "turn.started\n", output.gets
      end
      input.close
      assert_empty output.read
      assert reader.value.success?
    end
  end

  def test_compiled_reader_agrees_with_ruby
    message = {type:'item.completed',item:{type:'agent_message',text:'{"reply":"Café — 茶"}'}}
    tool = {type:'item.started',item:{type:'command_execution'}}
    done = {type:'turn.completed'}
    [[message,done], [message], [tool,message,done], [message,message,done], [{type:'error'},message,done]].each do |events|
      data = events.map(&:to_json).join("\n")
      ruby = IO.popen([RbConfig.ruby, '-EUTF-8', 'turn.rb'], 'r+') do |io|
        io.write(data)
        io.close_write
        io.read
      end
      native, status = Open3.capture2(CanvasAgent::READER, stdin_data: data)
      assert status.success?
      assert_equal ruby, native
      assert_equal events.length == 2 ? message[:item][:text] : '', native.strip
    end
  end
end

class RendererTest < Minitest::Test
  def test_real_streamweaver
    html = Renderer.new.call(Fixture.new.call({chat: []})['canvas']['dsl'], {'amount'=>'17'})
    assert_equal 3, html.scan(/class="sw-tab-panel"/).length
    assert_equal 2, html.scan(/data-sw-mermaid-code=/).length
    assert_includes html, 'data-chart='
    assert_includes html, 'Total: 34'
    assert_includes html, 'data-initial="17"'
    refute_match(/<script|x-init|hx-post|@click/, html)
  end

  def test_render_process_cannot_read_or_write_workspace_files_or_start_commands
    Dir.mktmpdir do |dir|
      file = File.join(dir,'probe')
      File.write(file,'private')
      dsl = <<~RUBY
        probes = [
          -> { File.read(#{file.dump}) },
          -> { File.write(#{file.dump}, 'changed') },
          -> { Process.spawn('/usr/bin/true') },
          -> { TCPSocket.new('127.0.0.1', 1) }
        ]
        probes.each do |probe|
          begin
            probe.call
            text 'allowed'
          rescue Errno::EPERM, Errno::EACCES
            text 'denied'
          end
        end
      RUBY
      html = Renderer.new.call(dsl)
      assert_equal 4, html.scan('denied').size
      assert_equal 'private', File.read(file)
    end
  end

  def test_no_executable_markup_or_navigation
    html = Renderer.new.clean('<script>bad()</script><img src="file:///x"><a href="https://example.org" onclick="bad()">text</a>')
    assert_equal '<a>text</a>', html
    assert_raises(Renderer::Invalid) { Renderer.new.call('header2(') }
  end
end

class WorkspaceTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir
    @previous = ENV['RUSTYCANVAS_HOME']
    ENV['RUSTYCANVAS_HOME'] = @dir
    @requests, @results = Queue.new, Queue.new
    @agent = lambda { |request| @requests << request; @results.pop }
    @workspace = Workspace.new(@agent, renderer: ->(dsl) { dsl })
  end

  def teardown
    @workspace.close
    ENV['RUSTYCANVAS_HOME'] = @previous
    FileUtils.remove_entry(@dir)
  end

  def state = JSON.parse(@workspace.state)
  def complete
    @results << Fixture.new.call({chat: []})
    assert @workspace.thread.join(3)
  end

  def test_tabs_replay_and_answers
    @workspace.submit('message'=>'Build a guide')
    refute @workspace.submit('message'=>'duplicate')
    assert_equal 'Thinking', state['status']
    complete
    before = state
    assert_equal 2, before['chat'].size
    %w[brief findings questions artifacts trail].each { |key| refute_empty before[key] }
    @workspace.close
    @workspace = Workspace.new(@agent)
    assert_equal before, state
    id = before['questions'].first['id']
    response = {'answers'=>[{'id'=>id,'choice'=>'Flow','note'=>'Include details'}]}
    assert @workspace.submit(response)
    @requests.pop
    context = @requests.pop
    assert_equal 2, context[:chat].size
    assert_equal 'Flow', context[:canvas]['title']
    assert_includes context[:message], 'Include details'
    reply = Fixture.new.call(context)
    reply['canvas'] = nil
    @results << reply
    assert @workspace.thread.join(3)
    assert_equal before['artifacts'], state['artifacts']
    assert_empty state['questions']
    assert_equal 'Flow Include details', state['decided'].first['answer']
    assert_raises(ArgumentError) { @workspace.submit(response) }
  end

  def test_live_stages_do_not_change_replayed_ids
    @workspace.close
    agent = lambda do |context, &update|
      update.call('Waiting for Codex reply')
      @requests << context
      @results.pop
    end
    @workspace = Workspace.new(agent, renderer: ->(dsl) { dsl })
    @workspace.submit('message'=>'Build a diagram')
    @requests.pop
    assert_equal 'Waiting for Codex reply', state['status']
    assert state['started']
    refute state['finished']
    complete
    before = state
    assert before['finished']
    @workspace.close
    @workspace = Workspace.new(@agent)
    assert_equal before.except('version'), state.except('version')
  end

  def test_interrupted_session_does_not_resend
    @workspace.submit('message'=>'hello')
    @requests.pop
    @workspace.close
    @workspace = Workspace.new(@agent)
    assert_match(/interrupted/,state['error'])
    assert @requests.empty?
  end

  def test_origin_and_session_guards
    origin = 'http://127.0.0.1:5555'
    page = CanvasPage.new(@workspace,'test',origin)
    request = lambda do |token,from|
      req = WEBrick::HTTPRequest.new(WEBrick::Config::HTTP)
      res = WEBrick::HTTPResponse.new(WEBrick::Config::HTTP)
      data = JSON.generate(message:'hello')
      req.parse(StringIO.new("POST /state HTTP/1.1\r\nHost: 127.0.0.1:5555\r\nOrigin: #{from}\r\n" \
        "X-Workspace: #{token}\r\nContent-Type: application/json\r\nContent-Length: #{data.bytesize}\r\n\r\n#{data}"))
      page.serve(req,res)
      res.status
    end
    assert_raises(WEBrick::HTTPStatus::NotFound) { request.call('wrong',origin) }
    assert_raises(WEBrick::HTTPStatus::Forbidden) { request.call('test','null') }
    assert_equal 200,request.call('test',origin)
    assert_equal 409,request.call('test',origin)
  end
end
