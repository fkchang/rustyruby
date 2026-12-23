require 'minitest/autorun'
require_relative 'server'
require_relative 'hosted/codex'

class CodexTest < Minitest::Test
  def setup
    @home = Dir.mktmpdir('rc-codex')
    @previous = ENV['RUSTYCANVAS_HOME']
    ENV['RUSTYCANVAS_HOME'] = @home
    labels = {'adapter'=>'codex-v1','conversation'=>SecureRandom.uuid}
    @host = HostedTerminal.new(@home, cwd:@home, terminal:{'address'=>'t1','labels'=>labels})
    @layout = Fixture.new.call(chat:[]).except('reply','resolved')
  end

  def teardown
    @view&.close
    ENV['RUSTYCANVAS_HOME'] = @previous
    FileUtils.remove_entry(@home)
  end

  def finish(prompt)
    HostedCodex.complete(@host.journal,'type'=>'agent-turn-complete','turn-id'=>SecureRandom.uuid,'input-messages'=>[prompt],
                        'last-assistant-message'=>'Canvas updated')
  end

  def restore
    @view&.close
    @view = HostedWorkspace.new(@host,monitor:false)
    Timeout.timeout(10) do
      loop do
        state = JSON.parse(@view.state)
        return state if state['chat'].size == @turns * 2
        sleep 0.05
      end
    end
  end

  def test_retried_notifications_are_one_turn
    event = {'type'=>'agent-turn-complete','turn-id'=>'a','input-messages'=>['Hello'],'last-assistant-message'=>'Hi'}
    %w[turn-id input-messages last-assistant-message].each do |key|
      HostedCodex.complete(@host.journal,event.except(key))
    end
    refute File.exist?(@host.journal)
    4.times.map { Thread.new { HostedCodex.complete(@host.journal,event) } }.each(&:value)
    @turns = 1
    state = restore
    assert_equal ['Hello','Hi'],state['chat'].map { |item| item['text'] }
    assert_equal 1,state['trail'].size
    assert_equal 2,File.readlines(@host.journal).size
  end

  def test_codex_cli_configuration_and_private_mcp
    args = HostedCodex.arguments('codex', @host.journal, @host.codex_guide)
    assert_equal 'codex',args.first
    assert_includes args,'forced_login_method="chatgpt"'
    assert_includes args,'model_provider="openai"'
    assert_includes args.find { |a| a.start_with?('mcp_servers.rustycanvas.args=') },@host.journal
    refute_includes args,'exec'
    assert_equal 2,args.grep(/approval_mode="approve"/).size
  end

  def test_publication_before_completion_and_replayed_panel_answer
    Report.append(@host.journal,'published',data:@layout,await_prompt:true)
    finish('Draw two diagrams')
    @turns = 1
    first = restore
    assert_equal 'Codex',first['chat'].last['role']
    assert_equal 1,first['artifacts'].length
    question = first['questions'].fetch(0)
    message = 'My answers — Which diagram should we expand? — Flow'
    Report.append(@host.journal,'answer_requested',request:'one',message:message,
                  answers:[{id:question['id'],choice:'Flow'}])
    Report.append(@host.journal,'published',data:@layout.merge('canvas'=>nil,'questions'=>[]),await_prompt:true)
    finish(message)
    @turns = 2
    state = restore
    assert_equal 'confirmed',state.dig('delivery','status')
    assert_empty state['questions']
    assert_equal 'Flow',state.dig('decided',0,'answer')
    assert_equal 1,state['artifacts'].size
    assert_equal state['decided'],restore['decided']
  end

  def test_decision_evidence_checked_against_current_input
    Report.append(@host.journal,'published',data:@layout.merge('canvas'=>nil),await_prompt:true)
    finish('I prefer Flow')
    id = Decisions.read(@host.journal).open.first['id']
    change = {'id'=>id,'outcome'=>'answered','evidence'=>'Flow'}
    data = @layout.merge('questions'=>[], 'canvas'=>nil,'decisions'=>[change])
    Report.append(@host.journal,'published',data:data,await_prompt:true)
    finish('What are the options?')
    assert_equal 1,Decisions.read(@host.journal).open.size
    Report.append(@host.journal,'published',data:data,await_prompt:true)
    finish('Flow please')
    assert_empty Decisions.read(@host.journal).open
  end
end
