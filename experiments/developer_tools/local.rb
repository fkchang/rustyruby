# frozen_string_literal: true

require "json"
require "open3"
require "tmpdir"
require "rbconfig"

module LocalChecks
  ROOT = File.expand_path("../..", __dir__)
  BIN = [RbConfig.ruby,File.join(ROOT,"bin/rustyrb")].freeze
  LOOKUPS = 1000
  module_function

  def run(*args,success:true)
    out,err,status = Open3.capture3(*BIN,*args)
    raise "#{args}: #{out}#{err}" unless status.success? == success
    out+err
  end

  def parity(dir)
    source = File.join(ROOT,"examples/agent_tools/normalize.rb")
    fault = File.join(dir,"wrong.rb")
    File.write(fault,File.read(source).sub(".uniq.sort",".sort"))
    [4512,89].map do |seed|
      args = ["parity","--seed",seed.to_s,"--json"]
      valid = JSON.parse(run(*args,source))
      result = JSON.parse(run(*args,"--oracle",source,fault,success:false))
      raise result.inspect unless valid["ok"] && result.dig("reduced","input") == "0,0"
      {seed:seed,passed:valid.fetch("cases"),original:result.fetch("original"),reduced:result.fetch("reduced")}
    end
  end

  VALUE_BYTES = 4096
  LOOKUP = <<~RUBY_SOURCE
      require "minitest/autorun"
      def hits(table, key)
        count = 0
        #{LOOKUPS}.times do
          count += 1 unless table.fetch(key, "").empty?
        end
        count
      end
      describe "budget" do
        it "checks a stored value" do
          table = {1 => "#{"a"*VALUE_BYTES}"}
          assert_allocations(0) do
            assert_equal #{LOOKUPS}, hits(table, 1)
          end
        end
      end
  RUBY_SOURCE

  def budget(dir)
    file = File.join(dir,"test.rb")
    File.write(file,LOOKUP)
    normal = run("test",file)
    File.write(file,LOOKUP.sub('count += 1 unless table.fetch(key, "").empty?', "value = table.fetch(key, \"\")\n    count += 1 unless value.empty?"))
    copy = run("test",file,success:false)
    raise copy unless copy.include?("allocation budget exceeded")
    {calls:LOOKUPS,bytes:VALUE_BYTES,borrowed:Integer(normal[/allocations: (\d+)/,1]),copy:Integer(copy[/allocations: (\d+)/,1])}
  end

  def navigation
    directory = File.join(ROOT,"lib/rustyruby")
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    graph = JSON.parse(run("map","--source","--json",directory))
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC)-start
    methods = graph["methods"].to_h { |m| [m["id"],m] }
    verify_edges(methods)
    {files:graph["files"],method_ids:methods.size,cli_ms:(elapsed*1000).round(2),verified_edges:8}
  end

  def verify_edges(methods)
    edges = {"Commands.run"=>%w[Commands.program Commands.compile_native],
             "Check#poll"=>%w[Check#inspect_entry Check#report],
             "Application#call_expr"=>%w[AppRules#helper_call AppData#data_expr],
             "RepairLoop#run"=>%w[RepairLoop#prepare RepairLoop#publish]}
    edges.each do |id,names|
      calls = methods.fetch("RustyRuby::#{id}").fetch("callees")
      raise id unless names.all? { |name| calls.include?("RustyRuby::#{name}") }
    end
    unknown = methods.fetch("RustyRuby::Commands.program").fetch("unresolved")
    raise "dynamic call resolved" unless unknown.any? { |call| call["name"] == "compile" }
  end
end

Dir.mktmpdir do |dir|
  puts JSON.pretty_generate(ruby:RUBY_DESCRIPTION, parity:LocalChecks.parity(dir),
    budget:LocalChecks.budget(dir), navigation:LocalChecks.navigation)
end
