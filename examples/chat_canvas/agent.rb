require 'json'
require 'open3'
require 'tmpdir'
require 'timeout'

class CanvasAgent
  class SignInRequired < StandardError; end
  ENVIRONMENT = %w[HOME PATH TMPDIR LANG CODEX_HOME].to_h { |key| [key, ENV[key]] }
  SCHEMA = File.expand_path('layout.json', __dir__)
  READER = File.expand_path('.build/turn/target/release/rustyruby_program', __dir__)
  FLAGS = %w[shell_tool unified_exec apps plugins hooks multi_agent shell_snapshot].flat_map { |key| ['--disable', key] }

  def initialize(page)
    @instructions = <<~'PROMPT'.sub('PAGE', page)
      You are Codex in a chat-first Mac workspace. Answer the latest message conversationally.
      Input JSON contains previous chat, current brief, open decisions, last working canvas and new message.
      The host maintains six session tabs. Give four short brief lines every turn, new findings only,
      and only NEW, real choices for the user in questions. Put your recommended option first, with
      its rationale in why. Do not repeat pending questions. In resolved, list pending integer IDs
      explicitly answered in the new message. Never interpret silence as consent.
      For ordinary chat canvas is null. When a visual, report, diagram, interactive UI or modification
      is requested, return the complete updated working canvas. Keep previous features unless asked
      to replace them. PAGE is managed by the host. Do not visit it. Never use tools, network, files,
      shell, raw HTML or JS. Synthetic data only. Do not claim actions you did not perform.
      canvas.dsl is actual StreamWeaver Ruby DSL source (bare fragment, no app wrapper or fences).
      Use ordinary Ruby for local data. Available examples, combine freely:
      header2 "Overview"
      md "**What changed**"
      grid columns: 2 do
        card { header3 "Alpha"; text "Details" }
        card { badge "Ready"; text "Next" }
      end
      tabs :views do
        tab "Architecture" do
          mermaid "flowchart LR\n A[User] --> B[Agent]"
        end
        tab "Sequence" do
          mermaid "sequenceDiagram\n participant A\n participant B\n A->>B: Hello"
        end
        tab "Details" do
          collapsible "Assumptions" do
            callout "Synthetic data", variant: :info
          end
          table headers: ["Area", "Hours"], rows: [["A", 3], ["B", 4]]
          bar_chart data: {"A" => 3, "B" => 4}
        end
      end
      Also line_chart, pie_chart, hbar_chart, doughnut_chart. Use simple Mermaid labels and IDs.
      Tabs, collapsibles, tables, diagrams and charts are locally interactive. Do not invent
      widgets or server callbacks. For calculators, filters and interactive forms, use local state.
      The host reruns your DSL on Apply or button click, preloading state with field values.
      text_field :amount, label: "Amount", default: "20"
      select :unit, ["USD", "EUR"], default: "USD"
      checkbox :double, "Double"
      text "#{state[:amount].to_f * (state[:double] ? 2 : 1)} #{state[:unit]}"
      button "Recalculate"
      state[:action] holds the last button label, initially nil. Flat field names only. Ask for decisions through questions. Keep DSL under 20000 chars.
    PROMPT
    @instructions += File.read(File.join(__dir__, 'diagram-guide.md'), encoding: 'UTF-8')
  end

  def call(context, &progress)
    Dir.mktmpdir('canvas') do |dir|
      options = {chdir: dir, unsetenv_others: true}
      progress&.call('Checking ChatGPT sign-in')
      status, result = login_status(options)
      raise SignInRequired unless result.success? && status.lines.any? { |line| line.strip == 'Logged in using ChatGPT' }

      command = ['codex', 'exec', '--ignore-user-config', '--ephemeral', '--skip-git-repo-check',
                 '--sandbox', 'read-only', *FLAGS, '-c', 'web_search="disabled"', '-c', 'model_provider="openai"',
                 '-c', "developer_instructions=#{@instructions.to_json}", '--json', '--output-schema', SCHEMA, '-']
      Open3.popen2(ENVIRONMENT, *command, **options, pgroup: true, err: File::NULL) do |input, events, child|
        read_reply(input, events, child, context, &progress)
      end
    end
  end

  private

  def login_status(options)
    Open3.popen2e(ENVIRONMENT, 'codex', 'login', 'status', **options, pgroup: true) do |input, output, child|
      input.close
      Timeout.timeout(15) { [output.read, child.value] }
    ensure
      stop(-child.pid, child)
    end
  end

  def read_reply(input, events, child, context, &progress)
    # Connect the two processes directly. Keep both wait handles so closing
    # a window during a turn cannot leave a process blocked on its pipe.
    IO.pipe do |reply, writer|
      reader = Process.detach(Process.spawn(READER, in: events, out: writer, err: File::NULL))
      writer.close
      events.close
      Timeout.timeout(150) do
        input.write(JSON.generate(context))
        input.close
        progress&.call('Starting Codex CLI')
        text = read_events(reply, &progress)
        raise 'Incomplete Codex turn' unless reader.value.success? && child.value.success? && !text.empty?
        JSON.parse(text)
      end
    ensure
      stop(-child.pid, child)
      stop(reader.pid, reader) if reader
    end
  end

  # The native reader emits only lifecycle markers before the final JSON.
  def read_events(reply)
    reply.set_encoding(Encoding::UTF_8)
    while (line = reply.gets)
      case line.chomp
      when 'thread.started' then yield 'Connected to Codex CLI' if block_given?
      when 'turn.started' then yield 'Waiting for Codex reply' if block_given?
      else return line + reply.read
      end
    end
    ''
  end

  def stop(pid, waiter)
    Process.kill('KILL', pid) unless waiter.join(0.05)
  rescue Errno::ESRCH
    # The child exited after the timed join.
  end
end
