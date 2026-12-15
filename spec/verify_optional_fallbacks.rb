require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

source = <<~'APP'
  def fallback
    puts "fallback called"
    42
  end
  def read_score(scores, key)
    score = scores[key]
    return -1 if score == nil
    score + 1
  end
  scores = {zero: 0, one: 1}
  flags = {off: false, on: true}
  names = {empty: "", name: "Rusty"}
  missing = scores[:missing]
  p scores[:zero] || fallback
  p missing || fallback
  p missing || scores[:one] || fallback
  p flags[:off] || true
  p flags[:on] || false
  p flags[:off].to_s
  p missing.to_s
  p scores[:zero].to_s
  p names[:empty] || "replacement"
  p missing == nil
  p nil != scores[:one]
  p read_score(scores, :one)
  p read_score(scores, :missing)
  name = names[:name]
  puts name.upcase if nil != name
  unless name == nil
    puts name.length
  end
  p nil.nil?
  p nil || "default"
APP

Dir.mktmpdir("optional-fallbacks-") do |dir|
  path = File.join(dir, "fallbacks.rb")
  File.write(path, source)
  reference, errors, status = Open3.capture3(RbConfig.ruby, path)
  raise errors unless status.success?
  output, errors, status = Open3.capture3(RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__), "run", path)
  raise "optional fallbacks: #{output.inspect} vs #{reference.inspect}\n#{errors}" unless status.success? && output == reference

  compiler = RustyRuby::ReplCompiler.new(File.join(dir, "session.rb"))
  compiler.commit(compiler.prepare("scores = {zero: 0}"))
  compiler.commit(compiler.prepare("missing = scores[:missing]"))
  begin
    compiler.prepare('missing || "wrong type"')
    raise "accepted an incompatible fallback"
  rescue RustyRuby::Unsupported => error
    raise unless error.message.include?("optional fallback")
  end
  cell = compiler.prepare("missing || 42")
  raise "missing type lost" unless cell.local_types[cell.result_name] == :int
end
puts "Optional fallbacks, nil guards and scalar display matched CRuby."
