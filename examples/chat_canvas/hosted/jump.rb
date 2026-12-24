require_relative '../config'
require 'json'
require 'open3'
require 'time'

# Guidance is an optional, read-only projection from a trusted local provider.
# Nothing in it can launch, select, approve, park or close a session.
class Guidance
  FIELDS = %w[objective importance urgency expected_return effort deadline recommendation reason].freeze

  def initialize(path = CanvasConfig.guidance)
    @path = path
  end

  def read(now)
    return {} if @path.to_s.empty?
    data = JSON.parse(File.read(@path, 1_048_577))
    return {} unless data['version'] == 1 && Time.iso8601(data.fetch('expires_at')) > now
    data.fetch('sessions').filter_map do |id, value|
      next unless value.is_a?(Hash)
      advice = value.slice(*FIELDS).select { |_,v| v.is_a?(String) && v.size <= 300 }
      [id, advice.merge('source'=>data.fetch('source').to_s[0,80])]
    end.to_h
  rescue StandardError
    {}
  end
end

class Jump
  MATCHER = File.expand_path('../.build/match/target/release/rustyruby_program', __dir__)
  ROOT = CanvasConfig.cultiv? ? CanvasConfig::ROOT : nil
  CENSUS = File.join(CanvasConfig::FLEET,'census/latest.json') if CanvasConfig.cultiv?

  def initialize(root: ROOT, census: (CanvasConfig.cultiv? ? CENSUS : nil), guidance: Guidance.new)
    @guidance, @census = guidance, census
    return unless root && File.file?(File.join(root,'lib/cultiv_fleet/jump.rb'))
    require File.join(root,'lib/cultiv_fleet/jump')
    @efforts = CultivFleet::EffortMap.load(File.join(root,'config/initiative-map.yaml'))
    @rules = YAML.safe_load_file(File.join(root,'config/fleet-census.yaml'))['orchestrator'] || {}
  rescue LoadError, StandardError
    @efforts = nil
  end

  def search(groups, tabs, query, scope)
    now = Time.now
    suggestions = @guidance.read(now)
    ordered = order(groups,tabs,now)
    fields = ordered.map do |row|
      row[:advice] = suggestions[row[:id]]
      case scope
      when 'effort' then [row[:group],row[:effort]]
      when 'all' then [row[:name],row[:group],row[:effort],row[:status],row[:address],row[:path],
                       row[:preview],row[:advice]&.values,row[:artifacts]]
      else [row[:name],row[:group],row[:effort],row[:status],row[:address],row[:path],row[:artifacts]]
      end
    end
    match(ordered,fields,query,scope)
  end

  # Only bounded metadata reaches the native matcher. The full transcript
  # stays out of the search index, including terminal output and tool calls.
  TOPIC_INPUT_LIMIT = 80
  MAX_TERM_LENGTH = 32
  NOISE = %w[about after also agent before brief canvas changed claude code codex
             done from have into just more next please ready request review saved
             session should show that their then these this updated using what when
             where which will with work working would].freeze

  def self.topics(*fields)
    words = fields.flatten.compact.join(' ').downcase.scan(/[[:alpha:]][[:alnum:]_-]{3,}/)
    words = words.reject { |w| w.length > MAX_TERM_LENGTH || NOISE.include?(w) }.first(TOPIC_INPUT_LIMIT)
    return [] if words.empty?
    result, status = Open3.capture2(MATCHER,stdin_data:"\t#{words.join(' ')}\n")
    status.success? ? result.split : []
  rescue SystemCallError
    [] # History remains usable if the optional native scorer is unavailable.
  end

  def history(rows, query)
    fields = rows.map { |r| r.values_at(:name,:group,:tags,:preview,:artifacts,:path) }
    match(rows,fields,query,'history')
  end

  private

  def match(ordered,fields,query,scope)
    words = normalize(query[0,128])
    return ordered if words.empty? || ordered.empty?
    input = fields.map { |values| "#{words}\t#{normalize(values.flatten.compact.join(' '))[0,4096]}\n" }.join
    output, status = Open3.capture2(MATCHER, stdin_data: input)
    scores = output.lines.map { |v| Integer(v) }
    raise 'Jump filter failed' unless status.success? && scores.size == ordered.size
    scores.each_index.reject { |i| scores[i].negative? }.sort_by do |i|
      # An exact tab name or address outranks scattered terms in a path.
      row = ordered[i]
      exact = scope != 'effort' && (normalize(row[:name]) == words || row[:address] == words)
      [exact ? 0 : 1, scores[i], i]
    end.map { |i| ordered[i] }
  end

  def normalize(value) = value.downcase.gsub(/[[:space:]]+/, ' ').strip

  def order(groups,tabs,now)
    enriched = cultiv_rows(tabs,now)
    rows = tabs.map do |tab|
      row, rank = enriched[tab[:id]]
      group = groups.fetch(tab['group'])
      name = tab['name'] || (tab['restricted'] && 'Canvas demo') || row&.dig(:name) || tab[:goal]
      name = "Claude #{tab['address']}" if name.to_s.empty?
      state = tab[:reason] ? 'Needs you' : tab[:status]=='Ready' ? 'Ready' : tab[:status]
      move = tab[:reason] || tab[:decision] || tab[:brief]['next']
      preview = if row
                  row[:preview].join("\n").gsub(/\e\[[0-9;]*m/,'')
                else
                  [name,"Your move: #{move || 'Nothing recorded'}","Goal: #{tab[:goal]}",
                   "Left off: #{tab[:brief]['now']}","Folder: #{tab['path']}"].join("\n")
                end
      {id: tab[:id], name: name, group: group, effort: row&.dig(:effort), path: tab['path'], address: tab['address'],
       preview: preview, status: state, artifacts: tab[:artifacts], needs: !!tab[:reason],
       order: [tab[:blocked] ? 0 : tab[:reason] ? 1 : 2, rank || 0, -tab[:touched].to_f]}
    end
    rows.sort_by { |r| r.delete(:order) }
  end

  # Adapt the pure bin/jump fold in memory. Its join key is a pane GUID;
  # substitute the hosted UUID in a copy, never in the actual census.
  def cultiv_rows(tabs,now)
    return {} unless @efforts
    snapshot = cached_census
    topology, rows = [], []
    tabs.each do |tab|
      id = tab[:id]
      source = snapshot.fetch(id,{})
      brief = tab[:brief]
      name = tab['name'] || source['name'] || tab[:goal]
      topology << {window_id: tab['group'],tab_id: id,session_id: id,title: name}
      idle = tab[:touched].positive? ? (now.to_f-tab[:touched])/3600 : source['idle_h'].to_f
      rows << source.merge('session_id'=>id,'name'=>name,'cwd'=>tab['path'],'idle_h'=>idle,
                           'where'=>{'iterm_session_id'=>id}, 'state'=>tab[:reason] ? 'blocked' : 'idle',
                           'flags'=>tab[:reason] ? ['blocked'] : [], 'recap'=>nil,
                           'status'=>{'what'=>tab[:goal],'left_off'=>brief['now'],'next_step'=>tab[:reason] || brief['next']})
    end
    results = CultivFleet::Jump.rows(topology: topology,census_rows: rows,effort_map: @efforts,rules: @rules,now: now)
    results.each_with_index.to_h { |row,i| [row[:iterm_session_id], [row,i]] }
  rescue StandardError => e
    warn "Jump: using local sessions (#{e.class})"
    {}
  end

  def cached_census
    stamp = File.mtime(@census)
    if stamp != @stamp
      @snapshot = JSON.parse(File.read(@census)).fetch('sessions')
      @stamp = stamp
    end
    @snapshot
  rescue SystemCallError, JSON::ParserError, KeyError
    {}
  end
end
