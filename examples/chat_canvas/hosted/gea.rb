require_relative '../config'
require 'json'
require 'open3'
require 'time'

# Read only. Use the scrum master's public fold, never its database. Join on
# full Claude IDs only. No terminal text, session recap or command line crosses
# into the view, the model's context, or the generated iframe.
class Gea
  ROOT = CanvasConfig.cultiv? ? CanvasConfig::ROOT : nil
  FLEET = CanvasConfig.cultiv? ? CanvasConfig::FLEET : nil
  UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/

  def initialize(host)
    @host = host
    @lock = Mutex.new
  end

  def read
    @lock.synchronize do
      # sessions invokes fleet-pulse. Require a fresh pulse so a failed live
      # lookup can never turn an old inventory into a closure recommendation.
      start = Time.now.to_i
      rows = sessions
      pulse = JSON.parse(File.read(File.join(FLEET, 'pulse.json')))
      raise 'No fresh pulse' if Time.iso8601(pulse.fetch('generated_at')).to_i < start
      census = JSON.parse(File.read(File.join(FLEET, 'census/latest.json')))
      terminals = @host.core.connect { |c| c.call('terminal.list').fetch('terminals') }
      self.class.summary(@host.id, rows, pulse, census, terminals)
    end
  rescue StandardError => e
    warn "GEA unavailable (#{e.class})"
    {error: 'Could not verify fleet and scrum data. Refresh to retry.'}
  end

  def sessions
    env = %w[BUNDLE_GEMFILE RUBYOPT RUBYLIB CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID].to_h { |k| [k,nil] }
    Open3.popen2(env, 'bin/scrum-master', 'sessions', '--json', chdir: ROOT, pgroup: true, err: File::NULL) do |input, output, child|
      input.close
      reader = Thread.new { output.read }
      unless child.join(25)
        Process.kill('KILL', -child.pid)
        raise 'Scrum lookup timed out'
      end
      raise 'Scrum lookup failed' unless child.value.success?
      JSON.parse(reader.value)
    end
  end

  def self.summary(current, rows, pulse, census, terminals)
    census_at = Time.iso8601(census.fetch('generated_at'))
    checked = Time.iso8601(pulse.fetch('generated_at'))
    fresh = !census['live_error'] && (0..7200).cover?(checked - census_at)
    live = pulse.fetch('sessions').select { |r| r['alive'] && !r['excluded_reason'] && UUID.match?(r['session_id'].to_s) }
    hosted = terminals.select { |t| t['state'] == 'live' }.to_h { |t| [t.dig('labels','conversation'), t] }
    result = {checked: checked.iso8601, census: census_at.iso8601, fresh: fresh,
              count: live.size, waiting: [], review: [], keep: [], current: nil}
    live.each do |session|
      id = session.fetch('session_id')
      facts = Array(rows[id]).select { |row| row['match'] == 'worker_session' }
      terminal = hosted[id]
      # A reused PID, /clear or /resume can invalidate a terminal label.
      terminal = nil unless terminal && terminal['pid'] == session['pid']
      status = terminal&.dig('status','state')
      last = census.fetch('sessions')[id] || {}
      title = [session['name'], session['ai_title'], facts.first&.dig('task'), File.basename(session['cwd'].to_s)].find { |v| !v.to_s.empty? }
      item = {id: id, name: title.to_s[0,100], project: session['cwd'], terminal: terminal&.fetch('address'),
              task: facts.first&.dig('task'), reason: facts.first&.dig('closable_reason')}
      if id == current
        result[:current] = item.merge(registered: facts.any? { |f| f['registered'] })
        next
      end
      if session['status'] == 'waiting' || status == 'blocked'
        result[:waiting] << item.merge(reason: 'Waiting for input')
        next
      end
      next unless facts.any? && facts.all? { |f| f['closable'] == true && !f['handback_pending'] }
      next unless session['status'] == 'idle' && fresh
      next if terminal && !%w[idle done].include?(status)
      next unless last['pid'] == session['pid'] && last['session_id'] == id
      next unless last.dig('last_handback','status') == 'acked'
      receipt = last.dig('last_handback','id')
      next unless receipt && item[:reason].to_s.start_with?("handback #{receipt} acked ")
      if last['new_work_since_handback'] || (session['idle_h'] && checked - session['idle_h'] * 3600 > census_at)
        result[:keep] << item.merge(reason: 'Activity after handback or census. Review newer work first.')
      elsif last['state'] == 'finished_but_live' && last['new_work_since_handback'] == false
        result[:review] << item
      end
    end
    result
  end
end
