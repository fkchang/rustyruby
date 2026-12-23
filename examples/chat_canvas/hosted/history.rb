# One entry per parked conversation, kept with the existing atomic layout.
# The journal remains authoritative. A close records no task completion.
module SessionHistory
  private

  def archive(id, reason)
    tab = @layout['tabs'].fetch(id)
    group = group_for(tab)
    @history[id] = history_record(id, tab, group, reason)
    @hot.delete(id)&.close
    @pages.delete(@keys.delete(id))
    @sessions.delete(id)
    @layout['tabs'].delete(id)
    select_after_exit(id, group)
  end

  def history_record(id, tab, group, reason)
    entry = @sessions[id] || SessionIndex.new(archived_host(id,tab))
    entry.refresh
    summary = entry.history(tab['name'])
    summary['thread'] ||= tab['thread']
    tab.except('pid','created','address','run').merge(summary, 'id'=>id, 'workspace'=>group['name'],
                       'folder'=>group['path'], 'closed'=>Time.now.to_f, 'reason'=>reason)
  end

  def select_after_exit(id, group)
    sibling = @layout['tabs'].find { |_,s| s['group'] == group['id'] }&.first
    sibling ? group['last'] = sibling : @layout['groups'].delete(group)
    return unless @layout['selected'] == id

    @layout['selected'] = nil
    target = @sessions.key?(sibling) ? sibling : @sessions.keys.first
    select(target, keep_review:true) if target && @events
  end

  def archived_host(id, tab)
    profile = tab['restricted'] ? 'v2' : HostedTerminal::PROFILES.fetch(tab.fetch('kind','claude'))
    labels = {'conversation'=>id, 'adapter'=>profile}
    HostedTerminal.new(@home, cwd:tab.fetch('path'), core:@core,
                       terminal:{'address'=>tab['address'],'labels'=>labels})
  end

  def history_rows
    @history.values.sort_by { |item| -item['closed'] }.map do |item|
      {id:item['id'], name:item['name'], group:item['workspace'], path:item['path'],
       status:'History', history:true, kind:item['kind'], preview:item['description'],
       artifacts:item['artifacts'], tags:item['tags'], closed:item['closed']}
    end
  end

  def review(id)
    item = @history.fetch(id) { raise ArgumentError, 'This session is no longer in History.' }
    close_review
    host = archived_host(id,item)
    @review = item.slice('id','name','workspace','path','kind','description','tags','reason','closed')
    @review['key'] = SecureRandom.hex(32)
    @review['resume'] = resume_label(item)
    @pages[@review['key']] = CanvasPage.new(HostedWorkspace.new(host,review:true),@review['key'],@origin)
  end

  def close_review
    @pages.delete(@review['key']) if @review
    @review = nil
  end

  def resume_label(item)
    return if item['restricted'] || !File.directory?(item['path'])
    case item['kind']
    when 'claude'
      'Resume Claude' if HostedTerminal.claude_saved?(item['id'])
    when 'codex'
      'Resume Codex' if HostedTerminal.valid_id?(item['thread'])
    when 'shell' then 'New shell here'
    when 'pi'
      root = File.expand_path(ENV.fetch('PI_CODING_AGENT_DIR','~/.pi/agent'))
      id = item['id']
      'Resume Pi' if HostedTerminal.valid_id?(id) && Dir.glob("*/*_#{id}.jsonl", base:File.join(root,'sessions')).any?
    end
  end

  def resume_session(id)
    item = @history.fetch(id) { raise ArgumentError, 'Session is already open or missing.' }
    raise ArgumentError, 'No saved conversation or project available.' unless resume_label(item)
    live = HostedTerminal.discover(@home,core:@core).find { |h| h.id == id }
    host = live || @launcher.new(@home, cwd:item['path'], core:@core, kind:item['kind'],
                                 resume:item['kind']=='shell' ? nil : item)
    group = @layout['groups'].find { |g| g['id'] == item['group'] }
    group ||= make_group(item['workspace'],item['folder']).merge!('id'=>item['group'])
    close_review
    select(add(host,group,item['name']))
  end

  # Recheck the whole selection before the first hangup. Never submit text
  # into a shell or a permission prompt, or signal a PID from saved metadata.
  def end_sessions(request)
    ids = request['group'] ? members(group_for(request)) : [request.fetch('id')]
    runs = request.fetch('runs')
    raise ArgumentError, 'Tabs changed. Review them again.' unless runs.is_a?(Hash) && runs.keys.sort == ids.sort && ids.any?
    @core.connect do |client|
      ids.each { |id| validate_target(client,id,runs[id],request['stop']) }
      selected_last(ids).each { |id| stop_terminal(client, id, runs[id], request['stop']) }
    end
  ensure
    @needs_sync = true
  end

  # Keep the selected pane mounted until its siblings have exited.
  def selected_last(ids)
    ids.sort_by { |id| id == @layout['selected'] ? 1 : 0 }
  end

  def stop_terminal(client, id, run, stop)
    terminal = validate_target(client, id, run, stop)
    result = client.call('terminal.kill', terminal: terminal.fetch('address'))
    raise ArgumentError, 'Terminal still running. Check it before retrying.' unless result['state'] == 'finished'
    archive(id, 'Closed in RustyCanvas')
    save
  end

  def members(group)
    @layout['tabs'].select { |_,t| t['group']==group['id'] }.keys
  end

  def validate_target(client,id,run,stop)
    entry = @sessions.fetch(id) { raise ArgumentError, 'Session no longer active.' }
    t = client.get(entry.host.address)
    tab = @layout['tabs'].fetch(id)
    unless t['state']=='live' && t.dig('labels','workspace')==@home &&
           t.dig('labels','conversation')==id && t['pid']==tab['pid'] &&
           t['created_ms']==tab['created'] && run && run==tab['run']
      raise ArgumentError, 'Terminal changed. Refresh and check the session.'
    end
    entry.refresh
    info = entry.summary
    idle = %w[idle done].include?(t.dig('status','state')) && info[:status]=='Ready' && info[:questions].zero?
    raise ArgumentError, 'Session activity changed. Review before stopping.' unless idle || stop == true
    t
  end
end
