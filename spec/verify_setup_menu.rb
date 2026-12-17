require "open3"
require "pty"
require "timeout"
require "stringio"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/setup_menu"

CLI = File.expand_path("../bin/rustyrb", __dir__)

def preview(*args, mac: false)
  output = StringIO.new
  RustyRuby::SetupMenu.new(nil, input: StringIO.new, output: output, mac: mac).run([*args, "--dry-run"])
  output.string.scan(/rustyruby-([a-z-]+)/).flatten.sort
end

terminal = %w[learn process-stream ratatui]
raise unless preview("--profile", "minimal").empty?
raise unless preview("--profile", "learn") == terminal
raise unless preview("--profile", "learn", mac: true) == (terminal + ["gpui"]).sort
raise unless preview("--with", "learn", mac: true) == terminal
raise unless preview("--with", "ratcn,seaorm,ratcn") == %w[ratcn seaorm]
raise unless preview("--profile", "nobu") == %w[gpui learn nobu process-stream ratatui ratcn resources seaorm topcoat]
[%w[--with typo], %w[--profile other], %w[--profile nobu --with learn], %w[--yes --yes], %w[--with ratcn,]].each do |args|
  begin
    preview(*args)
    raise "accepted #{args}"
  rescue ArgumentError
  end
end

def interact(*steps)
  Timeout.timeout(12) do
    transcript = +"".b
    PTY.spawn({"RUSTYRUBY_RELEASE_VERSION" => "0.0.0.menu.test"}, RbConfig.ruby, CLI, "setup") do |input, output, pid|
      steps.each do |prompt, keys|
        transcript << input.readpartial(4096) until transcript.include?(prompt)
        output.write(keys)
        output.flush
      end
      Process.wait(pid)
      raise transcript unless $?.success? && transcript.include?("\e[?1049l")
    end
    transcript
  end
end

interact(["Omakase", "q"], ["\e[?1049l", ""])
default = interact(["Omakase", "\r"], ["Continue with setup?", "n\n"])
raise default unless default.include?("rustyruby-nobu") && !default.include?("Apprentice")
minimal = interact(["Omakase", "j\r"], ["Continue with setup?", "n\n"])
raise minimal if minimal.include?("rustyruby-")
custom = interact(["Omakase", "\e[B\e[B\r"], ["Choose tools", " jj \r"], ["Continue with setup?", "n\n"])
raise custom unless custom.include?("REPL skipped") && custom.include?("rustyruby-ratcn") && !custom.include?("rustyruby-gpui")
_, err, status = Open3.capture3({"RUSTYRUBY_RELEASE_VERSION" => "0.0.0.menu.test"}, RbConfig.ruby, CLI, "setup", "--with", "resources",
  stdin_data: "")
raise err if status.success? || !err.include?("--yes")
puts "Setup profiles, terminal navigation, cancellation and unattended consent passed."
