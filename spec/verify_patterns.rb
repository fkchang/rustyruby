require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

module PatternChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)].freeze
  PARITY = <<~'SOURCE'
    def observed(row)
      puts "subject"
      row
    end
    def allow(value)
      puts "guard #{value}"
      value > 0
    end
    row = [2, -1, 5, 6, 9]
    size = case observed(row)
    in [4..8, impossible, *] if allow(impossible)
      100
    in [2, rejected, *] if allow(rejected)
      200
    in [1...3, _, *middle, 9]
      puts middle.join(",")
      middle.length
    else
      0
    end
    puts size
    puts((observed(row) in [2, *, 9]))
    puts((row in [2, 9]))
    puts((row in [1,] | [2,]))
    expected = 9
    puts((row in [2, *, ^expected]))
    observed(row) in [2, *]
    nested = [[1, 2], [3, 4]]
    case nested
    in [[1, inner], [3, 4]]
      puts inner
    end
    case nested
    in [pair, _] if pair.length == 2
      puts pair.join(",")
    end
    case [1, 2]
    in [1, *tail]
      tail << 3
      puts tail.join(",")
    end
    case [3, 3]
    in [first, ^first]
      puts first
    end
    turns = [1]
    case turns
    in [1] if (turns << 2).empty?
      puts "wrong"
    in [1, 2]
      puts "changed"
    end
    counter = 0
    loop do
      counter += 1
      case [counter]
      in [1] then next
      in [2] then break
      end
    end
    puts counter
    book = {ada: {score: 92, attempts: 2}, grace: {score: 88, attempts: 3}}
    case book
    in {ada: {score: 80..100 => score, attempts: _, **nil}, **other} unless score < 90
      puts score
      puts other.keys
      other.clear
    else
      puts "wrong"
    end
    puts book.length
    counts = {hours: 45, doors: 3}
    case counts
    in {hours:, **nil}
      puts "wrong"
    in {hours:, **extra}
      puts hours
      puts extra.keys
    end
    defaults = Hash.new(7)
    defaults[:present] = 1
    case defaults
    in {absent: 7}
      puts "wrong"
    in {present: 1, **remaining}
      puts remaining[:absent]
    end
    defaults.delete(:present)
    puts((defaults in {}))
    puts((counts in {}))
    puts((counts in {**}))
    vals = [false, nil]
    puts((vals in [false, nil]))
    case vals
    in [flag, _] if flag
      puts "wrong"
    in [flag, _] unless flag
      puts "false or nil"
    end
    labels = [nil, "crew"]
    case labels
    in [_, label] unless label.nil?
      puts label.upcase
    end
    puts((1.0 in 1))
    puts((9_007_199_254_740_993 in 9_007_199_254_740_992.0))
    puts((-4 in ...-3))
    puts((17 in 10..))
    def first_label(row)
      case row
      in [first, *]
        return first
      else
        return "missing"
      end
    end
    puts first_label(["Ada", "Grace"])
  SOURCE

  module_function

  def verify_execution(path)
    File.write(path, PARITY)
    ruby_out, ruby_err, ruby_status = Open3.capture3(RbConfig.ruby, path)
    raise "CRuby pattern fixture failed: #{ruby_err}" unless ruby_status.success?
    native_out, native_err, native_status = Open3.capture3(*CLI, "run", path)
    raise "native pattern fixture failed: #{native_err}" unless native_status.success? && native_err.empty?
    raise "pattern output differs: #{ruby_out.inspect} != #{native_out.inspect}" unless ruby_out == native_out
    raise "subject evaluated multiple times" unless native_out.lines.count("subject\n") == 3
    raise "guard evaluated on a failed pattern" unless native_out.lines.grep(/^guard /) == ["guard -1\n"]
  end

  def verify_miss(path)
    File.write(path, "case [1]\nin [2] then puts 'wrong'\nend\n")
    [[RbConfig.ruby, path], [*CLI, "run", path]].each do |command|
      out, error, status = Open3.capture3(*command)
      raise "unmatched case/in did not fail: #{out}#{error}" if status.success? || !out.empty? || !error.include?("NoMatchingPatternError")
    end
  end

  def verify_rejections(path)
    cases = {
      "[1] in [value]" => "pattern bindings require a case/in arm",
      "[1] in Array[1]" => "class-qualified array patterns",
      "[1, 2, 3] in [*, 2, *]" => "unsupported pattern find_pattern_node",
      "pin = 2; [1] in [^(pin)]" => "unsupported pattern pinned_expression_node",
      "pin = [2]; [[1]] in [^pin]" => "pins require a scalar local",
      "case {name: 2}; in {name: \"two\"}; puts 2; end" => "Expected Integer for pattern literal",
      "case {1 => 2}; in {name:}; puts name; end" => "Expected Integer for hash pattern key",
      "case [1]; in {name:}; puts name; end" => "hash pattern requires a typed Hash",
      "case [[1]]; in [values]; values << 2; end" => "cannot mutate a borrowed Array",
      "name = 1; case [2]; in [name]; puts name; end" => "would reassign an existing local",
      "value = case [1]; in [1]; 1; else; \"two\"; end" => "case/in branches must return the same type"
    }
    cases.each do |source, message|
      File.write(path, source)
      _, error, status = Open3.capture3(*CLI, "emit", path)
      raise "unexpected diagnostic for #{source}: #{error}" if status.success? || !error.include?(message) || !error.include?("#{path}:")
    end
  end

  def verify_repl(path)
    compiler = RustyRuby::ReplCompiler.new(path)
    compiler.commit(compiler.prepare("row = [1, 2, 3]"))
    pattern = compiler.prepare("case row\nin [1, *remaining] then remaining.length\nelse 0\nend")
    raise "REPL did not compile case/in" unless pattern.rust.include?("r2r_pattern_subject")
    compiler.commit(pattern)
    raise "REPL leaked a pattern local" unless compiler.completion.candidates("remain").empty?
    predicate = compiler.prepare("row in [1, *, 3]")
    raise "REPL did not compile an in predicate" unless predicate.rust.include?(".is_some()")
  end
end

Dir.mktmpdir("rustyruby-patterns-") do |directory|
  path = File.join(directory, "patterns.rb")
  PatternChecks.verify_execution(path)
  PatternChecks.verify_miss(path)
  PatternChecks.verify_rejections(path)
  PatternChecks.verify_repl(File.join(directory, "repl.rb"))
end
puts "Typed patterns passed CRuby parity, fallback, diagnostics, and REPL compilation."
