# frozen_string_literal: true

require "open3"
require "tmpdir"
require "rbs"

def run(*args)
  out, status = Open3.capture2(*args)
  abort "Failed: #{args.join(' ')}" unless status.success?
  out
end

def emit(path)
  run(RbConfig.ruby, File.expand_path("../../bin/rustyrb", __dir__), "emit", "--pretty", path)
end

# Map only these fixtures' types to the current parameter conventions.
# Let rustc verify each inferred function against the RBS-derived type.
def signature_checks(ruby)
  types = { "Integer" => "i64", "bool" => "bool", "String" => "&str",
            "Array[Integer]" => "&[i64]", "Hash[Integer, String]" => "&R2rHash<i64, String>" }
  pairs = ruby.scan(/^# @rbs (.+)$\n^def (\w+)/)
  abort "Expected five signatures" unless pairs.size == 5
  pairs.map do |sig, name|
    function = RBS::Parser.parse_method_type(sig).type
    args = function.required_positionals.map { |param| types.fetch(param.type.to_s) }
    result = types.fetch(function.return_type.to_s)
    "const _: fn(#{args.join(', ')}) -> #{result} = rule_#{name};"
  end.join("\n")
end

Dir.mktmpdir("rustyruby-ownership") do |dir|
  source = File.join(__dir__, "kernels.rb")
  ruby = File.read(source)
  checks = signature_checks(ruby)

  path = File.join(dir, "kernels.rb")
  File.write(path, ruby)
  generated = emit(path)
  # Preserve line numbers for diagnostic locations.
  File.write(path, ruby.gsub(/^# @rbs .+$/, ""))
  abort "Annotations changed emission. Revisit the control." unless emit(path) == generated

  rust = File.join(dir, "bench.rs")
  exe = File.join(dir, "bench")
  File.write(rust, generated + "\n" + checks)
  run("rustc", "--edition=2021", "-O", rust, "-o", exe)
  abort "CRuby mismatch" unless run(exe) == run(RbConfig.ruby, source)

  abort "Unexpected entry point" unless generated.scan(/^fn main\(\)/).size == 1
  File.write(rust, generated.sub(/^fn main\(\)/, "fn example()") + "\n" + File.read(File.join(__dir__, "bench.rs")))
  run("rustc", "--edition=2021", "-O", "-Adead_code", rust, "-o", exe)
  warn [RUBY_DESCRIPTION, "RBS #{RBS::VERSION}", run("rustc", "-V").strip].join(", ")
  print run(exe)
end
