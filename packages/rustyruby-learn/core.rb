rust_import "os_pipe::ProcessStream", as: :ProcessStream

action = ARGV.fetch(0, "")
root = ARGV.fetch(1, "")
id = ARGV.fetch(2, "")
compiler = ARGV.fetch(3, "")

if action == "catalog"
  puts "item\thello\tHello\trun"
  puts "item\ttransform\tCollection transformation\trun"
  puts "item\tnative-spec\tNative describe/it spec\tspec"
  exit 0
end

unless id == "hello" || id == "transform" || id == "native-spec"
  puts "error\tunknown example"
  exit 2
end

if action == "select"
  puts "selected\t" + id
  exit 0
end

file = if id == "hello"
  "hello.rb"
elsif id == "transform"
  "transform.rb"
else
  "native_spec.rb"
end
path = root + "/examples/" + file

if action == "source"
  loaded = File.read_result(path)
  missing = loaded.err?
  source = case loaded
  in Ok(text)
    text
  in Err(_error)
    ""
  end
  if missing
    puts "error\tunable to read source"
    exit 2
  end
  lines = source.lines
  lines.each_with_index do |line, _index|
    puts "source\t" + line.chomp
  end
  exit 0
end

unless action == "run" || action == "check"
  puts "error\tunknown action"
  exit 2
end

if compiler == ""
  puts "error\tcompiler path required"
  exit 2
end

puts "started\t" + action + "\t" + id
command = ProcessStream.command(compiler)
if id == "native-spec"
  command = command.arg("test").arg("--format").arg("native").arg(path)
else
  command = command.arg("run").arg(path)
end
stream = command.start
stream.wait

retained = 0
actual = ""
truncated = false
stream_error = false
finished = false
status = "failed"
exit_code = -1

until finished
  event = stream.poll
  kind = event.kind
  if kind == "line" || kind == "read_error" || kind == "cleanup_error" || kind == "process_error"
    line = event.text
    line = kind + ": " + line unless kind == "line"
    stream_error = true unless kind == "line"
    kept = ""
    characters = line.chars
    characters.each_with_index do |character, _index|
      if retained < 4096
        kept = kept + character
        retained = retained + 1
      elsif !truncated
        puts "truncated\t4096"
        truncated = true
      end
    end
    if retained < 4096
      retained = retained + 1
      actual = actual + kept + "\n" if kind == "line"
      puts "output\t" + kept
    elsif kept != ""
      puts "output\t" + kept
    elsif !truncated
      puts "truncated\t4096"
      truncated = true
    end
  elsif kind == "exit"
    exit_code = event.exit_code
    status = exit_code == 0 ? "passed" : "failed"
    finished = true
  elsif kind == "signal"
    status = "signal"
    finished = true
  elsif kind == "spawn_error"
    puts "output\tCannot start RustyRuby compiler: " + event.text
    status = "spawn_error"
    finished = true
  end
end
stream.close

if status == "passed" && stream_error
  status = "stream_error"
end
if status == "passed" && action == "check" && id != "native-spec"
  expected = id == "hello" ? "Hello from RustyRuby\n" : "RUBY, RUST, NATIVE\n"
  status = "failed" unless actual == expected && !truncated
end
puts "result\t#{status}\t#{exit_code}"
