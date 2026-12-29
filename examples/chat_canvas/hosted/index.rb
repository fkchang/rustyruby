require_relative 'decisions'
require_relative 'terminal'
require_relative 'jump'

# One incremental cursor per conversation. No PTY, full chat, HTML or DSL
# is retained here. Only a mounted workspace needs a full journal projection.
class SessionIndex
  REPLY_LIMIT = 240
  DESCRIPTION_LIMIT = 700
  attr_reader :preview_request, :host, :reported, :touched, :brief, :artifacts

  def initialize(host)
    @host = host
    @decisions = Decisions.new
    @reader = Journal::Lines.new(host.journal, strict: true)
    @artifacts = []
    @brief = {}
    @touched = 0
  end

  def report(status)
    @reported = status
  end

  def refresh
    @reader.more.each do |row|
      @touched = row['at']
      @decisions.apply(row)
      case row['type']
      when 'preview_request'
        @preview_request = row.slice('url','at')
      when 'prompt'
        @goal ||= row['text'].to_s[0,90]
        @working = true
        @waiting = false
      when 'blocked' then @waiting = true
      when 'working' then @working = true; @waiting = false
      when 'published'
        data = row.fetch('data')
        @brief = data['brief'] || {}
        @artifacts = (@artifacts + [data.dig('canvas','title')]).last(8) if data['canvas']
      when 'stop'
        @last_reply = row['text'].to_s[0,REPLY_LIMIT]
        @thread = row['codex_thread'] if HostedTerminal.valid_id?(row['codex_thread'])
        @working = @waiting = false
      when 'ended'
        @working = @waiting = false
      end
    end
  rescue JSON::ParserError, Journal::Error, SystemCallError
    @reported = {'state'=>'unknown'}
  end

  def history(name = nil)
    title = @brief['goal'].to_s.strip
    title = @goal.to_s.strip if title.empty?
    title = @artifacts.last.to_s if title.empty?
    title = "#{HostedTerminal.name_for(@host)} · #{File.basename(@host.cwd)}" if title.empty?
    context = [@brief['changed'],@brief['next']].compact.reject(&:empty?)
    context = [@last_reply].compact if context.empty?
    tags = [HostedTerminal.name_for(@host),File.basename(@host.cwd)]
    tags += Jump.topics(name, title, @artifacts, context)
    {'name'=>name || title[0,90], 'description'=>([title]+context).uniq.join("\n")[0,DESCRIPTION_LIMIT],
     'artifacts'=>@artifacts, 'thread'=>@thread, 'tags'=>tags.uniq}
  end

  def summary
    state = @reported&.fetch('state',nil)
    name = HostedTerminal.name_for(@host)
    status = case state
             when 'blocked' then "Waiting for #{@reported['kind'] || 'input'} in #{name}"
             when 'working' then "#{name} working"
             when 'error' then "Check #{name} terminal"
             when 'finished' then 'Session ended'
             when 'unknown' then 'Status unavailable'
             else
               if @waiting && !%w[done idle].include?(state)
                 "Waiting for permission in #{name}"
               elsif @working && (!%w[idle done].include?(state) || Time.now.to_f - @touched < 3) then "#{name} working"
               else 'Ready'
               end
             end
    blocked = status.start_with?('Waiting for ')
    reason = blocked || state == 'error' ? status : nil
    {status: status, blocked: blocked, reason: state == 'finished' ? nil : reason,
     questions: @decisions.visible.size, decision: @decisions.visible.first&.dig('question'), goal: (@brief['goal'] || @goal).to_s[0,90]}
  end
end

# One Herdr subscription, including future terminals. Snapshots repair gaps.
class FleetEvents
  def initialize(core, home, &report)
    @thread = Thread.new do
      loop do
        core.connect do |client|
          initial = client.call('events.subscribe', labels: {workspace: home})
          snapshot(initial, &report)
          loop do
            message = client.receive
            params = message.fetch('params')
            case message['method']
            when 'missed' then snapshot(params, &report)
            when 'event'
              case params['type']
              when 'status','created','restarted'
                report.call(params['terminal'],params.dig('data','status'))
              when 'finished','lost','removed'
                report.call(params['terminal'],{'state'=>'finished'})
              end
            end
          end
        end
      rescue HerdrCore::Error, IOError, SystemCallError, Timeout::Error, JSON::ParserError
        report.call(nil,{'state'=>'unknown'})
        sleep 2
      end
    end
  end

  def snapshot(data)
    yield :snapshot,nil
    data.fetch('terminals').each do |t|
      yield t['address'], t['state']=='live' ? t['status'] : {'state'=>'finished'}
    end
  end

  def close
    @thread.kill.join
  end
end
