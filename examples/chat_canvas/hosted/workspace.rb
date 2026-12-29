require_relative '../session'
require_relative 'terminal'
require_relative 'stream'
require_relative 'report'
require_relative 'decisions'
require_relative 'gea'
require_relative 'preview_notes'

# The agent owns the conversation. Its hooks and the display-only MCP tool
# append events even while the desktop is detached. Cache one projection per
# journal row, so a reconnect never executes an old fragment or resends input.
class HostedWorkspace < Workspace
  attr_reader :gea

  def initialize(host, renderer: Renderer.new, monitor: true, review: false)
    @review = review
    @host = host
    @gea = Gea.new(host)
    @decisions = Decisions.new
    @delivery = @decisions.delivery
    @cursor = 0
    @pending = {}
    @reported = nil
    super(host, renderer: renderer, id: "view-#{host.id}", resume_live: true, review: review)
    @open = @decisions.open
    @stream_lock = Mutex.new
    return review_tail if review
    @thread = Thread.new { follow }
    @monitor = Thread.new { monitor_terminal } if monitor
  end

  # A cold tab may have exited without rendering the final rows.
  # Only replay saved output. Never execute historical Ruby.
  def review_tail
    Journal::Lines.new(@host.journal, strict: true).more.drop(@cursor).each do |row|
      apply('type'=>'host', 'row'=>row, 'ts'=>Time.at(row['at']).utc.iso8601(3))
    end
    @status = 'History'
    @error = nil
  end
  private :review_tail

  def agent_name = HostedTerminal.name_for(@host)

  def review? = @review

  def terminal
    raise ArgumentError if review?
    @stream_lock.synchronize do
      raise IOError, 'Detached' if @detached || !@terminal
      @terminal
    end
  end

  # Replaces the previous stream, which ends without touching the process.
  def attach(size)
    raise ArgumentError if review?
    TerminalStream.check(size)
    @stream_lock.synchronize do
      raise IOError, 'Detached' if @detached
      @terminal&.close
      @terminal = TerminalStream.new(@host.core, @host.address, size)
    end
  end

  def summary
    @mutex.synchronize do
      status = display_status
      blocked = status.start_with?('Waiting for ')
      ended = status == 'Session ended'
      reason = if blocked
                 status
               elsif status == "Check #{agent_name} terminal"
                 status
               elsif !ended && @error
                 @error
               end
      {status: status, reason: reason, blocked: blocked, questions: @decisions.visible.size, decision: @decisions.visible.first&.dig('question'),
       browserReceipt: @delivery.browser_receipt, goal: @brief&.fetch('goal', nil).to_s[0,90], version: @version}
    end
  end

  def close
    @monitor&.kill&.join
    @stream_lock.synchronize do
      @detached = true
      @terminal&.close
    end
    super
  end

  def submit(request)
    return false if review? || agent_name == 'Shell'
    if request.key?('decision')
      return @mutex.synchronize do
        action = request.fetch('action')
        raise ArgumentError unless (Decisions::MANUAL.keys + %w[snooze restore]).include?(action)
        next false if @sending || @delivery.pending?
        next false unless @open.any? { |q| q['id'] == request['decision'] }
        Report.append(@host.journal, 'decision', id: request['decision'], action: action)
        true
      end
    end
    answers = request.fetch('answers')
    attempt = @mutex.synchronize do
      return false unless display_status == 'Ready' && !@sending && !@delivery.pending?
      raise ArgumentError unless answers.is_a?(Array) && answers.any? && answers.uniq { |a| a.fetch('id') }.size == answers.size
      lines = answers.map do |a|
        q = @open.find { |item| item['id'] == a['id'] }
        raise ArgumentError unless q && !q['snoozed'] && q['options'].include?(a['choice'])
        a['question'] = q['question']
        note = a['note'].to_s.strip
        raise ArgumentError if note.size > 1000
        "#{q['question']} — #{a['choice']} #{note}".strip
      end
      message = "My answers — " + lines.join(" / ").gsub(/[[:cntrl:]]/, ' ')
      row = {message: message, answers: answers, request: SecureRandom.hex(8)}
      Report.append(@host.journal, 'answer_requested', **row)
      @sending = row[:request]
      row
    end
    deliver(attempt)
  end

  def send_notes(notes, origin, tab)
    return false if review? || agent_name == 'Shell' || @host.profile == 'v2'
    attempt = @mutex.synchronize do
      return false unless display_status == 'Ready' && !@sending && !@delivery.pending?
      id = SecureRandom.hex(8)
      message = PreviewNotes.new(@host, origin).message(notes, id)
      row = {message: message, answers: [], request: id, browser: true}
      Report.append(@host.journal, 'answer_requested', **row)
      @sending = row[:request]
      row
    end
    deliver(attempt, tab)
    attempt[:request]
  end

  private

  def verify_destination(terminal, tab)
    identity = terminal.dig('labels','conversation')
    if tab && (identity != @host.id || terminal.dig('labels','workspace') != File.dirname(@host.journal) ||
               terminal['pid'] != tab['pid'] || terminal['created_ms'] != tab['created'])
      raise HerdrCore::Error, 'Conversation changed'
    end
    if terminal['state'] != 'live' || (identity && identity != @host.id) ||
       %w[working blocked error].include?(terminal.dig('status','state'))
      raise HerdrCore::Error, 'Terminal unavailable'
    end
  end

  def deliver(attempt, tab = nil)
    begin
      @host.core.connect do |client|
        verify_destination(client.get(@host.address), tab)
        client.submit(@host.address, attempt.fetch(:message))
      end
    rescue HerdrCore::Error, Timeout::Error, IOError, SystemCallError => e
      warn "Answer transport unconfirmed (#{e.class})"
      Report.append(@host.journal, 'answer_failed', request: attempt.fetch(:request))
    end
    true
  end

  def reconcile
    @mutex.synchronize do
      # Codex echoes input only at turn completion, possibly minutes later.
      awaiting_codex = agent_name == 'Codex' && %w[working blocked].include?(@reported&.fetch('state', nil))
      @version += 1 if !awaiting_codex && @delivery.expire(Time.now.to_f)
      # Interrupted turns may never produce a Stop hook. Allow a short
      # grace period for the OSC start event before trusting idle again.
      return unless %w[idle done].include?(@reported&.fetch('state', nil))
      return unless ["#{agent_name} working","Waiting for permission in #{agent_name}"].include?(@status)
      return if Time.now.to_f - @last_activity.to_f < 3
      @status = 'Ready'
      @version += 1
    end
  end

  # Trust the program's OSC 7501 status, including initial dialogs that
  # predate Claude hooks. Screen text is never a permission signal.
  def display_status
    case @reported&.fetch('state', nil)
    when 'blocked'
      "Waiting for #{ @reported['kind'] || 'input' } in #{agent_name}"
    when 'working'
      @status == 'Ready' ? "#{agent_name} working" : @status
    when 'error' then "Check #{agent_name} terminal"
    when 'finished' then 'Session ended'
    when 'unknown' then 'Status unavailable'
    else @status
    end
  end

  def report(status)
    @mutex.synchronize do
      return if @reported == status
      @reported = status
      @status = 'Ready' if %w[idle done].include?(status&.fetch('state', nil)) && @status.start_with?('Waiting for permission')
      @version += 1
    end
  end

  public :report

  def snapshot(data)
    terminal = data.fetch('terminals').find { |t| t['address'] == @host.address }
    return report('state'=>'finished') unless terminal && terminal['state'] == 'live'
    report(terminal['status'])
  end

  def monitor_terminal
    loop do
      @host.core.connect do |client|
        snapshot(client.watch(@host.address))
        loop do
          message = client.receive
          params = message.fetch('params')
          case message['method']
          when 'missed' then snapshot(params)
          when 'event'
            case params['type']
            when 'status' then report(params.dig('data','status'))
            when 'finished', 'removed', 'lost'
              report('state'=>'finished')
              return
            end
          end
        end
      end
    rescue HerdrCore::Error, IOError, SystemCallError, Timeout::Error
      report('state'=>'unknown')
      sleep 2
    end
  end

  def follow
    reader = Journal::Lines.new(@host.journal, strict: true)
    seen = 0
    loop do
      reader.more.each do |row|
        seen += 1
        next if seen <= @cursor
        prepare(row) if row['type'] == 'published'
        @mutex.synchronize { record('host', row: row, ts: Time.at(row['at']).utc.iso8601(3)) }
      end
      reconcile
      sleep 0.3
    end
  rescue StandardError => e
    warn "Session updates stopped: #{e.class}"
    @mutex.synchronize { @error = 'Session updates stopped. Reopen the workspace.'; @version += 1 }
  end

  def prepare(row)
    canvas = row.dig('data','canvas')
    return unless canvas.is_a?(Hash)
    @mutex.synchronize { @status = 'Rendering StreamWeaver canvas'; @version += 1 }
    row['html'] = @renderer.call(canvas['dsl'])
  rescue Renderer::Invalid
    row['failed'] = true
  end

  def apply(event)
    return super unless event['type'] == 'host'
    @cursor += 1
    @version += 1
    row = event.fetch('row')
    @last_activity = row['at']
    @decisions.apply(row).each { |item| close_decision(item, event['ts']) }
    @open = @decisions.open
    case row['type']
    when 'answer_requested'
      @sending = false if @sending == row['request']
    when 'prompt'
      @pending = {} unless row['after_publish']
      super('type'=>'user', 'text'=>row['text'], 'answers'=>[], 'ts'=>event['ts'])
      @status = "#{agent_name} working"
    when 'working'
      @status = "#{agent_name} working"
    when 'blocked'
      @status = "Waiting for permission in #{agent_name}"
    when 'sent'
      @sending = false
    when 'published'
      data = row.fetch('data')
      @pending = data
      @status = "#{agent_name} working"
      if row['html']
        super(data.fetch('canvas').slice('title','dsl').merge('type'=>'canvas','html'=>row['html'],'ts'=>event['ts']))
      elsif review? && data['canvas'] && !row['failed']
        source = data.fetch('canvas').slice('title','dsl')
        html = '<p>No rendering was saved for this revision. Choose Ruby to review its source.</p>'
        super(source.merge('type'=>'canvas','html'=>html,'ts'=>event['ts']))
      elsif row['failed']
        @error = "The canvas could not render. Ask #{agent_name} to revise it."
      end
    when 'stop'
      reply = row['text'].to_s
      brief = @pending['brief'] || {'goal'=>@chat.first&.dig(:text).to_s[0,160],
        'now'=>"#{agent_name} finished", 'changed'=>reply[0,250], 'next'=>'Continue in the terminal'}
      super('type'=>'assistant', 'reply'=>reply, 'brief'=>brief, 'ts'=>event['ts'],
            'findings'=>@pending.fetch('findings',[]), 'questions'=>[], 'resolved'=>[])
      super('type'=>'done', 'message'=>@error, 'ts'=>event['ts'])
      @pending = {}
    when 'ended'
      message = "#{agent_name} reported #{row['reason']}. Check the terminal." unless row['reason']=='SessionEnd'
      super('type'=>'done', 'message'=>message, 'ts'=>event['ts'])
    end
  end
end
