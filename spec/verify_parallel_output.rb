require "open3"
require "tmpdir"
require "rbconfig"

module ParallelOutputChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
  REPETITIONS = 10_000
  SOURCE = <<~'APP'
    require "parallel"

    def report(name)
      REPETITIONS.times do
        puts "Starting #{name}"
        puts "Ready #{name}\n"
        warn "Warning #{name}"
        warn "Retry #{name}\n"
      end
      true
    end

    names = ["billing", "marketing"]
    results = Parallel.map(names, in_threads: 2) { |name| report(name) }
    exit 1 unless results.all?
  APP

  def self.check_lines(stream, output, messages)
    # Scheduling can change the order, but each record needs exactly one newline.
    expected = messages.product(%w[billing marketing]).to_h do |message, name|
      ["#{message} #{name}\n", REPETITIONS]
    end
    counts = output.each_line.tally
    return if counts == expected

    unexpected = counts.except(*expected.keys).first(3)
    raise "#{stream} line counts #{counts.slice(*expected.keys).inspect}, unexpected #{unexpected.inspect}"
  end

  def self.verify
    Dir.mktmpdir("parallel-output") do |dir|
      source = File.join(dir, "main.rb")
      File.write(source, SOURCE.sub("REPETITIONS", REPETITIONS.to_s))
      out, err, status = Open3.capture3(*CLI, "run", source)
      raise "parallel output failed: #{err.lines.first(5).join}" unless status.success?
      check_lines("stdout", out, %w[Starting Ready])
      check_lines("stderr", err, %w[Warning Retry])
    end
    puts "Concurrent puts and warn preserved complete lines on both streams."
  end
end

ParallelOutputChecks.verify
