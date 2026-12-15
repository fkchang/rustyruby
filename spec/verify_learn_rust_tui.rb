require "base64"
require "io/console"
require "open3"
require "pty"
require "rbconfig"
require "tmpdir"
require "timeout"

ROOT = File.expand_path("..", __dir__)
PACKAGE = File.join(ROOT, "packages/rustyruby-learn")
CLI = File.join(ROOT, "bin/rustyrb")

def check(value, message)
  raise message unless value
end

def build(source, destination, bindings)
  output, error, status = Open3.capture3(RbConfig.ruby, CLI, "build", "--force",
    *bindings.flat_map { |binding| ["--plugin", binding] }, source, "--out", destination)
  check(status.success?, "build failed: #{output}#{error}")
end

def wait_for(reader, trace, timeout: 15)
  Timeout.timeout(timeout) do
    until yield
      trace << reader.read_nonblock(16_384) if IO.select([reader], nil, nil, 0.1)
    end
  end
rescue Timeout::Error
  raise "PTY wait timed out: #{trace[-900, 900].inspect}"
end

def visible(trace)
  trace.gsub(/\e\[[0-9;?]*[A-Za-z~]/, "").delete(" ")
end

def seen(reader, trace, text, since: 0)
  wait_for(reader, trace) do
    text.start_with?("\e") ? trace.index(text.b, since) : visible(trace[since..]).include?(text.delete(" ").b)
  end
rescue RuntimeError
  raise "Expected #{text.inspect}. Recent visible updates: #{visible(trace[since..]).bytes.last(500).pack('C*').inspect}",
    cause: nil
end

def redraw(input, reader, trace)
  mark = trace.length
  input.write("\x0c")
  seen(reader, trace, "\e[2J", since: mark)
  seen(reader, trace, "\e[?25l", since: trace.index("\e[2J", mark))
  trace[trace.index("\e[2J", mark)..]
end

def session(binary, core, workspace, mode: "", size: [26, 110], env: {})
  trace = +"".b
  PTY.spawn({ "TERM" => "xterm-256color", "NO_COLOR" => nil }.merge(env), binary, core, PACKAGE, CLI,
    workspace, mode) do |reader, input, pid|
    reader.winsize = size
    reaped = false
    begin
      yield(input, reader, trace)
      seen(reader, trace, "\e[?1049l")
      # macOS may block the child's exit until the PTY drains its final writes.
      Timeout.timeout(5) do
        until (reaped = Process.waitpid(pid, Process::WNOHANG))
          begin
            reader.read_nonblock(16_384, exception: false) if IO.select([reader], nil, nil, 0.05)
          rescue Errno::EIO
            next
          end
        end
      end
      check($?.success?, "TUI session failed")
    ensure
      unless reaped
        reader.close
        input.close
        Process.kill("KILL", pid) rescue Errno::ESRCH
        Process.wait(pid) rescue Errno::ECHILD
      end
    end
  end
end

Dir.mktmpdir("rustyruby-learn-rust-tui-") do |directory|
  core = ENV.fetch("R2R_LEARN_CORE", File.join(directory, "learn-core"))
  binary = ENV.fetch("R2R_LEARN_TUI", File.join(directory, "learn-tui"))
  bindings = File.join(PACKAGE, "rustyruby/bindings")
  process_binding = File.join(ROOT, "packages/rustyruby-process-stream/rustyruby/bindings/process_stream.rb")
  build(File.join(PACKAGE, "core.rb"), core, [process_binding, File.join(bindings, "learn_workspace.rb")]) unless
    ENV.key?("R2R_LEARN_CORE")
  build(File.join(PACKAGE, "ui/tui/main.rb"), binary, [File.join(bindings, "learn_tui.rb")]) unless
    ENV.key?("R2R_LEARN_TUI")

  examples = File.join(directory, "examples")
  fixture = File.binread(File.join(PACKAGE, "examples/hello.rb"))
  session(binary, core, examples) do |input, reader, trace|
    seen(reader, trace, "g Show Rust")
    check(!visible(trace).include?("GeneratedRust") && !visible(trace).include?("fnmain()"),
      "preview started without Show Rust")
    input.write("g")
    seen(reader, trace, "println!")
    frame = redraw(input, reader, trace)
    screen = visible(frame)
    check(screen.include?("Rubysource") && screen.include?("GeneratedRust") && screen.include?("fnmain()"),
      "Ruby and generated Rust did not render together")
    check(/\e\[[\d;]*38;2;[\d;]+mfn/.match?(frame), "generated Rust did not receive a syntax color")
    check(screen.include?("saved]·L1".b) && frame.include?("48;2;13;68;73"),
      "Examples did not highlight the Rust generated for line 1")
    input.write("k")
    frame = redraw(input, reader, trace)
    check(!frame.include?("48;2;13;68;73"), "unmapped Rust highlighted Ruby")
    input.write("j")
    frame = redraw(input, reader, trace)
    check(visible(frame).include?("saved]·L1".b) && frame.include?("48;2;13;68;73"),
      "Rust row navigation did not highlight its Ruby source")

    input.write("e")
    seen(reader, trace, "INSERT")
    input.write("\e[200~puts \"preview draft marker\"\n\e[201~")
    seen(reader, trace, "stale")
    check(!redraw(input, reader, trace).include?("48;2;13;68;73"), "stale Rust retained linked highlights")
    input.write("\e")
    sleep 0.2
    mark = trace.length
    input.write("G")
    seen(reader, trace, 'println!("{}", "preview draft marker");', since: mark)
    check(File.binread(File.join(examples, "hello.rb")) == fixture, "refresh saved the unsaved draft")

    input.write("g")
    hidden = visible(redraw(input, reader, trace))
    check(hidden.include?("gShowRust") && !hidden.include?("fnmain()"), "Hide left generated Rust visible")
    mark = trace.length
    input.write("g")
    seen(reader, trace, "println!", since: mark)
    input.write("\e[B")
    seen(reader, trace, "Unsaved draft", since: mark)
    input.write("d")
    seen(reader, trace, "shouted")
    check(!visible(redraw(input, reader, trace)).include?("GeneratedRust"), "selection retained previous item's Rust")

    input.write("e")
    seen(reader, trace, "INSERT", since: mark)
    input.write(")")
    input.write("\e")
    sleep 0.2
    input.write("g")
    seen(reader, trace, "Rust diagnostic")
    check(!redraw(input, reader, trace).include?("48;2;13;68;73"), "diagnostic retained linked highlights")
    input.write("qd")
  end
  check(File.binread(File.join(examples, "hello.rb")) == fixture, "preview or discard modified saved Ruby")

  course = File.join(directory, "course")
  session(binary, core, course, mode: "university", size: [12, 42]) do |input, reader, trace|
    seen(reader, trace, "University 1/5")
    input.write("g")
    seen(reader, trace, "fn main()")
    screen = visible(redraw(input, reader, trace))
    check(screen.include?("Ruby·saved".b) && screen.include?("GeneratedRust"),
      "narrow course lost Ruby beside Rust")
    reader.winsize = [12, 32]
    seen(reader, trace, "Widen terminal to view Rust")
    reader.winsize = [12, 42]
    mark = trace.length
    seen(reader, trace, "Generated Rust", since: mark)
    input.write("q")
  end
  check(File.binread(File.join(course, "uni_hello.rb")) ==
    File.binread(File.join(PACKAGE, "examples/uni_hello.rb")), "preview modified the lesson copy")

  session(binary, core, course, mode: "university", size: [12, 110]) do |input, reader, trace|
    seen(reader, trace, "g Show Rust")
    input.write("g")
    seen(reader, trace, "fn main()")
    input.write("e\x0e\x0e")
    frame = redraw(input, reader, trace)
    screen = visible(frame)
    check(screen.include?("saved]·L3".b) && screen.include?("letmutv_vault=7_i64;") &&
      !screen.include?("fnmain()") && frame.include?("48;2;13;68;73"),
      "Ruby cursor did not scroll and highlight Rust in University")
    input.write("\e")
    sleep 0.2
    input.write("j")
    frame = redraw(input, reader, trace)
    check(visible(frame).include?("saved]·L4".b) && frame.include?("48;2;13;68;73"),
      "University tracing did not link a Rust block back to its Ruby line")
    input.write("e#")
    frame = redraw(input, reader, trace)
    check(visible(frame).include?("#vault=7") && !frame.include?("48;2;13;68;73"),
      "returning to the editor moved the caret or edited the highlighted line")
    input.write("\e")
    sleep 0.2
    input.write("qd")
  end
  check(File.binread(File.join(course, "uni_hello.rb")) ==
    File.binread(File.join(PACKAGE, "examples/uni_hello.rb")), "tracing changed the saved lesson")

  fake = File.join(directory, "preview-core")
  File.write(fake, <<~SH)
    #!/bin/sh
    if [ "$1" = rust ]; then
      printf '%s' "$7" > "$PREVIEW_STAGE"
      sleep "${PREVIEW_DELAY:-0}"
      cat "$PREVIEW_RESPONSE"
      exit 0
    fi
    exec "$PREVIEW_CORE" "$@"
  SH
  File.chmod(0o755, fake)
  response = File.join(directory, "response")
  stage = File.join(directory, "stage")
  env = { "PREVIEW_CORE" => core, "PREVIEW_RESPONSE" => response, "PREVIEW_STAGE" => stage }
  large = "FIRST\nSECOND\n123456789012345678901234PAN_MARKER\n".ljust(65_536, "a")
  payload = "rust64\t#{Base64.strict_encode64(large)}\n"
  File.write(response, "version\t2\n#{payload}")
  session(binary, fake, File.join(directory, "large"), size: [12, 42], env: env) do |input, reader, trace|
    seen(reader, trace, "g Show Rust")
    input.write("g")
    seen(reader, trace, "SECOND")
    input.write("J\e[C\e[C\e[C")
    seen(reader, trace, "PAN_MARKER")
    check(!File.exist?(File.read(stage)), "completed preview did not clean up staged source")
    input.write("q")
  end

  code = Base64.strict_encode64("fn main() {\n    println!(\"unlinked\");\n}\n")
  File.write(response, "version\t2\nrust64\t#{code}\nlinemap\t1:2:20\n")
  session(binary, fake, File.join(directory, "invalid-map"), env: env) do |input, reader, trace|
    seen(reader, trace, "g Show Rust")
    input.write("g")
    seen(reader, trace, "unlinked")
    check(!redraw(input, reader, trace).include?("48;2;13;68;73"), "invalid line map highlighted code")
    input.write("q")
  end

  File.write(response, "version\t2\n#{payload}#{payload}")
  session(binary, fake, File.join(directory, "duplicate"), env: env) do |input, reader, trace|
    seen(reader, trace, "g Show Rust")
    input.write("g")
    seen(reader, trace, "Invalid or oversized Rust response")
    input.write("q")
  end

  File.delete(stage)
  workspace = File.join(directory, "quit")
  session(binary, fake, workspace, env: env.merge("PREVIEW_DELAY" => "2")) do |input, reader, trace|
    seen(reader, trace, "g Show Rust")
    input.write("e")
    seen(reader, trace, "INSERT")
    input.write("#")
    check(visible(redraw(input, reader, trace)).include?("unsaved"), "editing did not create an unsaved draft")
    input.write("\e")
    sleep 0.2
    input.write("g")
    wait_for(reader, trace) { File.file?(stage) && !File.empty?(stage) }
    check(File.binread(File.read(stage)).start_with?("#"), "preview did not stage the unsaved draft")
    input.write("q")
    seen(reader, trace, "Unsaved draft")
    input.write("d")
    check(visible(redraw(input, reader, trace)).include?("FinishingRustpreview"), "quit did not drain the preview")
  end
  check(!File.exist?(File.read(stage)), "quitting during preview left a staged source")
  check(File.binread(File.join(workspace, "hello.rb")) == fixture, "quit saved the discarded draft")
end

puts "Learn Rust TUI PTY: bidirectional tracing, refresh, stale draft, diagnostics, narrow course, scrolling, and quit passed."
