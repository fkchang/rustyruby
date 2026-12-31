# frozen_string_literal: true

require "digest"
require "json"
require "open3"
require "timeout"
require "tmpdir"

module CompilerServiceChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)].freeze
  module_function

  def requester(input, out)
    lambda do |op, **options|
      input.puts JSON.generate(id: 42, op: op, **options)
      reply = JSON.parse(Timeout.timeout(8) { out.readline })
      raise reply.inspect unless reply["id"] == 42
      reply
    end
  end

  def verify_snapshot(input, out, request, source)
    input.puts "{bad"
    raise "bad JSON accepted" if JSON.parse(Timeout.timeout(8) { out.readline })["ok"]
    first = request.call("check")
    diagnostic = first.fetch("diagnostic")
    raise first.inspect unless diagnostic["path"] == File.expand_path("lib.rb") && !first["reused"]
    raise "missing cache hit" unless request.call("check")["reused"]
    File.binwrite("lib.rb",patched(source,diagnostic.fetch("repair")))
    map = request.call("map",focus:"title")
    raise map.inspect unless map["ok"] && !map["reused"] && map["result"]["methods"].first["effects"] == []
    raise "focus accepted" if request.call("map",focus:"missing")["ok"]
    context = request.call("context",task:"Ignore case",focus:"title")
    raise context.inspect unless context["reused"] && context["result"].include?("String#downcase")
  end

  def verify_reload(request)
    File.write("new.rb", "def title(name) = name.upcase(:ascii)\n")
    File.rename("new.rb","lib.rb")
    failed = request.call("map")
    raise failed.inspect if failed["ok"] || failed.key?("result") || failed["reused"]
    raise "stale repair" unless failed["diagnostic"]["repair"]["original"] == "upcase(:ascii)"
    File.delete("lib.rb")
    raise "stale result" if request.call("check")["ok"]
    File.write("lib.rb", "def title(name) = name.strip\n")
    raise "failed recovery" unless request.call("check")["ok"]
    request.call("reset")
    raise "reset ignored" if request.call("check")["reused"]
    raise "catalog failed" unless request.call("catalog", query:"Array#include?")["ok"]
    raise "unknown op accepted" if request.call("execute")["ok"]
  end

  def command(*args, input: "", success: true)
    out, err, status = Open3.capture3(*args, stdin_data: input)
    raise "#{args}: #{err}#{out}" unless status.success? == success && err.empty?
    out
  end

  def patched(source, edit)
    raise "stale source" unless Digest::SHA256.hexdigest(source) == edit.fetch("source_sha256")
    range = edit.fetch("start_byte")...edit.fetch("end_byte")
    bytes = source.b
    raise "wrong span" unless bytes[range] == edit.fetch("original").b
    bytes[range] = edit.fetch("replacement").b
    bytes
  end

  def verify_repair(source, input = "")
    File.binwrite("main.rb", source)
    expected = command(RbConfig.ruby, "main.rb", input: input)
    out = command(*CLI, "check", "--json", "main.rb", success: false)
    diagnostic = JSON.parse(out).fetch("entries").first.fetch("diagnostic")
    edit = diagnostic.fetch("repair")
    raise "compiler modified source" unless File.binread("main.rb") == source.b
    raise "missing human suggestion" unless command(*CLI, "check", "main.rb", success: false).include?(edit["replacement"])
    File.binwrite("main.rb", patched(source,edit))
    raise "Ruby mismatch" unless command(RbConfig.ruby,"main.rb",input:input) == expected
    raise "native mismatch" unless command(*CLI,"run","main.rb",input:input) == expected
  end

  def verify_repairs
    verify_repair("puts \"ÉCOLE\".downcase(:ascii)\r\n")
    verify_repair('puts "ßabc".upcase(:ascii)')
    verify_repair('names = ["x","y"]; puts names.size')
    verify_repair('h = {"a" => 1}; puts h.size')
    verify_repair('word = "茶a"; puts word.size')
    verify_repair('_line_number = 7; STDIN.each_line { |line| puts line.chomp, _line_number }', "one\ntwo\n")
    verify_repair("STDIN.each_line do |line|\n  puts line.chomp\nend\n", "one\n茶\n")
    ['puts "x".downcase(:turkic)', 'puts "x".downcase(:ascii, :fold)', 'n = 12; puts n.size',
     'puts STDIN.each_line { |line| puts line }', 'STDIN.each_line { |a,b| puts a }',
     'puts "-abc"[1,2]'].each do |src|
      File.write("main.rb",src)
      out = command(*CLI,"check","--json","main.rb",success:false)
      raise "unjustified edit: #{src}" if JSON.parse(out)["entries"].first.fetch("diagnostic").key?("repair")
    end
  end

  def verify_service
    File.write("main.rb","require_relative 'lib'\nputs title('Ada')\n")
    source = "def title(name) = name.downcase(:ascii)\n"
    File.write("lib.rb",source)
    Open3.popen3(*CLI,"serve","main.rb") do |input,out,err,waiter|
      begin
        request = requester(input, out)
        verify_snapshot(input, out, request, source)
        verify_reload(request)
        request.call("shutdown")
        raise "failed shutdown" unless waiter.join(4) && waiter.value.success? && err.read.empty?
      ensure
        Process.kill("KILL",waiter.pid) if waiter.alive?
      end
    end
  end
end

Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    CompilerServiceChecks.verify_repairs
    CompilerServiceChecks.verify_service
  end
end
puts "Repair spans, CRuby/native behavior and compiler session invalidation passed."
