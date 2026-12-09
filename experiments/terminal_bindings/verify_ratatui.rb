require "fileutils"
require "io/console"
require "open3"
require "pty"
require "rbconfig"
require "tmpdir"
require "timeout"

module RatatuiChecks
  ROOT = File.expand_path("../..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/ruby2rust")]
  EXAMPLE = File.join(ROOT, "experiments/terminal_bindings/native/ratatui.rb")
  PLUGIN = File.join(ROOT, "experiments/terminal_bindings/bindings/ratatui.rb")

  def self.success(*command)
    out, err, status = Open3.capture3(*command)
    abort "#{command.inspect}\n#{out}#{err}" unless status.success?
    out.force_encoding(Encoding::UTF_8)
  end

  def self.frame(binary, seconds: 5)
    PTY.open do |master, slave|
      slave.winsize = [6, 32]
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      env = {"TERM" => "xterm-256color", "NO_COLOR" => nil}
      pid = Process.spawn(env, binary, in: slave, out: slave, err: slave)
      output = +"".b
      # Closing our copy lets the master reach EOF when the child exits.
      slave.close
      begin
        Timeout.timeout(20) { loop { output << master.readpartial(4096) } }
      rescue EOFError, Errno::EIO
        # PTY masters report one of these when the slave closes.
      rescue Timeout::Error
        Process.kill("KILL", pid)
        raise
      ensure
        _, status = Process.waitpid2(pid)
      end
      abort "terminal failed: #{output.inspect}" unless status.success?
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
      abort "display returned early" if elapsed < seconds - 0.1
      output.force_encoding("UTF-8")
      enter = "\e[?1049h"
      # Terminal drop may show the cursor before or after leaving the screen.
      drawing = output.split("\e[?25l", 2).first
      abort "alternate screen or cursor not restored" unless output.start_with?(enter) &&
        output.include?("\e[?1049l") && output.include?("\e[?25h")
      drawing
    end
  end

  def self.verify_wrapper(dir, reference_frame)
    plugin = File.join(ROOT, "experiments/terminal_bindings/bindings/stream_weaver.rb")
    app = File.join(ROOT, "experiments/terminal_bindings/native/stream_weaver.rb")
    binary = File.join(dir, "stream-weaver")
    success(*CLI, "build", "--plugin", plugin, app, "--out", binary)
    abort "wrapper changed the Ratatui frame" unless frame(binary) == reference_frame
    source = File.read(app, encoding: "UTF-8")
    text_line = source.lines.index { |l| l.strip.start_with?("text ") } + 1
    mapping = success(*CLI, "explain", "--plugin", plugin, "#{app}:#{text_line}")
    abort "missing DSL text mapping: #{mapping}" unless mapping.include?("Paragraph::new")

    edited = File.join(dir, "status.rb")
    File.write(edited, <<~'RUBY')
      frame = "Ready"
      tui "Status" do
        box title: "Worker" do
          text frame
          text "Jobs=#{2 + 1}"
        end
      end.run!(seconds: 0)
    RUBY
    binary = File.join(dir, "status")
    success(*CLI, "build", "--plugin", plugin, edited, "--out", binary)
    output = frame(binary, seconds: 0)
    abort "wrapper lost dynamic content: #{output.inspect}" unless %w[Worker Ready].all? { |word| output.include?(word) } && output.include?("Jobs=3")

    File.write(edited, source.sub(/^([ \t]*)text /, '\\1unknown_widget '))
    _, err, status = Open3.capture3(*CLI, "emit", "--plugin", plugin, edited)
    abort "missing DSL line diagnostic: #{err}" unless !status.success? && err.include?("#{edited}:#{text_line}:")

    File.write(edited, source.sub(/'Hello, Ratatui! 🐭'/, "42"))
    _, err, status = Open3.capture3(*CLI, "emit", "--plugin", plugin, edited)
    abort "lost type error location in expansion: #{err}" unless !status.success? && err.include?("#{edited}:#{text_line}:")

    # Two DSLs can share the run! spelling; each claims a different receiver.
    other = File.join(dir, "other.rb")
    File.write(other, <<~RUBY)
      use_plugin #{PLUGIN.inspect}
      rewrite_statement(:run!, receiver_call: :job) do |call, emit|
        emit.call(call, 'puts "background job"')
        true
      end
    RUBY
    File.write(edited, source + "job.run!\n" + source)
    [[plugin, other, PLUGIN], [PLUGIN, other, plugin]].each do |order|
      flags = order.flat_map { |path| ["--plugin", path] }
      generated = success(*CLI, "emit", *flags, edited)
      abort "wrapper dispatch or repeated imports failed" unless
        generated.scan("render_widget").size == 2 && generated.include?("background job")
    end
  end

  def self.verify
    Dir.mktmpdir do |dir|
      reference_dir = File.join(dir, "reference")
      FileUtils.mkdir_p(File.join(reference_dir, "src"))
      FileUtils.cp(File.join(__dir__, "ratatui_reference.rs"), File.join(reference_dir, "src/main.rs"))
      manifest = File.join(reference_dir, "Cargo.toml")
      File.write(manifest, <<~TOML)
        [package]
        name = "ratatui_reference"
        version = "0.1.0"
        edition = "2021"
        [dependencies]
        ratatui = "=0.29.0"
      TOML
      target = File.join(dir, "ref-target")
      success("cargo", "build", "--quiet", "--manifest-path", manifest, "--target-dir", target)
      binary = File.join(dir, "welcome")
      success(*CLI, "build", "--plugin", PLUGIN, EXAMPLE, "--out", binary)
      expected = frame(File.join(target, "debug/ratatui_reference"))
      verify_wrapper(dir, expected)
      actual = frame(binary)
      abort "Ratatui frame differs from Rust reference" unless actual == expected
      abort "missing title, color or greeting: #{actual.inspect}" unless
        actual.include?("┌Welcome") && actual.include?("Hello, Ratatui! 🐭") && actual.include?("[38;5;3;")
      ruby = File.read(EXAMPLE, encoding: "UTF-8")
      line = ruby.lines.index { |l| l.include?("frame.render") } + 1
      mapping = success(*CLI, "explain", "--plugin", PLUGIN, "#{EXAMPLE}:#{line}")
      abort "missing render source mapping" unless mapping.include?("render_widget")
      edit = File.join(dir, "edited.rb")
      File.write(edit, ruby.sub("Welcome", "Status").sub("Hello, Ratatui! 🐭", "Build passed"))
      generated = success(*CLI, "emit", "--plugin", PLUGIN, edit)
      abort "Ruby edits lost" unless generated.include?("Status") && generated.include?("Build passed")
      File.write(edit, ruby.sub("frame.area", "42"))
      _, err, status = Open3.capture3(*CLI, "emit", "--plugin", PLUGIN, edit)
      abort "missing argument diagnostic: #{err}" unless !status.success? && err.include?("#{edit}:#{line}:")
      File.write(edit, ruby.sub("frame.render(greeting, frame.area)", "saved = frame"))
      _, err, status = Open3.capture3(*CLI, "emit", "--plugin", PLUGIN, edit)
      abort "frame escaped callback: #{err}" unless !status.success? && err.include?("#{edit}:#{line}:")
    end
    puts "Ratatui and its StreamWeaver-style Ruby wrapper matched the Rust terminal frame, styling, five-second hold, and screen restoration."
  end
end

RatatuiChecks.verify
