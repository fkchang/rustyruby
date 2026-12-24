require 'json'
require 'time'
require 'timeout'
require_relative '../config'

if CanvasConfig.cultiv?
  bridge_path = File.join(CanvasConfig::ROOT, 'lib/cultiv_fleet/jump_cli.rb')
  begin
    require bridge_path if File.file?(bridge_path)
  rescue LoadError, StandardError => error
    warn "Optional iTerm integration unavailable (#{error.class})"
  end
end

# The optional provider only exposes display fields. A reveal request
# carries the conversation ID, never a command or a client-supplied pane.
class Fleet
  MAX_PULSE_AGE = 10 * 60
  MAX_CENSUS_AGE = 2 * 60 * 60
  LOOKUP_TIMEOUT = 5
  DEFAULT_ROOT = CanvasConfig.cultiv? ? CanvasConfig::FLEET : nil

  def initialize(root: DEFAULT_ROOT, bridge: nil)
    @root, @bridge = root, bridge
  end

  def snapshot
    return {rows: []} unless @root
    pulse, census = sources
    entries = linked(pulse, census.fetch('sessions'))
    rows = entries.map { |entry| entry.except(:pane) }
    result = {rows: rows, checked: pulse['generated_at']}
    unless current?(census, MAX_CENSUS_AGE)
      result[:pane_snapshot] = census.fetch('generated_at')
      rows.each { |row| row[:unverified_pane] = true }
    end
    result
  rescue SystemCallError, JSON::ParserError, ArgumentError, KeyError, TypeError
    {rows: [], error: 'iTerm inventory is unavailable or out of date.'}
  end

  def reveal(id)
    return false unless @root && id.is_a?(String)
    pulse, census = sources
    return false unless current?(census, MAX_CENSUS_AGE)
    entry = linked(pulse, census.fetch('sessions')).find { |item| item[:id] == id }
    return false unless entry
    Timeout.timeout(LOOKUP_TIMEOUT) do
      api = @bridge || CultivFleet::JumpCli
      targets = api.iterm_topology.call.select { |pane| guid(pane[:session_id]) == entry[:pane] }
      targets.one? && api.iterm_raise.call(targets.first.fetch(:session_id)).first == true
    end
  rescue LoadError, StandardError => error
    warn "iTerm reveal failed (#{error.class})"
    false
  end

  private

  def sources
    pulse = read('pulse.json')
    raise ArgumentError unless current?(pulse, MAX_PULSE_AGE)
    census = read('census/latest.json')
    raise ArgumentError if census['live_error']
    raise ArgumentError unless pulse['sessions'].is_a?(Array) && census['sessions'].is_a?(Hash)
    [pulse, census]
  end

  def current?(data, limit)
    Time.now - Time.iso8601(data.fetch('generated_at')) <= limit
  end

  def read(file)
    data = JSON.parse(File.read(File.join(@root, file), encoding: 'UTF-8'))
    raise ArgumentError unless data.is_a?(Hash)
    raise ArgumentError if Time.iso8601(data.fetch('generated_at')) > Time.now
    data
  end

  def guid(value) = value.to_s.split(':').last

  def linked(pulse, census)
    candidates = pulse.fetch('sessions').filter_map do |session|
      next unless session.is_a?(Hash) && session['alive'] && !session['excluded_reason']
      next unless session['cwd'].is_a?(String) && session['session_id'].is_a?(String)
      id = session.fetch('session_id')
      record = census[id]
      next unless record.is_a?(Hash) && session['pid'] && record['pid'] == session['pid']
      next unless record['where'].is_a?(Hash)
      pane = guid(record['where']['iterm_session_id'])
      next if pane.to_s.empty?
      item(session, id, pane)
    end
    candidates.group_by { |row| row[:pane] }.values.filter_map { |group| group.first if group.one? }
  end

  def item(session, id, pane)
    title = [session['name'], session['ai_title'], 'Claude'].find { |name| !name.to_s.empty? }
    {id: id, pane: pane, name: title.to_s[0,100], path: session['cwd'],
     state: session['status'], external: true}
  end
end
