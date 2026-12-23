require 'minitest/autorun'
require_relative 'server'

# Exercise the actual framed transport and session persistence with two
# harmless PTYs sharing one directory. No agent calls or trust dialogs.
class DeskTest < Minitest::Test
  class TestHost < HostedTerminal
    def launch(control)
      labels = {workspace: @home, adapter: PROFILE, conversation: id, project: cwd}
      control.start('/bin/cat', cwd: cwd, labels: labels)
    end
  end

  def setup
    @dir = Dir.mktmpdir('rrdesk', '/tmp')
    @previous = ENV['RUSTYCANVAS_HOME']
    ENV['RUSTYCANVAS_HOME'] = @dir
    name = "rrdesk-#{SecureRandom.hex(5)}"
    @env = {'HC_SESSION'=>name, 'HC_SOCKET'=>nil, 'HC_TERMINAL_ID'=>nil,
            'XDG_STATE_HOME'=>@dir, 'XDG_RUNTIME_DIR'=>@dir, 'XDG_CONFIG_HOME'=>@dir,
            'HOME'=>@dir, 'SHELL'=>'/bin/sh'}
    @core = HerdrCore.new(session: name, env: @env)
    @host = TestHost.new(@dir, core: @core, cwd: @dir)
    @origin = 'http://127.0.0.1:4567'
    @desk = Desk.new(@dir, @origin, core: @core, launcher: TestHost)
    @group = snapshot['groups'].first.fetch('id')
  end

  def teardown
    @desk.close
    system(@env, 'hc', 'server', 'stop', out: File::NULL)
    ENV['RUSTYCANVAS_HOME'] = @previous
    FileUtils.remove_entry(@dir)
  end

  def snapshot = JSON.parse(@desk.snapshot)

  def wait_until
    Timeout.timeout(10) { sleep 0.05 until yield }
  end

  def update(action, **params)
    @desk.update(params.transform_keys(&:to_s).merge('action'=>action))
    snapshot['selected']
  end

  def test_group_and_focus_restore_by_identity
    other = update('new', group: @group, name: 'Review')
    lab = update('create', path: @dir, name: 'Lab')
    assert_equal 3, snapshot['tabs'].size
    assert_equal 2, snapshot['groups'].size
    assert_equal 3, snapshot['tabs'].map { |t| t['id'] }.uniq.length
    update('edit', id: lab, name: 'Moved', group: @group)
    update('rename', group: @group, name: 'Main')
    update('select', id: other)
    before = snapshot
    @desk.close
    @desk = Desk.new(@dir, @origin, core: @core, launcher: TestHost)
    assert_equal before['groups'], snapshot['groups']
    assert_equal other, snapshot['selected']
    assert_equal ['Review','Moved'], snapshot['tabs'].filter_map { |t| t['name'] }
    refute @desk.page(before['tabs'].first['key'])
    assert_raises(ArgumentError) { update('forget', id: other) }
    assert_raises(ArgumentError) { update('remove', group: @group) }
    assert_raises(ArgumentError) { update('select', id: 'missing') }
  end

  def test_terminal_font_accepts_any_safe_family_name
    ['JetBrains Mono', 'SF Mono', 'ヒラギノ角ゴシック', 'x' * 100].each do |font|
      update('preferences', preferences: {'font'=>font})
      assert_equal font, snapshot['preferences']['font']
    end
    unsafe = ['"', "'", '\\', ';', '{', '}', '<', '>', "\n", "\0"].map { |char| "Menlo#{char}" }
    [*unsafe, '', 'x' * 101, nil, 13, ['Menlo']].each do |font|
      error = assert_raises(ArgumentError, font.inspect) { update('preferences', preferences: {'font'=>font}) }
      assert_equal 'Choose a terminal font.', error.message
    end
    assert_equal 'x' * 100, snapshot['preferences']['font']
  end

  def test_ligatures_default_on_and_persist_as_a_boolean
    assert_equal true, snapshot['preferences']['ligatures']
    update('preferences', preferences: {'ligatures'=>false})
    assert_raises(ArgumentError) { update('preferences', preferences: {'ligatures'=>'no'}) }
    @desk.close
    @desk = Desk.new(@dir, @origin, core: @core, launcher: TestHost)
    assert_equal false, snapshot['preferences']['ligatures']
  end

  def test_unselected_decision_and_scoped_routes
    other = update('new', group: @group, name: 'Separate')
    Report.append(@host.journal, 'prompt', text: 'Build a diagram')
    Report.append(@host.journal, 'published', data: Fixture.new.call(chat: []).except('reply','resolved'))
    Report.append(@host.journal, 'stop', text: 'Ready')
    wait_until { snapshot['tabs'].any? { |t| t['decision'] } }
    first, second = snapshot['tabs']
    assert_equal other, snapshot['selected']
    assert_equal 1,first['questions']
    assert_equal 0,second['questions']
    assert_nil second['reason']
    first_page, second_page = [first,second].map { |t| @desk.page(t['key']) }
    refute_same first_page, second_page
    get = ->(path, key) { desk_request('GET', path, key) }
    update('select', id: @host.id)
    assert_empty JSON.parse(get.call('/state',second['key']))['artifacts']
    id = JSON.parse(get.call('/state',first['key']))['artifacts'].first['id']
    assert_includes get.call("/view/#{first['key']}?id=#{id}",''),'sw-tab-panel'
    assert_raises(WEBrick::HTTPStatus::NotFound) { get.call("/view/#{second['key']}?id=#{id}",'') }
    assert_raises(WEBrick::HTTPStatus::NotFound) { get.call('/desk',first['key']) }
    assert_raises(WEBrick::HTTPStatus::NotFound) { get.call('/state','unknown') }
  end
  def test_cold_sessions_keep_identity_without_holding_a_view
    key = snapshot['tabs'].first['key']
    5.times { |n| update('new',group: @group,name: "Lab #{n}") }
    assert_equal 3,snapshot['mounted'].size
    refute @desk.page(key)
    Report.append(@host.journal,'prompt',text:'Investigate loads')
    data = Fixture.new.call(chat: []).except('reply','resolved')
    Report.append(@host.journal,'published',data: data)
    Report.append(@host.journal,'stop',text:'Investigated')
    row = snapshot['tabs'].first
    assert_equal 'Which diagram should we expand?', row['decision']
    assert_nil row['reason']
    assert_equal 1,row['questions']
    assert_nil @desk.page(row['key'])
    assert_equal @host.id,@desk.search('expl sw','all').first[:id]
    refute_includes snapshot['mounted'],@host.id
    update('select',id: @host.id)
    wait_until { snapshot['tabs'].first['questions'] == 1 }
    assert_equal 3,snapshot['mounted'].size
    refute_nil @desk.page(snapshot['tabs'].first['key'])
    refute @desk.page(key)
  end

  def test_shared_feed_reports_ended_cold_tab
    3.times { |n| update('new',group: @group,name: "Lab #{n}") }
    @core.connect do |control|
      control.call('terminal.kill', terminal: @host.address)
    end
    wait_until { snapshot['historyCount'] == 1 }
    assert_equal 3,snapshot['tabs'].size
    assert_equal @host.id,@desk.search('','history').first[:id]
    assert_empty @desk.search('very-unlikely-label-9999','default')
    assert_equal 3,@desk.search('','default').size
  end

end

class DeskTest
  def test_shell_is_a_separate_reattachable_terminal_without_agent_injection
    @desk.close
    @desk = Desk.new(@dir,@origin,core:@core,kind:'shell',project:@dir)
    id = snapshot['selected']
    tab = snapshot['tabs'].find { |t| t['id']==id }
    assert_equal 'shell',tab['kind']
    host = HostedTerminal.discover(@dir,core:@core).find { |h| h.id==id }
    assert_equal [ENV.fetch('SHELL','/bin/zsh'),'-i'],host.arguments
    pid = @core.connect { |client| client.get(host.address).fetch('pid') }
    @desk.close
    @desk = Desk.new(@dir,@origin,core:@core)
    assert_equal id,snapshot['selected']
    assert_equal pid,@core.connect { |client| client.get(host.address).fetch('pid') }
    refute File.exist?(host.journal)
    assert_raises(ArgumentError) { update('new',group:@group,name:'Unregistered',kind:'/bin/echo') }
  end
end

class DeskTest
  def test_close_reopen_history_and_read_only_review
    close_with_pending_question
    reopen_and_find_session
    before = File.binread(@host.journal)
    update('review',id:@host.id)
    key=snapshot.dig('review','key')
    assert_read_only_review(key)
    update('back')
    assert_nil @desk.page(key)
    assert_equal before,File.binread(@host.journal)
    assert_empty @core.connect { |c| c.call('terminal.list')['terminals'] }
  end

  def close_with_pending_question
    data = Fixture.new.call(chat: []).except('reply','resolved')
    Report.append(@host.journal,'prompt',text:'Blue sunset')
    Report.append(@host.journal,'published',data:data)
    Report.append(@host.journal,'stop',text:'Final briefing')
    wait_until { snapshot['tabs'].first['questions'] == 1 }
    tab = snapshot['tabs'].first
    assert_raises(ArgumentError) { update('close',id:@host.id,runs:{@host.id=>'stale'},stop:true) }
    assert_raises(ArgumentError) { update('close',id:@host.id,runs:{@host.id=>tab['run']}) }
    update('close',id:@host.id,runs:{@host.id=>tab['run']},stop:true)
    assert_empty snapshot['tabs']
    assert_empty snapshot['groups']
    assert_equal 1,snapshot['historyCount']
  end

  def reopen_and_find_session
    @desk.close
    @desk = Desk.new(@dir,@origin,core:@core,launcher:TestHost)
    assert_empty snapshot['tabs']
    assert_equal @host.id,@desk.search('flow','history').first[:id]
    assert_equal @host.id,@desk.search('flow','default').first[:id]
  end

  def desk_request(method, path, key)
    server = CanvasPage.new(@desk, 'root', @origin, hosted: true)
    req = WEBrick::HTTPRequest.new(WEBrick::Config::HTTP)
    headers = "Host: 127.0.0.1:4567\r\nX-Workspace: #{key}\r\nContent-Length: 0"
    req.parse(StringIO.new("#{method} #{path} HTTP/1.1\r\n#{headers}\r\n\r\n"))
    res = WEBrick::HTTPResponse.new(WEBrick::Config::HTTP)
    server.serve(req, res)
    res.body
  end

  def assert_read_only_review(key)
    request = ->(method, path) { desk_request(method, path, key) }
    state = JSON.parse(request.call('GET','/state'))
    assert_equal 'Final briefing',state['chat'].last['text']
    assert_includes request.call('GET',"/view/#{key}?id=#{state['artifacts'].first['id']}"),'sw-tab-panel'
    %w[/state /terminal /interact].each do |path|
      assert_raises(WEBrick::HTTPStatus::Forbidden) { request.call('POST',path) }
    end
    %w[/gea /terminal].each do |path|
      assert_raises(WEBrick::HTTPStatus::Forbidden) { request.call('GET',path) }
    end
  end

  def test_native_topic_tags_prefer_repeated_terms
    assert_equal %w[orchard indigo fruit trees], Jump.topics('Indigo orchard', 'Fruit trees orchard apples')
  end

  def test_workspace_close_checks_membership_and_preserves_folder
    first=snapshot['tabs'].first
    File.write(File.join(@dir,'keep'), 'safe')
    update('new',group:@group,name:'Extra')
    assert_raises(ArgumentError) { update('close',group:@group,runs:{first['id']=>first['run']},stop:true) }
    assert_equal 2,snapshot['tabs'].size
    runs=snapshot['tabs'].to_h { |t| [t['id'],t['run']] }
    update('close',group:@group,runs:runs,stop:true)
    assert_equal 'safe',File.read(File.join(@dir,'keep'))
    assert_equal 2,snapshot['historyCount']
    assert_empty snapshot['groups']
  end

  def test_exit_while_detached_without_any_hook
    @desk.close
    @core.connect { |c| c.call('terminal.kill',terminal:@host.address) }
    @desk=Desk.new(@dir,@origin,core:@core,launcher:TestHost)
    assert_empty snapshot['tabs']
    assert_equal 1,snapshot['historyCount']
    assert_equal @host.id,@desk.search('','history').first[:id]
  end
end
