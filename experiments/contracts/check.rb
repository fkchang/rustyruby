require "open3"
require "tmpdir"
require_relative "contract"

class Check
  COMPILER = File.expand_path("../../bin/rustyrb", __dir__)

  def self.samples
    random = Random.new(42)
    edges = [-1, 0, 1, 2, 99, 100, 101, 999_999, 1_000_000, 1_000_001]
    boundaries = edges.product([-1, 0, 1, 49, 50, 51, 99, 100, 101])
    boundaries | Array.new(100) { [random.rand(0..1_000_000), random.rand(0..100)] }
  end

  def initialize(source, policy = File.expand_path("policy.rb", __dir__).delete_prefix(Dir.pwd + "/"))
    @source = source
    @contract = Contract.new(source, policy)
  end

  def run(samples = Check.samples)
    inputs, excluded = samples.partition { |args| !@contract.rejection(args) }
    raise ArgumentError, "no inputs satisfy requirements" if inputs.empty?
    puts "#{@source}  checked inputs=#{inputs.size}  excluded=#{excluded.size}"
    Dir.mktmpdir do |dir|
      program = File.join(dir, "calls.rb")
      calls = inputs.map { |args| "puts #{@contract.name}(#{args.join(', ')})" }
      File.write(program, [File.read(@source), *calls].join("\n"))
      ruby = execute(program, inputs.size, RbConfig.ruby)
      native = execute(program, inputs.size, RbConfig.ruby, COMPILER, "run")
      compare(inputs, ruby, native)
    end
  end

  def compare(inputs, ruby, native)
    mismatches = inputs.each_index.select { |i| ruby[i] != native[i] }
    puts "parity mismatches=#{mismatches.size}"
    if (i = mismatches.first)
      puts "#{@contract.call_label(inputs[i])} CRuby=#{ruby[i]} RustyRuby=#{native[i]}"
    end

    failures = { "CRuby" => ruby, "RustyRuby" => native }.sum do |runtime, results|
      report_failures(runtime, inputs, results)
    end
    mismatches.empty? && failures.zero?
  end

  private

  def report_failures(runtime, inputs, results)
    count = 0
    inputs.each_with_index do |args, index|
      result = results.fetch(index)
      rules = @contract.violations(args, result)
      next if rules.empty?
      if count.zero?
        puts "#{runtime} #{@contract.call_label(args)} result=#{result}"
        rules.each { |rule| puts "  #{rule.location} ensures #{rule.description}" }
      end
      count += 1
    end
    puts "#{runtime} contract failures=#{count}"
    count
  end

  def execute(program, count, *command)
    output, errors, status = Open3.capture3(*command, program, chdir: File.dirname(program))
    raise "#{command.join(' ')} failed (#{status}): #{errors}" unless status.success?
    lines = output.lines
    raise "expected #{count} integer results" unless lines.size == count
    lines.map { |line| Integer(line, 10) }
  end
end

if $PROGRAM_NAME == __FILE__
  abort "usage: ruby check.rb SOURCE.rb" unless ARGV.size == 1
  exit Check.new(ARGV.first).run
end
