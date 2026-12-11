require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

cli = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
Dir.mktmpdir("rustyruby-results-") do |directory|
  existing = File.join(directory, "existing.txt")
  missing = File.join(directory, "missing.txt")
  File.write(existing, "hello")
  source = <<~'SOURCE'
    def checked(value)
      returns Result.of(Integer, String)
      if value < 0
        Err("negative")
      else
        Ok(value * 2)
      end
    end
    def advance(value)
      returns Result.of(Integer, String)
      number = checked(value).value!
      puts "AFTER"
      Ok(number + 1)
    end
    def read_text(path)
      returns Result.of(String, IOError)
      text = File.read_result(path).value!
      Ok(text)
    end
    def forward(outcome)
      returns Result.of(String, IOError)
      text = outcome.value!
      Ok(text)
    end
    class Loader
      def load(path)
        returns Result.of(String, IOError)
        result = File.read_result(path)
        case result
        in Ok(text)
          return Ok(text)
        in Err(error)
          return Err(error)
        end
      end
    end
    loader = Loader.new
    puts loader.load(EXISTING_PATH).expect("loaded")
    failed = advance(-1)
    puts failed.err?
    puts failed
    case failed
    in Ok(value)
      puts value
    in Err(error)
      puts error
    end
    success = advance(3)
    puts success.ok?
    puts success.expect("success expected")
    native = read_text(MISSING_PATH)
    puts native.err?
    puts "native=#{native.err?}"
    case native
    in Ok(text)
      puts text
    in Err(error)
      puts error.message.length > 0
    end
    present = forward(File.read_result(EXISTING_PATH))
    case present
    in Ok(text)
      puts text
    in Err(error)
      puts error.message
    end
    result = Result.of(Integer, String).ok(9)
    moved = result
    puts moved.expect("present")
    result = Result.of(Integer, String).err("new value")
    puts result
    [1].each { |n| puts n }
    print_then_move = Result.of(Integer, String).ok(2)
    puts print_then_move, print_then_move.expect("present")
    def read_many(path)
      returns Result.of(Integer, IOError)
      count = 0
      [1, 2].each do |n|
        result = File.read_result(path)
        text = result.value!
        count += text.length
      end
      Ok(count)
    end
    puts read_many(EXISTING_PATH).expect("read twice")
  SOURCE
  source = source.gsub("MISSING_PATH", missing.inspect).gsub("EXISTING_PATH", existing.inspect)
  path = File.join(directory, "main.rb")
  File.write(path, source)
  compiled = RustyRuby::Application.new(path).compile
  raise "native error erased" unless compiled.source.include?("Result<String, std::io::Error>")
  out, err, status = Open3.capture3(*cli, "run", path)
  expected = "hello\ntrue\nErr(\"negative\")\nnegative\nAFTER\ntrue\n7\ntrue\nnative=true\ntrue\nhello\n9\nErr(\"new value\")\n1\nOk(2)\n2\n10\n"
  raise "Result execution failed:\n#{out}\n#{err}" unless status.success? && out == expected && err.empty?

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare('r = Result.of(Integer, String).ok(1)'))
  checks = {
    'r.value!' => "requires a helper declared",
    'Ok(1)' => "needs a returns",
    'Result.of(Integer, String).ok("wrong")' => "Expected Integer for Ok payload",
    "case r\nin Ok(v)\n v\nend" => "exactly Ok",
    "case r\nin Ok(v)\n v\nin Ok(e)\n e\nend" => "duplicate Ok",
    "case r\nin Ok(v)\n r.ok?\nin Err(e)\n false\nend" => "has been moved",
    'copy = r; r.ok?' => "has been moved",
    '[r]' => "cannot be stored in arrays",
    'while r.expect("bad") > 0; puts 1; end' => "cannot consume an outer Result",
    'if true; r.expect("yes"); end; r.ok?' => "has been moved",
    'if r.expect("x").positive?; puts r.ok?; else; puts 0; end' => "has been moved",
    'if r.expect("x").positive?; puts 1; else; puts r.err?; end' => "has been moved",
    'puts(if r.expect("x").positive? then r.ok? else false end)' => "has been moved",
    'puts(if r.expect("x").positive? then true else r.err? end)' => "has been moved",
    '[1, 2].each { |n| r.expect("bad") }' => "cannot consume an outer Result",
    'if true; r = Result.of(Integer, String).ok(2); end; nil' => "reassigning an owned Result",
    "def wrong\n returns Result.of(Integer, String)\n Ok(1.5)\nend\nwrong" => "Expected Integer for Ok payload",
    "def wrong\n returns Result.of(String, String)\n text = File.read_result(#{missing.inspect}).value!\n Ok(text)\nend\nwrong" => "propagated error",
    "def wrong\n returns Result.of(Integer, String)\n [1].map { |n| Result.of(Integer, String).ok(n).value! }\n Ok(1)\nend\nwrong" => "requires a helper declared"
  }
  checks.each do |input, expected_error|
    begin
      compiler.prepare(input)
      raise "accepted invalid Result: #{input}"
    rescue RustyRuby::Unsupported => error
      raise "unexpected error for #{input}: #{error.message}" unless error.message.include?(expected_error)
    end
  end
  raise "rejected input consumed r" unless compiler.completion.candidates("r.er") == ["r.err?"]
  File.write(path, "r = Result.of(Integer, String).ok(1)\nputs(if r.expect(\"x\").positive? then r.ok? else false end)\n")
  _, err, status = Open3.capture3(*cli, "emit", path)
  raise "predicate move lacked Ruby source location: #{err}" unless !status.success? && err.include?("#{path}:2:") && err.include?("r has been moved")
  valid = File.join(directory, "predicate_valid.rb")
  File.write(valid, <<~'SOURCE')
    left = Result.of(Integer, String).ok(1)
    if left.expect("left").positive?
      puts "yes"
    else
      puts "no"
    end
    right = Result.of(Integer, String).ok(-1)
    answer = if right.expect("right").positive? then 1 else 2 end
    puts answer
  SOURCE
  out, err, status = Open3.capture3(*cli, "run", valid)
  raise "valid predicate consumption failed: #{out}#{err}" unless status.success? && out == "yes\n2\n" && err.empty?
  compiler.commit(compiler.prepare('moved = r'))
  begin
    compiler.prepare('r.ok?')
    raise "moved value was readable"
  rescue RustyRuby::Unsupported => error
    raise error.message unless error.message.include?("has been moved")
  end
  raise "moved name offered" unless compiler.completion.candidates("r.").empty?
  raise "_ lost its Result type" unless compiler.completion.candidates("_.er") == ["_.err?"]
  # Results in separate source files must have distinct owned storage.
  File.write(File.join(directory, "second.rb"), 'second = Result.of(Integer, String).ok(22); puts second.expect("second")')
  File.write(path, "first = Result.of(Integer, String).ok(11)\nrequire_relative 'second'\nputs first.expect(\"first\")\n")
  out, err, status = Open3.capture3(*cli, "run", path)
  raise "multi-file Results collided: #{out}\n#{err}" unless status.success? && out == "22\n11\n" && err.empty?
  puts "Result compiler: propagation, exhaustive matching, native non-Clone errors, borrowed display, moves, diagnostics, and rejection isolation passed."

  if (engine = ENV["RUSTYRUBY_EVCXR"])
    input = <<~'SOURCE'
      def load(path)
        returns Result.of(String, IOError)
        text = File.read_result(path).value!
        Ok(text)
      end
      r = load(MISSING_PATH)
      r.err?
      r
      case r
      in Ok(text)
        puts text
      in Err(error)
        puts error.message.length > 0
      end
      r.ok?
      r = load(EXISTING_PATH)
      _.ok?
      r.expect("exists")
      r.ok?
      value = Result.of(Integer, String).ok(5)
      alias_value = value
      value.ok?
      _.ok?
      case alias_value
      in Ok(number)
        puts number
      in Err(error)
        puts error
      end
      saved = Result.of(Integer, String).ok(1)
      saved = Result.of(Integer, String).ok(2); _.expect("old binding")
      saved.expect("new binding")
      \quit
    SOURCE
    input = input.gsub("MISSING_PATH", missing.inspect).gsub("EXISTING_PATH", existing.inspect)
    out, err, status = Open3.capture3(*cli, "repl", "--evcxr", engine, stdin_data: input)
    raise "live Result failure:\n#{out}\n#{err}" unless status.success? && !err.match?(/Native evaluation failed|Runtime error:/)
    raise "native Err was not retained: #{out}" unless out.lines.grep(/=> Err\(IOError\(/).length == 2
    raise "successful native read missing: #{out}" unless out.include?('=> Ok("hello")') && out.include?('=> "hello"')
    raise "move checks missing: #{err}" unless err.scan("has been moved").length == 3
    raise "Result matching failed: #{out}" unless out.include?("5\n=> nil\n") && out.end_with?("=> 1\n=> 2\n")
    puts "Live REPL: Err-as-data, native error persistence, _, borrowed display, exhaustive matching, move rejection, and rebinding passed."
    out, err, status = Open3.capture3(*cli, "repl", "--evcxr", engine, stdin_data: <<~'SOURCE')
      r = Result.of(Integer, String).err("failure")
      r.expect("explicit failure")
      _
      \quit
    SOURCE
    raise "expect did not panic/reset: #{out}\n#{err}" unless status.success? && err.include?("Runtime error: explicit failure") && err.include?("Session reset") && out.end_with?("=> nil\n")
    puts "Result expect: explicit panic resets the REPL; Err values alone do not."

  end
end
