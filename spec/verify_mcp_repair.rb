# frozen_string_literal: true

require "json"
require "open3"
require "tmpdir"
require "timeout"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repair_loop"

module MCPRepairChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)].freeze
  ORIGINAL = "word = \"ÉCOLE\".downcase(:ascii)\nputs word.size\n"
  FIXED = "word = \"ÉCOLE\".tr(\"A-Z\", \"a-z\")\nputs word.length\n"
  module_function

  TEAM = <<~APP
    class Team
      def initialize(members)
        @members = members
      end
      def hours
        @members.size * 40
      end
    end
    puts Team.new(["Ada", "Cy"]).hours
  APP

  def verify_links
    raise "outside" unless repair("--apply",success:false)["message"].include?("out-of-scope")
    File.symlink("../outside.rb","lib.rb")
    File.write("app.rb","require_relative 'lib'\nputs label('abc')\n")
    repair("--apply",success:false)
    File.unlink("lib.rb")
    File.link("../outside.rb","lib.rb")
    repair("--apply",success:false)
    File.unlink("lib.rb")
    File.write("lib.rb",File.read("../outside.rb"))
    repair("--apply")
    raise "helper" unless cli("run","app.rb") == "ABC\n"
    raise "escape" unless File.read("../outside.rb").include?(":ascii")
  end

  def verify_concurrent_save
    # Simulate another editor saving between validation and publication.
    racing = Class.new(RustyRuby::RepairLoop) do
      def publish(path, bytes)
        File.write(path,"puts 22\n")
        super
      end
    end
    File.write("app.rb",ORIGINAL)
    raise "race" if racing.new("app.rb").run(apply:true)[:ok] || File.read("app.rb") != "puts 22\n"
  end

  def rpc(input, out)
    receive = -> { JSON.parse(Timeout.timeout(6) { out.readline }) }
    send = lambda do |method,params = {}|
      input.puts JSON.generate(jsonrpc:"2.0",method:method,params:params,id:9)
      reply = receive.call
      raise reply.inspect unless reply["id"] == 9
      reply
    end
    [receive, send]
  end

  def handshake(input, receive, send)
    input.puts "{"
    raise "malformed" unless receive.call.dig("error","code") == -32700
    raise "handshake" unless send.call("tools/list")["error"]
    init = send.call("initialize",protocolVersion:"2025-11-25",capabilities:{},clientInfo:{name:"test",version:"1"})
    raise init.inspect unless init.dig("result","protocolVersion") == "2025-11-25"
    input.puts JSON.generate(jsonrpc:"2.0",method:"notifications/initialized")
    raise "ping" unless send.call("ping")["result"] == {}
    tools = send.call("tools/list").dig("result","tools")
    raise tools.inspect unless tools.map { |t| t["name"] }.sort == %w[catalog check context map repair]
  end

  def preview(send)
    call = ->(name,args={}) { send.call("tools/call",name:name,arguments:args) }
    raise "unknown tool" unless call.call("shell")["error"]
    raise "overriding entry" unless call.call("repair",entry:"outside.rb")["error"]
    raise "boolean" unless call.call("repair",apply:"true")["error"]
    raise "diagnostic" unless call.call("check").dig("result","isError")
    raise "preview" unless call.call("repair").dig("result","isError") == false && File.read("app.rb") == ORIGINAL
    call
  end

  def verify_write_mode(call, write)
    applied = call.call("repair",apply:true)
    if write
      raise applied.inspect unless File.read("app.rb") == FIXED && !applied.dig("result","isError")
      %w[map check].each { |op| raise op unless call.call(op).dig("result","isError") == false }
      raise "catalog" unless call.call("catalog",query:"String#tr").dig("result","isError") == false
      raise "context" unless call.call("context",task:"ignore case").dig("result","isError") == false
    else
      raise applied.inspect unless applied["error"] && File.read("app.rb") == ORIGINAL
    end
  end

  def cli(*args, success: true)
    out,err,status = Open3.capture3(*CLI,*args)
    raise [args,out,err].inspect unless status.success? == success && err.empty?
    out
  end

  def repair(*args, success: true)
    JSON.parse(cli("repair","--json",*args,"app.rb",success:success))
  end

  def verify_cli
    File.write("app.rb",ORIGINAL)
    File.chmod(0750,"app.rb")
    preview = repair
    raise preview.inspect unless preview["status"] == "preview" && preview["edits"].size == 2 && File.read("app.rb") == ORIGINAL
    done = repair("--apply")
    raise done.inspect unless done["status"] == "applied" && File.read("app.rb") == FIXED && File.stat("app.rb").mode & 0777 == 0750
    raise "behavior" unless cli("run","app.rb") == "5\n"
    raise "repeat" unless repair("--apply")["status"] == "clean"
    invalid = ORIGINAL + "unknown_method()\n"
    File.write("app.rb", invalid)
    result = repair("--apply",success:false)
    raise result.inspect unless result["status"] == "blocked" && File.read("app.rb") == invalid
    many = 'puts "a".upcase(:ascii)' + "\n"
    File.write("app.rb", many * 9)
    raise "limit" unless repair("--apply",success:false)["status"] == "limit" && File.read("app.rb") == many * 9
  end

  def verify_instance_field
    source = TEAM
    File.write("app.rb",source)
    expected, err, status = Open3.capture3(RbConfig.ruby, "app.rb")
    raise err unless status.success?
    raise "field" unless repair("--apply")["status"] == "applied"
    raise "field parity" unless cli("run","app.rb") == expected && expected == "80\n"
    File.write("app.rb",source.sub('["Ada", "Cy"]', "17"))
    raise "numeric size" unless repair("--apply",success:false)["status"] == "blocked"
  end

  def verify_scope
    Dir.mkdir("project")
    File.write("outside.rb", "def label(s) = s.upcase(:ascii)\n")
    File.write("project/app.rb","require_relative '../outside'\nputs label('abc')\n")
    Dir.chdir("project") do
      verify_links
    end
    verify_concurrent_save
  end

  def verify_server(write)
    File.write("app.rb",ORIGINAL)
    flags = write ? ["--allow-write"] : []
    Open3.popen3(*CLI,"mcp",*flags,"app.rb") do |input,out,err,waiter|
      begin
        receive, send = rpc(input, out)
        handshake(input, receive, send)
        call = preview(send)
        verify_write_mode(call, write)
        input.close
        raise "bad shutdown" unless waiter.join(4) && waiter.value.success? && err.read.empty?
      ensure
        Process.kill("KILL",waiter.pid) if waiter.alive?
      end
    end
  end
end

Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    MCPRepairChecks.verify_cli
    MCPRepairChecks.verify_instance_field
    MCPRepairChecks.verify_scope
    [false,true].each { |write| MCPRepairChecks.verify_server(write) }
  end
end
puts "Repair loop, bounds, stale input, MCP protocol and write gates passed."
