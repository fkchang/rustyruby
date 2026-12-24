require "open3"
require "rbconfig"
require "tmpdir"

module ParallelIOChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
  IO_TIMEOUT = 5
  REPETITIONS = 5_000
  WORKERS = %w[billing marketing orders support].freeze

  GROUPS = <<~'APP'
    require "parallel"

    def report(name)
      REPETITIONS.times do
        print "print:", name, "\n"
        puts "begin:#{name}", "end:#{name}\n"
        puts ["first:#{name}", "last:#{name}"]
        warn "warning:#{name}", "retry:#{name}\n"
      end
      name
    end

    warn
    names = WORKERS
    results = Parallel.map(names, in_threads: 4) { |name| report(name) }
    exit 1 unless results.join(",") == names.join(",")
  APP

  INPUT = <<~'APP'
    require "parallel"

    def next_line(name)
      STDIN.gets.to_s
    end

    STDIN.each_line.with_index(1) do |line, index|
      puts index, line
      puts STDIN.gets.to_s
      output = Parallel.map(["worker"], in_threads: 2) { |name| next_line(name) }
      puts output
    end
  APP

  # Holding stdout across to_s would prevent the worker from ever returning.
  FORMATTER = <<~'APP'
    require "parallel"
    def log_entry(number)
      puts "worker #{number}"
      number
    end
    Entry = Data.define(:id) do
      def to_s
        values = Parallel.map([id], in_threads: 2) { |item| log_entry(item) }
        values.join(",")
      end
    end
    puts
    puts "outer", Entry.new(7)
    print "first ", Entry.new(8), "\n"
  APP

  def self.check_groups(stream, output, groups)
    expected = groups.product(WORKERS).to_h do |prefixes, name|
      [prefixes.map { |prefix| "#{prefix}:#{name}\n" }.join, REPETITIONS]
    end
    # Match whole calls in any order. Every byte must belong to a call.
    pattern = Regexp.union(expected.keys)
    counts = output.scan(pattern).tally
    return if counts == expected && output.bytesize == expected.keys.sum(&:bytesize) * REPETITIONS

    raise "#{stream} split, lost or duplicated a call: #{counts.inspect}"
  end

  def self.stress(path)
    File.write(path, GROUPS.sub("REPETITIONS", REPETITIONS.to_s).sub("WORKERS", WORKERS.inspect))
    out, err, status = Open3.capture3(*CLI, "run", path)
    raise err.lines.first(5).join unless status.success?
    check_groups("stdout", out, [%w[print], %w[begin end], %w[first last]])
    check_groups("stderr", err, [%w[warning retry]])
  end

  def self.wait_for_output(process)
    return if process.join(IO_TIMEOUT)

    Process.kill("KILL", process.pid)
    process.join
    raise "I/O stalled after #{IO_TIMEOUT}s"
  end

  def self.run_bounded(path, input)
    binary = path.delete_suffix(".rb")
    _, error, status = Open3.capture3(*CLI, "build", path, "--out", binary)
    raise error unless status.success?
    Open3.popen2e(binary) do |writer, reader, process|
      writer.write(input)
      writer.close
      wait_for_output(process)
      output = reader.read
      raise output unless process.value.success?
      output
    end
  end

  def self.check_formatter(path)
    File.write(path, FORMATTER)
    actual = run_bounded(path, "")
    expected = "\nworker 7\nouter\n7\nworker 8\nfirst 8\n"
    raise "nested output split a call: #{actual.inspect}" unless actual == expected
  end

  def self.check_input(path)
    input = "one\ntwo\nthree\nfour\nfive\nsix\n"
    File.write(path, INPUT)
    expected, error, ruby_status = Open3.capture3(RbConfig.ruby, path, stdin_data: input)
    raise error unless ruby_status.success?
    actual = run_bounded(path, input)
    raise "nested STDIN: #{actual.inspect}, expected #{expected.inspect}" unless actual == expected
  end
end

Dir.mktmpdir("parallel-io") do |dir|
  ParallelIOChecks.stress(File.join(dir, "groups.rb"))
  ParallelIOChecks.check_input(File.join(dir, "input.rb"))
  ParallelIOChecks.check_formatter(File.join(dir, "formatter.rb"))
end
puts "Parallel output preserved call boundaries and nested stdin reads matched CRuby."
