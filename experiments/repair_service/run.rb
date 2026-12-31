# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "open3"
require "timeout"
require "tmpdir"

module RepairStudy
  ROOT = File.expand_path("../..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")].freeze
  ROUNDS = 7
  module_function

  def client(input, out, mode)
    lambda do |op = "check"|
      input.puts JSON.generate(op: op) unless mode == :watch
      line = Timeout.timeout(8) { out.gets }
      raise "no reply" unless line
      JSON.parse(line)
    end
  end

  def measure_map(request, data, mode)
    if mode == :serve
      data[:map_ms] = Array.new(ROUNDS) do
        time do
          reply = request.call("map")
          raise "map not reused" unless reply["reused"] && reply["result"]["methods"].size == 4
        end
      end
    end
  end

  def verify_output
    input = "Ada,95\nMax,80\nCy,72\n"
    expected = "Ada: 95 (distinction)\nMax: 80 (qualified)\n"
    [[RbConfig.ruby,"list.rb"],[*CLI,"run","list.rb"]].each do |cmd|
      out,err,status = Open3.capture3(*cmd, stdin_data: input)
      raise "parity: #{err}#{out}" unless status.success? && out == expected
    end
  end

  def tick = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  def time
    start = tick
    yield
    ((tick - start) * 1000).round(3)
  end

  def one_shot
    out, err, status = Open3.capture3(*CLI, "check", "--json", "list.rb")
    result = JSON.parse(out)
    raise err unless err.empty? && status.success? == result.fetch("ok")
    result
  end

  def session(mode)
    args = mode == :watch ? %w[check --json --watch] : %w[serve]
    start = tick
    Open3.popen3(*CLI, *args, "list.rb") do |input,out,err,waiter|
      request = client(input, out, mode)
      begin
        raise "initial failure" unless request.call.fetch("ok")
        yield request, ((tick - start) * 1000).round(3)
      ensure
        input.close
        Process.kill("INT",waiter.pid) if mode == :watch && waiter.alive?
        Process.kill("KILL",waiter.pid) unless waiter.join(3)
        warn err.read if waiter.value.exitstatus != (mode == :watch ? 130 : 0)
      end
    end
  end

  def save(source)
    File.binwrite("edit.rb",source)
    File.rename("edit.rb","rules.rb")
  end

  def repair
    save(@broken)
    result = yield
    raise "invalid edit accepted" if result.fetch("ok")
    diagnostic = result["diagnostic"] || result.fetch("entries").first.fetch("diagnostic")
    raise "wrong file" unless File.identical?(diagnostic.fetch("path"),"rules.rb")
    bytes = File.binread("rules.rb")
    fix = diagnostic.fetch("repair")
    range = fix.fetch("start_byte")...fix.fetch("end_byte")
    raise "stale" unless Digest::SHA256.hexdigest(bytes) == fix.fetch("source_sha256") && bytes[range] == fix.fetch("original")
    bytes[range] = fix.fetch("replacement")
    raise "unexpected edit" unless bytes == @fixed
    save(bytes)
    raise "failed recheck" unless yield.fetch("ok")
  end

  def measure(mode)
    save(@fixed)
    if mode == :cli
      repair { one_shot }
      return {cycle_ms: Array.new(ROUNDS) { time { repair { one_shot } } }}
    end
    session(mode) do |request,startup|
      repair { request.call }
      cycles = Array.new(ROUNDS) { time { repair { request.call } } }
      data = {startup_ms: startup, cycle_ms: cycles}
      measure_map(request, data, mode)
      data
    end
  end

  def run
    files = %w[list.rb data.rb rules.rb]
    files.each { |f| FileUtils.cp(File.join(ROOT,"examples/score_report",f),f) }
    source = File.binread("rules.rb")
    @broken = source.sub('"distinction"', '"DISTINCTION".downcase(:ascii)')
    @fixed = source.sub('"distinction"', '"DISTINCTION".tr("A-Z", "a-z")')
    revision = IO.popen(["git", "-C", ROOT, "rev-parse", "HEAD"], &:read).strip
    data = {ruby: RUBY_DESCRIPTION, rust: IO.popen(["rustc", "--version"], &:read).strip,
            revision: revision, rounds: ROUNDS, input_sha256: Digest::SHA256.hexdigest(@broken)}
    %i[cli watch serve].each { |mode| data[mode] = measure(mode) }
    verify_output
    data
  end
end

Dir.mktmpdir { |d| Dir.chdir(d) { puts JSON.pretty_generate(RepairStudy.run) } } if $PROGRAM_NAME == __FILE__
