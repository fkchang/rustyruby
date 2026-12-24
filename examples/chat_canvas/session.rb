require_relative 'agent'
require_relative 'renderer'
require_relative 'journal'

# One private journal per workspace. All six views and the model's
# next input derive from the same append-only events, including on relaunch.
class Workspace
  attr_reader :thread

  def initialize(agent, renderer: Renderer.new, id: 'workspace', resume_live: false, review: false)
    @agent, @renderer = agent, renderer
    @mutex = Mutex.new
    @interaction = Mutex.new
    @log = Journal::Session.new(id) unless review
    @status = 'Ready'
    @version = @event_number = 0
    @chat, @open, @decided, @findings, @artifacts, @trail = [], [], [], [], [], []
    if review
      path = File.join(ENV.fetch('RUSTYCANVAS_HOME'),'sessions',"#{id}.jsonl")
      Journal::Lines.new(path,strict:true).more.each { |event| apply(event) }
      return
    end
    @log.events.each { |event| apply(event) }
    record('error', message: 'Previous turn interrupted. No commands replayed.') if !resume_live && @status != 'Ready'
  end

  def close
    @thread&.kill&.join
    @log&.release
  end

  def state(since = nil)
    @mutex.synchronize do
      return if since == @version.to_s
      JSON.generate(version: @version, status: display_status, delivery: @delivery&.state, started: @started, finished: @finished, error: @error, chat: @chat, brief: @brief,
                    questions: @open.sort_by { |q| q['blocking'] ? 0 : 1 }, decided: @decided,
                    findings: @findings, artifacts: @artifacts.map { |a| a.slice('id', 'title', 'dsl') },
                    trail: @trail, fixture: @agent.is_a?(Fixture))
    end
  end

  def artifact(id)
    @mutex.synchronize { @artifacts.find { |a| a['id'] == id }&.fetch('html') }
  end

  # The iframe can only rerender an existing revision with scalar form data.
  # It cannot supply DSL, write the session log or initiate a Codex turn.
  def interact(request)
    fields = request.fetch('fields')
    raise ArgumentError unless fields.is_a?(Hash) && fields.size <= 80
    fields.each do |key, value|
      raise ArgumentError unless key.match?(/\A[a-zA-Z_]\w{0,63}\z/)
      raise ArgumentError unless [true, false].include?(value) || (value.is_a?(String) && value.size <= 4000)
    end
    dsl = @mutex.synchronize { @artifacts.find { |a| a['id'] == request['id'] }&.fetch('dsl') }
    raise ArgumentError unless dsl
    return unless @interaction.try_lock
    begin
      @renderer.call(dsl, fields)
    ensure
      @interaction.unlock
    end
  end

  def submit(request)
    @mutex.synchronize do
      return false unless @status == 'Ready'
      answers = request.fetch('answers', [])
      raise ArgumentError unless answers.is_a?(Array) && answers.uniq { |a| a.fetch('id') }.size == answers.size
      lines = answers.map do |a|
        question = @open.find { |q| q['id'] == a['id'] }
        raise ArgumentError unless question && question['options'].include?(a['choice'])
        note = a.fetch('note', '').to_s.strip
        raise ArgumentError if note.size > 1000
        "#{question['question']} — #{a['choice']} #{note}".strip
      end
      text = lines.empty? ? request.fetch('message').strip : lines.join("\n")
      raise ArgumentError unless text.size.between?(1, 12000)
      record('user', text: text, answers: answers)
      context = {message: text, chat: @chat[0...-1].last(24), brief: @brief, open: @open.dup,
                 canvas: @artifacts.last&.slice('title','dsl'), decisions: @decided.last(12)}
      @thread = Thread.new { perform(context) }
      true
    end
  end

  private

  def display_status = @status

  def perform(context)
    result = @agent.call(context) do |stage|
      @mutex.synchronize do
        @status = stage
        @version += 1
      end
    end
    canvas = result.delete('canvas')
    @mutex.synchronize { record('assistant', **result, rendering: !canvas.nil?) }
    if canvas
      html = @renderer.call(canvas.fetch('dsl'))
      @mutex.synchronize { record('canvas', title: canvas.fetch('title'), dsl: canvas.fetch('dsl'), html: html) }
    end
    @mutex.synchronize { record('done') }
  rescue StandardError => e
    message = case e
              when CanvasAgent::SignInRequired then 'Sign in to Codex with ChatGPT to continue.'
              when Renderer::Invalid then 'Canvas render failed. The previous view is intact. Ask Codex to simplify or correct the view.'
              when Timeout::Error then 'Codex timed out. You can resend your message.'
              else 'Turn failed. Check the connection and retry.'
              end
    warn "Workspace: #{e.class} — #{message}"
    @mutex.synchronize { record('error', message: message) }
  end

  def record(type, **fields)
    apply(@log.append(type, **fields))
  end

  def agent_name = respond_to?(:terminal) ? 'Claude' : @agent.is_a?(Fixture) ? 'Fixture' : 'Codex'

  # Reconstruct from accepted transitions only. No new journal records on replay.
  def close_decision(item, time)
    @decided.unshift(item)
    actor = item['source'] == 'agent' ? agent_name : 'You'
    @trail.unshift(kind: 'decision', actor: actor, time: time, decision: item['id'],
                   outcome: item.fetch('outcome','answered'), text: item['question'])
  end

  def resolve(id, answer, time, source)
    question = @open.find { |q| q['id'] == id }
    return unless question
    @open.delete(question)
    close_decision(question.merge('answer'=>answer, 'turn'=>@chat.size, 'source'=>source), time)
  end

  def apply(event)
    @version += 1
    @event_number += 1
    case event.fetch('type')
    when 'user'
      @error = nil
      @started = event['ts']
      @finished = nil
      @status = 'Thinking'
      @chat << {role: 'You', text: event['text']}
      event['answers'].each { |a| resolve(a['id'], [a['choice'], a['note']].compact.join(' ').strip, event['ts'], 'panel') }
    when 'assistant'
      @status = event['rendering'] ? 'Rendering StreamWeaver canvas' : 'Updating session tabs'
      event['resolved'].each { |id| resolve(id, @chat.last[:text], event['ts'], 'agent') }
      @chat << {role: agent_name, text: event['reply']}
      @brief = event['brief']
      @trail.unshift({kind: 'progress', actor: agent_name, turn: @chat.size, time: event['ts'], text: @brief.fetch('changed')})
      event['findings'].each { |text| @findings.unshift({text: text, turn: @chat.size}) }
      event['questions'].each_with_index do |q, n|
        @open << q.merge('id'=>@event_number * 10 + n, 'turn'=>@chat.size)
      end
    when 'canvas'
      previous = @artifacts.last
      @artifacts << event.merge('id'=>@event_number)
      unless previous && previous.slice('title','dsl') == event.slice('title','dsl')
        @trail.unshift(kind: 'canvas', actor: agent_name, time: event['ts'],
                       artifact: @event_number, revision: @artifacts.size, text: event['title'])
      end
    when 'done', 'error'
      @finished = event['ts']
      @error = event['message']
      @status = 'Ready'
    end
  end
end

class Fixture
  def call(context)
    first = context[:canvas].nil?
    title = first ? 'Flow' : 'Timing'
    dsl = <<~'RUBY'
      tabs :guide do
        tab "Flow" do
          mermaid "flowchart LR\n A[Request] --> B[Canvas]"
          collapsible "Details" do
            md "**Rendered by StreamWeaver**"
          end
        end
        tab "Timing" do
          mermaid "sequenceDiagram\n User->>Canvas: Draw\n Canvas-->>User: Ready"
        end
        tab "Checks" do
          text_field :amount, label: "Amount", default: "3"
          text "Total: #{state[:amount].to_i * 2}"
          button "Calculate"
          bar_chart data: {"Before"=>2, "After"=>5}
        end
      end
    RUBY
    { 'reply'=>"Demo turn #{context[:chat].size / 2 + 1}. Showing #{title}.",
      'brief'=>{'goal'=>'Explore StreamWeaver', 'now'=>title, 'changed'=>"Added #{title}", 'next'=>'Inspect a diagram'},
      'findings'=>['Local fixture, no model contacted.'], 'resolved'=>[],
      'questions'=>first ? [{'question'=>'Which diagram should we expand?', 'options'=>%w[Timing Flow],
                              'blocking'=>true, 'why'=>'See how events travel.'}] : [],
      'canvas'=>{'title'=>title, 'dsl'=>dsl + (first ? '' : "text 'Timing expanded'")} }
  end
end
