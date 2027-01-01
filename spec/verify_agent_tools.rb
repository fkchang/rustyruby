# frozen_string_literal: true

require "json"
require "open3"
require "tmpdir"

module AgentToolChecks
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")].freeze
  NORMALIZE = File.join(ROOT, "examples/agent_tools/normalize.rb")
  LOOKUP = File.join(ROOT, "examples/agent_tools/lookup_test.rb")
  module_function

  def cli(*args, success: true)
    out, err, status = Open3.capture3({"XDG_CACHE_HOME" => Dir.pwd},*CLI,*args)
    raise "#{args.inspect}\n#{out}#{err}" unless status.success? == success
    success ? out : out + err
  end

  def help
    overview = cli("--help")
    %w[map verify parity test].each do |command|
      raise overview unless overview.include?(command)
      details = cli(command, "--help")
      raise details unless details.include?("Try: rustyrb #{command} ")
    end
  end

  def verify
    File.write("main.rb", "require_relative 'rules'\nputs count([1, 2])\n")
    File.write("rules.rb", "def count(xs) = xs.size\n")
    cli("verify","main.rb",success:false)
    raise "implicit write" unless File.read("rules.rb").include?(".size")
    cli("verify","--repair","main.rb","--out","app")
    raise "repair" unless File.read("rules.rb").include?(".length") && `./app` == "2\n"
    cli("verify","--repair","main.rb","--out","app",success:false)
    cli("verify","--tests",LOOKUP,"main.rb")
    File.write("rules.rb","def count(xs) = xs.size\nunknown()\n")
    cli("verify","--repair","main.rb",success:false)
    raise "partial write" unless File.read("rules.rb").include?(".size")
    cli("verify","--cached","main.rb",success:false)
    cli("verify","--repair","--plugin","missing","main.rb",success:false)
  end

  def parity
    2.times do
      result = JSON.parse(cli("parity","--json","--seed","89",NORMALIZE))
      raise result.inspect unless result["ok"] && result["cases"] == 512
    end
    File.write("wrong.rb", File.read(NORMALIZE).sub(".uniq.sort",".sort"))
    report = JSON.parse(cli("parity","--oracle",NORMALIZE,"--json","wrong.rb",success:false))
    raise report.inspect unless report.dig("reduced","input") == "0,0" && report["row"] == 5
    File.write("case.txt",report.dig("reduced","input")+"\n")
    cli("parity","--input","case.txt","--oracle",NORMALIZE,"wrong.rb",success:false)
    cli("parity","--cases","0",NORMALIZE,success:false)
    cli("parity","--seed","1","--input","case.txt",NORMALIZE,success:false)
  end

  def parity_inputs
    File.write("words.rb", 'STDIN.each_line.with_index(1) { |line, _number| puts line.chomp }')
    cli("parity","--generator","words","--cases","16","words.rb")
    File.binwrite("case.txt","\xff")
    cli("parity","--input","case.txt","words.rb",success:false)
    File.write("single.rb","puts 42\n")
    cli("parity","single.rb",success:false)
  end

  def budget
    2.times do
      report = cli("test","--cached",LOOKUP)
      raise report unless report.include?("allocations: 0") && !report.include?("reused")
    end
    changed = File.read(LOOKUP).sub('!table.fetch(key, "").empty?', "value = table.fetch(key, \"\")\n  !value.empty?")
    File.write("copy.rb",changed)
    error = cli("test","copy.rb",success:false)
    raise error unless error.include?("allocation budget exceeded")
    cli("test","--max-allocs","1",LOOKUP,success:false)
    File.write("all.rb", 'describe "math" do; it("adds") { assert_equal 3, 1 + 2 }; end')
    raise "not measured" unless cli("test","--max-allocs","0","all.rb").include?("allocations: 0")
    cli("test","--max-allocs","-1","all.rb",success:false)
    cli("test","--max-allocs","0","--cached","all.rb",success:false)
  end

  def write_sources
    File.write("left.rb", "module Left; def value = 1; end\nmodule Right; def value = 2; end\n")
    File.write("client.rb", <<~APP)
      File.write("BAD","oops")
      class Client
        include Left, Right
        def helper = 0
        def run(other)
          value
          other.helper
          send(:helper)
          helper
        end
      end
    APP
  end

  def source
    write_sources
    assert_graph
    File.write("extra.rb","class Client; def helper = 3; end\n")
    cli("map","--source","--focus","Client#helper",".",success:false)
    File.write("broken.rb","def broken(\n")
    cli("map","--source",".",success:false)
    cli("map","--source","--effects","client.rb",success:false)
  end

  def assert_graph
    args = %w[map --source --json --focus Client#run .]
    json = cli(*args)
    raise "executed or unstable" if File.exist?("BAD") || json != cli(*args)
    rows = JSON.parse(json)["methods"].to_h { |m| [m["id"],m] }
    raise json unless rows["Client#helper"]["callers"] == ["Client#run"]
    raise json unless rows["Client#run"]["unresolved"].map { |u| u["name"] } == %w[value helper send]
    app = cli("map","--source","--compact","--focus","RustyRuby::Application#call_expr",File.join(ROOT,"lib/rustyruby"))
    raise app unless app.include?("RustyRuby::AppRules#helper_call")
  end
end

%i[help verify parity parity_inputs budget source].each do |operation|
  Dir.mktmpdir { |dir| Dir.chdir(dir) { AgentToolChecks.public_send(operation) } }
  puts "#{operation} passed"
end
