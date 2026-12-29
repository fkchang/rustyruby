require_relative 'workspace'
require_relative 'index'
require_relative 'jump'
require_relative 'history'
require_relative 'themes'

# The layout is local to the viewer. A live session belongs to Herdr. Keep
# both the terminal and the panel bound to their conversation, never to focus.
class Desk
  include SessionHistory
  RECONCILE_SECONDS = 15
  LIMIT = 3
  # The terminal places this name in a quoted CSS value. Any installed family
  # is allowed, but nothing that could end the quote or the declaration.
  FONT = /\A[^\p{Cntrl}"'\\;{}<>]{1,100}\z/
  DEFAULTS = {'font'=>'Menlo', 'size'=>13, 'meta'=>true, 'ligatures'=>true, 'gpu'=>true, 'theme'=>'light', 'terminalTheme'=>'Default', 'reopen'=>'important', 'compact'=>false, 'rightHidden'=>false, 'columns'=>nil, 'rows'=>nil}.freeze

  def initialize(home, origin, first_theme: 'flight-manual', project: nil, kind: nil, core: HostedTerminal.core, launcher: HostedTerminal, jump: Jump.new)
    @jump = jump
    @hot = {}
    @home, @origin, @core, @launcher = home, origin, core, launcher
    @path = File.join(home, 'workspaces.json')
    @mutex = Mutex.new
    @sessions, @pages, @keys = {}, {}, {}
    @lock = File.open(File.join(home, 'workspaces.lock'), 'a', 0o600)
    raise 'The Red Leader workspace is already open.' unless @lock.flock(File::LOCK_EX | File::LOCK_NB)
    first_launch = !File.exist?(@path)
    load_layout(first_launch)
    @layout['preferences']['theme'] = Themes.name(first_theme) if first_launch
    restore_tabs(project, kind, first_launch)
    save
    @events = FleetEvents.new(core, home) { |address, status| report_activity(address, status) }
  rescue StandardError
    close
    raise
  end

  def load_layout(first_launch)
    @layout = first_launch ? {'groups'=>[], 'tabs'=>{}} : JSON.parse(File.read(@path))
    prefs = @layout['preferences'] = DEFAULTS.merge(@layout.fetch('preferences',{}))
    # Another version may have saved a theme that this one does not have.
    prefs['theme'] = Themes.name(prefs['theme'])
    prefs['terminalTheme'] = DEFAULTS['terminalTheme'] unless Themes.terminal?(prefs['terminalTheme'])
    @history = (@layout['history'] ||= {})
  end

  def restore_tabs(project, kind, first_launch)
    hosts = HostedTerminal.discover(@home, core: @core)
    hosts.sort_by { |h| h.profile == HostedTerminal::PROFILE ? 0 : 1 }.each { |h| add(h) }
    (@layout['tabs'].keys - @sessions.keys).each { |id| archive(id,'Exited while detached') }
    if project || kind || (first_launch && hosts.empty?)
      kind ||= 'claude'
      path = File.realpath(project || CanvasConfig.project)
      target = hosts.find { |h| h.cwd == path && h.profile == HostedTerminal::PROFILES.fetch(kind) }
      select(target ? target.id : add(@launcher.new(@home, cwd: path, core: @core, kind: kind)))
    elsif @sessions.any? && !@hot.key?(@layout['selected'])
      select(@sessions.key?(@layout['selected']) ? @layout['selected'] : @sessions.keys.first)
    end
  end

  def report_activity(address, status)
    @mutex.synchronize do
      if address == :snapshot || status&.fetch('state',nil) == 'finished'
        @needs_sync = true
        return
      end
      @sessions.each do |id, index|
        next if address && index.host.address != address
        index.report(status)
        @hot[id]&.report(status)
      end
    end
  end
  private :load_layout, :restore_tabs, :report_activity

  def close
    @events&.close
    @hot.each_value(&:close)
    @lock&.close
  end

  def page(key)
    @mutex.synchronize { @pages[key] }
  end

  # Never infer process exit from a missing hook or an idle status.
  def sync_exits
    return unless @needs_sync || Process.clock_gettime(Process::CLOCK_MONOTONIC) >= @next_sync.to_f
    live = @core.connect { |c| c.call('terminal.list').fetch('terminals') }
    ids = live.filter_map do |t|
      t.dig('labels','conversation') if t['state']=='live' && t.dig('labels','workspace')==@home
    end
    ended = @sessions.keys - ids
    selected_last(ended).each { |id| archive(id,'Terminal exited') }
    save if ended.any?
    @needs_sync = false
    @next_sync = Process.clock_gettime(Process::CLOCK_MONOTONIC) + RECONCILE_SECONDS
  rescue HerdrCore::Error, Timeout::Error, IOError, SystemCallError
    @needs_sync = true
  end

  def theme = Themes.name(@mutex.synchronize { @layout['preferences']['theme'] })

  # A delayed browser callback may belong to a previously selected tab.
  def send_notes(request)
    @mutex.synchronize do
      id = request.fetch('id')
      return false if @review || id != @layout['selected'] || !@hot.key?(id)
      return false unless @keys.fetch(id) == request.fetch('key') && @layout['tabs'].fetch(id)['run'] == request.fetch('run')
      @hot.fetch(id).send_notes(request.fetch('notes'), @origin, @layout['tabs'].fetch(id))
    end
  end

  def snapshot
    @mutex.synchronize do
      sync_exits
      {historyCount:@history.size, lastClosed:@history.keys.last, review:@review, preferences: @layout['preferences'], groups: @layout['groups'], selected: @layout['selected'], mounted: @hot.keys, tabs: rows}.to_json
    end
  end

  def search(query, scope)
    if scope == 'history'
      return @jump.history(@mutex.synchronize { history_rows },query)
    end
    groups, tabs = @mutex.synchronize do
      [@layout['groups'].to_h { |g| [g['id'],g['name']] }, rows.filter_map do |tab|
        entry = @sessions[tab[:id]]
        next unless entry && tab[:status] != 'Session ended'
        tab.merge(brief: entry.brief, touched: entry.touched, artifacts: entry.artifacts)
      end]
    end
    results = @jump.search(groups,tabs,query,scope)
    return results if query.to_s.strip.empty? || !%w[default all].include?(scope)
    results + @jump.history(@mutex.synchronize { history_rows },query)
  end

  def rows
    @layout['tabs'].map do |id, tab|
      index = @sessions[id]
      index&.refresh
      info = @hot[id]&.summary || index&.summary || {status: 'Session ended'}
      guarded = !%w[idle done].include?(index&.reported&.fetch('state',nil)) || info[:status]!='Ready' || info[:questions].to_i.positive?
      tab.merge(info).merge(previewRequest: index&.preview_request, id: id, key: @keys[id], protected: guarded)
    end
  end

  def update(request)
    @mutex.synchronize do
      id = request['id']
      case request.fetch('action')
      when 'preferences'
        prefs = @layout['preferences'].merge(request.fetch('preferences').slice(*DEFAULTS.keys))
        raise ArgumentError, 'Choose a terminal font.' unless prefs['font'].is_a?(String) && FONT.match?(prefs['font'])
        raise ArgumentError, 'Choose a listed app theme.' unless Themes::APP.key?(prefs['theme'])
        raise ArgumentError, 'Choose a listed terminal theme.' unless Themes.terminal?(prefs['terminalTheme'])
        raise ArgumentError, 'Use a size from 11 to 24.' unless prefs['size'].is_a?(Integer) && prefs['size'].between?(11,24)
        raise ArgumentError unless %w[important any manual].include?(prefs['reopen'])
        raise ArgumentError unless %w[meta ligatures gpu compact rightHidden].all? { |key| [true,false].include?(prefs[key]) }
        raise ArgumentError unless %w[columns rows].all? { |k| prefs[k].nil? || (prefs[k].is_a?(Integer) && prefs[k].between?(10,90)) }
        @layout['preferences'] = prefs
      when 'close' then end_sessions(request)
      when 'review' then review(id)
      when 'back' then close_review
      when 'resume' then resume_session(id)
      when 'select'
        select(id)
        @layout['preferences']['rightHidden'] = false if request['reveal'] == true
      when 'new'
        group = group_for(request)
        name = label(request['name'])
        host = @launcher.new(@home, cwd: group['path'], core: @core, kind: request.fetch('kind','claude'))
        select(add(host, group, name))
      when 'create'
        path = request.fetch('path').strip
        raise ArgumentError, 'Choose an existing directory.' unless path.start_with?('/', '~/') && File.directory?(File.expand_path(path))
        name = label(request.fetch('name'))
        folder = File.realpath(File.expand_path(path))
        host = @launcher.new(@home, cwd: folder, core: @core, kind: request.fetch('kind','claude'))
        select(add(host, make_group(name, folder), name))
      when 'rename'
        group_for(request)['name'] = label(request.fetch('name'))
      when 'edit'
        group = group_for(request)
        tab = @layout['tabs'].fetch(id)
        tab['name'] = label(request.fetch('name'))
        tab['group'] = group['id']
        group['last'] = id
      when 'remove'
        group = group_for(request)
        raise ArgumentError, 'Move the tabs first.' if @layout['tabs'].values.any? { |t| t['group'] == group['id'] }
        @layout['groups'].delete(group)
      else
        raise ArgumentError, 'Unknown workspace action.'
      end
      save
    end
  end

  private

  def label(name)
    raise ArgumentError, 'Enter a name of 1 to 80 characters.' unless name.is_a?(String) && name.strip.size.between?(1,80)
    name.strip
  end

  def group_for(request)
    @layout['groups'].find { |g| g['id'] == request.fetch('group') } || raise(ArgumentError, 'Workspace missing.')
  end

  def make_group(name, path)
    group = {'id'=>SecureRandom.uuid, 'name'=>name, 'path'=>path}
    @layout['groups'] << group
    group
  end

  def add(host, group = nil, name = nil)
    id = host.id
    return id if @sessions.key?(id)
    restricted = host.profile == 'v2'
    facts = host.facts || @core.connect { |c| c.get(host.address) }
    previous = @history.delete(id)
    @layout['tabs'][id] ||= begin
      group ||= @layout['groups'].find { |g| g['path'] == host.cwd }
      group ||= make_group(File.basename(host.cwd), host.cwd)
      {'name'=>name || previous&.dig('name'), 'group'=>group.fetch('id')}
    end
    @layout['tabs'][id].merge!('path'=>host.cwd, 'address'=>host.address, 'restricted'=>restricted, 'kind'=>host.kind,
      'pid'=>facts['pid'],'created'=>facts['created_ms'],'run'=>SecureRandom.hex(12))
    @layout['tabs'][id]['thread'] = previous['thread'] if previous && previous['thread']
    @keys[id] = SecureRandom.hex(32)
    @sessions[id] = SessionIndex.new(host)
    @sessions[id].report(facts['status'])
    id
  end

  def select(id, keep_review:false)
    close_review unless keep_review
    raise ArgumentError, 'This terminal is no longer live.' unless @sessions.key?(id)
    tab = @layout['tabs'].fetch(id)
    if @hot.key?(id)
      @hot[id] = @hot.delete(id)
    else
      entry = @sessions.fetch(id)
      session = HostedWorkspace.new(entry.host, monitor: false)
      session.report(entry.reported)
      @hot[id] = session
      @pages[@keys[id]] = CanvasPage.new(session, @keys[id], @origin)
      if @hot.size > LIMIT
        old, dropped = @hot.shift
        @pages.delete(@keys[old])
        @keys[old] = SecureRandom.hex(32)
        dropped.close
      end
    end
    group_for(tab)['last'] = id
    @layout['selected'] = id
  end

  def save
    temporary = "#{@path}.#{Process.pid}.tmp"
    File.write(temporary, JSON.generate(@layout), perm: 0o600)
    File.rename(temporary, @path)
  end
end
