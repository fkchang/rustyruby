require "open3"
require "rbconfig"

cli = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
engine = ENV.fetch("RUSTYRUBY_EVCXR") { abort "Set RUSTYRUBY_EVCXR to evcxr 0.23.x." }
input = <<~'SOURCE'
  before = 7
  puts "BEFORE"; 2 / 0
  _
  before
  def divide(value)
    value / 0
  end
  divide(12)
  _
  1 % 0
  -9223372036854775808 / -1
  9223372036854775807 + 1
  h = {a: 1}
  h.fetch(:missing)
  values = [1]
  values.fetch(5)
  h = {a: 1}
  h.each { |key, value| h[:b] = 2 }
  _
  puts "stack backtrace: this is ordinary user output"
  1 + 1
  \quit
SOURCE
out, err, status = Open3.capture3(*cli, "repl", "--evcxr", engine, stdin_data: input)
raise "runtime test failed: #{out}\n#{err}" unless status.success?
[
  "session:1 (submission 2): Runtime error: integer division by zero",
  "1 | puts \"BEFORE\"; 2 / 0",
  "session:2 (submission 2): Runtime error: integer division by zero",
  "2 |   value / 0",
  "Triggered while evaluating submission 3.",
  "Runtime error: integer modulo by zero",
  "Runtime error: integer division overflow",
  "Runtime error: integer outside i64 range",
  "Runtime error: key not found",
  "Runtime error: array index outside checked bounds",
  "Runtime error: cannot add a new key during hash iteration",
  "unsupported call before",
  "--rust-backtrace"
].each { |text| raise "missing #{text.inspect}: #{err}" unless err.include?(text) }
raise "trace/protocol leaked: #{err}" if err.match?(/stack backtrace:|panicked at|R2R_SITE:|R2R_ERROR_|src\/lib.rs/)
raise "prior output lost/replayed: #{out}" unless out.lines.count("BEFORE\n") == 1
raise "ordinary output hidden: #{out}" unless out.include?("stack backtrace: this is ordinary user output\n")
raise "reset result not cleared: #{out}" unless out.lines.count("=> nil\n") >= 4
raise "session did not recover: #{out}" unless out.end_with?("=> 2\n")
untagged = err.lines.find { |line| line.include?("cannot add a new key during hash iteration") }
raise "guessed a location for untagged panic: #{untagged}" if untagged.start_with?("session:")

out, err, status = Open3.capture3(*cli, "repl", "--rust-backtrace", "--evcxr", engine, stdin_data: "2 / 0\n\\quit\n")
raise "backtrace mode failed: #{out}\n#{err}" unless status.success? && err.include?("stack backtrace:") && err.include?("Runtime error: integer division by zero") && err.include?("Session reset")
raise "panic protocol leaked in verbose mode" if err.include?("R2R_ERROR_")
puts "Runtime errors: concise mapped arithmetic/fetch failures, deferred helper origins, preserved output, safe resets, untagged panic fallback, and opt-in Rust backtrace passed."
