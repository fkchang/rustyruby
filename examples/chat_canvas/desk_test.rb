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

  def test_submitted_browser_feedback_and_echo_belong_to_one_tab
    tab = snapshot['tabs'].first
    note = {'url'=>'http://localhost:3000/', 'text'=>'Test cart', 'selector'=>'#pay', 'tag'=>'button'}
    request = tab.slice('key','run','id').merge('notes'=>[note])
    response = desk_request('POST', '/browser-notes', 'root', JSON.generate(request), @origin)
    id = JSON.parse(response).fetch('request')
    assert_match(/\A[0-9a-f]{16}\z/, id)
    wait_until { snapshot['tabs'].first.dig('browserReceipt','status') == 'pending' }
    record = JSON.parse(File.readlines(@host.journal).last)
    assert_equal id, record['request']
    other = update('new', group:@group, name:'Other')
    Report.append(@host.journal,'prompt',text:record['message'])
    wait_until { snapshot['tabs'].first.dig('browserReceipt','status') == 'confirmed' }
    assert_nil snapshot['tabs'].find { |t| t['id'] == other }['browserReceipt']
  end

  def test_preview_rejects_cross_session_and_old_render_keys
    tab = snapshot['tabs'].first
    request = tab.slice('key','run','id').merge('notes'=>[])
    refute @desk.send_notes(request.merge('run'=>'older'))
    refute @desk.send_notes(request.merge('key'=>'incorrect'))
    update('new',group:@group,name:'Other')
    refute @desk.send_notes(request)
    refute File.exist?(@host.journal)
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

  def test_ligatures_and_gpu_default_on_and_persist_as_booleans
    assert_equal [true,true], snapshot['preferences'].values_at('ligatures','gpu')
    update('preferences', preferences: {'ligatures'=>false,'gpu'=>false})
    %w[ligatures gpu].each do |key|
      assert_raises(ArgumentError) { update('preferences', preferences: {key=>'no'}) }
    end
    @desk.close
    @desk = Desk.new(@dir, @origin, core: @core, launcher: TestHost)
    assert_equal [false,false], snapshot['preferences'].values_at('ligatures','gpu')
  end

  def test_themes_default_to_red_leader_and_reject_unknown_names
    assert_equal ['flight-manual','Default'], snapshot['preferences'].values_at('theme','terminalTheme')
    update('preferences', preferences: {'theme'=>'dark','terminalTheme'=>'Dracula'})
    [{'theme'=>'neon'}, {'theme'=>nil}, {'terminalTheme'=>'neon'}, {'terminalTheme'=>'"><script>'}].each do |bad|
      assert_raises(ArgumentError, bad.inspect) { update('preferences', preferences: bad) }
    end
    @desk.close
    @desk = Desk.new(@dir, @origin, core: @core, launcher: TestHost)
    assert_equal ['dark','Dracula'], snapshot['preferences'].values_at('theme','terminalTheme')
  end

  def test_the_default_terminal_follows_the_app_theme
    page = desk_request('GET', '/canvas', 'root')
    assert_includes page, '<option value="flight-manual" data-terminal="Flight Paper">Red Leader (default)</option>'
    assert_includes page, '<option value="ink" data-terminal="Ink">Ink</option>'
    assert_includes page, '<option value="Default">Default</option><option value="Red Leader">'
    update('preferences', preferences: {'terminalTheme'=>'Dracula'})
    update('preferences', preferences: {'terminalTheme'=>'Default', 'theme'=>'ink'})
    assert_equal ['ink', 'Default'], snapshot['preferences'].values_at('theme', 'terminalTheme')
  end

  def test_every_app_theme_names_a_listed_terminal
    Themes::APP.each do |name, theme|
      assert Themes::TERMINAL.key?(theme[:terminal]), name
      next if %w[system light].include?(name) # These keep the original dark terminal.
      terminal = Themes::TERMINAL[theme[:terminal]]
      assert_equal Themes.scheme(theme[:palette]), Themes.scheme('page'=>terminal['background']), name
    end
  end

  def test_themes_saved_by_another_version_fall_back
    update('preferences', preferences: {'terminalTheme'=>'Dracula'})
    @desk.instance_eval do
      layout = JSON.parse(File.read(@path))
      layout['preferences'].merge!('theme'=>'retired', 'terminalTheme'=>'Retired')
      File.write(@path, JSON.generate(layout))
      load_layout(false)
    end
    assert_equal ['light', 'Default'], snapshot['preferences'].values_at('theme', 'terminalTheme')
    update('preferences', preferences: {'compact'=>true})
  end

  def test_diagram_areas_differ_from_the_paper_behind_them
    names = Themes::DIAGRAM.flat_map { |color, uses| uses.map { |use| [use, color] } }.to_h
    Themes::PALETTES.each do |name, palette|
      refute_equal palette[names['paper']], palette[names['secondary']], name
    end
  end

  def test_every_theme_defines_the_same_valid_colors
    Themes::PALETTES.each do |name, palette|
      assert_equal Themes::LIGHT.keys, palette.keys, name
      palette.each_value { |color| assert_match(/\A#\h{6}(\h\h)?\z/, color) }
    end
    Themes::TERMINAL.each_value do |palette|
      palette.each_value { |color| assert_match(/\A#\h{6}\z/, color) }
    end
  end

  READABLE = {
    'text'=>%w[page chrome sunken hover tint active], 'muted'=>%w[page chrome sunken active tint],
    'accent'=>%w[page chrome sunken tint], 'active-text'=>%w[tint active page hover],
    'on-primary'=>%w[primary primary-hover danger], 'warn-text'=>%w[warn-bg warn-hover sunken page],
    'danger-text'=>%w[danger-bg page], 'masthead-text'=>%w[masthead masthead-hover],
    'fleet-text'=>%w[sunken hover]
  }.freeze
  def test_every_theme_keeps_text_readable
    # Light diagrams keep SlimGraphR's own colors.
    Themes::PALETTES.except('light').each_value do |palette|
      assert_operator contrast(palette, 'attention', 'warn-bg'), :>=, 4.5
      concerns = palette.merge(Themes::CONCERNS.fetch(Themes.scheme(palette)))
      %w[security quality product analysis].each { |name| assert_operator contrast(concerns, name, 'figure'), :>=, 4.5, name }
    end
    Themes::PALETTES.each do |name, palette|
      READABLE.each do |text, surfaces|
        surfaces.each do |surface|
          ratio = contrast(palette, text, surface)
          assert_operator ratio, :>=, 4.5, "#{name}: #{text} on #{surface} is #{ratio.round(2)}:1"
        end
      end
    end
  end
  def test_canvas_receives_the_theme_and_library_colors
    update('preferences', preferences: {'theme'=>'dark'})
    key = snapshot['tabs'].first['key']
    Report.append(@host.journal, 'published', data: Fixture.new.call(chat: []).except('reply', 'resolved'))
    update('select', id: @host.id)
    wait_until { JSON.parse(desk_request('GET', '/state', key))['artifacts'].any? }
    id = JSON.parse(desk_request('GET', '/state', key))['artifacts'].first['id']
    view = desk_request('GET', "/view/#{key}?id=#{id}", '')
    assert_includes view, 'data-theme="dark"'
    assert_includes view, '--sw-text:var(--text)'
    assert_includes view, '--sgr-ink:var(--text)'
    refute_includes view, '/* CANVAS THEMES */'
  end

  def test_code_stays_readable_in_every_added_theme
    replaced = /\.(c|ch|cd|cm|cp|cpf|c1|cs|gl|gt|gh|gu|gr)\b/
    Themes::PALETTES.except('light').each do |name, palette|
      css = Rouge::Themes::Github.mode(Themes.scheme(palette).to_sym).render(scope: 'code')
      css.scan(/([^{}]+)\{([^}]*)\}/m).each do |selector, body|
        color = body[/(?<!-)color: (#\h{6})/, 1]
        next if !color || selector.match?(replaced) || (body.include?('background-color') && selector.include?(' .'))

        colors = {'code'=>color, 'page'=>palette['page']}
        assert_operator contrast(colors, 'code', 'page'), :>=, 4.5, "#{name}: #{selector.strip}"
      end
    end
  end

  def contrast(palette, text, surface)
    dark, light = palette.values_at(text, surface).map { |color| luminance(color) }.sort
    (light + 0.05) / (dark + 0.05)
  end

  def luminance(color)
    red, green, blue = color.scan(/\h\h/).map do |part|
      value = part.hex / 255.0
      value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055)**2.4
    end
    0.2126 * red + 0.7152 * green + 0.0722 * blue
  end

  def test_pages_open_in_the_saved_theme
    update('preferences', preferences: {'theme'=>'dark'})
    key = snapshot['tabs'].first['key']
    assert_includes desk_request('GET', '/canvas', 'root'), 'data-theme="dark"'
    assert_includes desk_request('GET', "/pane/#{key}", key), 'data-theme="dark"'
    scripts = desk_request('GET', "/pane/#{key}", key).scan(/src="(\/[^"]+\.js)"/).flatten
    assert_operator scripts.index('/webgl.js'), :<, scripts.index('/terminal.js')
    assert_includes desk_request('GET', '/webgl.js', key), 'WebglAddon'
    assert_equal 'light', Themes.name('"><script>')
  end

  def test_keyboard_help_and_navigation_load_in_the_hosted_desk
    key = snapshot.fetch('tabs').first.fetch('key')
    desk = Nokogiri::HTML5(desk_request('GET', '/canvas', 'root'))
    assert_includes desk.at_css('#focusButton').text, '⌘⇧F'
    assert_includes desk.at_css('#keyboardHelp').text, 'Ctrl-Tab'
    scripts = desk.css('script[src]').map { |script| script['src'] }
    assert_operator scripts.index('/navigation.js'), :<, scripts.index('/layout.js')
    assert_operator scripts.index('/layout.js'), :<, scripts.index('/jump.js')
    pane = Nokogiri::HTML5(desk_request('GET', "/pane/#{key}", key))
    scripts = pane.css('script[src]').map { |script| script['src'] }
    assert_operator scripts.index('/pane-navigation.js'), :<, scripts.index('/terminal.js')
    assert_equal 'allow-scripts', pane.at_css('#canvas iframe')['sandbox']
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

  def test_browser_feedback_requires_desk_origin_and_a_batch
    assert_raises(WEBrick::HTTPStatus::Forbidden) do
      desk_request('POST', '/browser-notes', 'root', '{}', 'http://localhost:3000')
    end
    response = desk_request('POST', '/browser-notes', 'root', 'null', @origin)
    assert_equal 'Invalid or oversized browser feedback.', JSON.parse(response)['error']
    refute File.exist?(@host.journal)
  end

  def desk_request(method, path, key, body = '', origin = nil)
    server = CanvasPage.new(@desk, 'root', @origin, hosted: true)
    req = WEBrick::HTTPRequest.new(WEBrick::Config::HTTP)
    headers = "Host: 127.0.0.1:4567\r\nX-Workspace: #{key}\r\nContent-Length: #{body.bytesize}"
    headers << "\r\nOrigin: #{origin}" if origin
    req.parse(StringIO.new("#{method} #{path} HTTP/1.1\r\n#{headers}\r\n\r\n#{body}"))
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
