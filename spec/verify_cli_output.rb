# frozen_string_literal: true

require "json"
require "open3"
require "tmpdir"

module CLIOutputChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)].freeze
  module_function

  def invoke(*args, ok: true, format: "auto")
    out, err, status = Open3.capture3({"CODEX_THREAD_ID"=>"fixture", "RUSTYRB_FORMAT"=>format}, *CLI, *args)
    raise "#{args.inspect}: #{out}#{err}" unless status.success? == ok
    out + err
  end

  def navigation
    File.write("app.rb", "def twice(n) = n * 2\ndef total(x) = twice(x)\ndef run = total(4)\nputs run\n")
    %w[compiled source].each do |mode|
      args = ["map", *(mode == "source" ? ["--source"] : []), "--focus", "total", "app.rb"]
      answer = invoke(*args)
      raise answer unless ["= total", "< run", "> twice"].all? { |s| answer.include?(s) }
      human = invoke("--format=human",*args)
      raise human unless human.include?("callers: run") && human == invoke(*args,format:"human")
      json = invoke("--format=json",*args)
      raise json unless json == invoke("map","--json",*args.drop(1)) && JSON.parse(json)["focus"]=="total"
    end
    raise unless invoke("--format=compact","--help",format:"human").bytesize < invoke("--format=human","--help").bytesize
    invoke("--format=oops","--help",ok:false)
    invoke("--format=json","run","app.rb",ok:false)
    build = JSON.parse(invoke("--format=json","build","app.rb","--out","program"))
    raise build.inspect unless build["ok"] && build["stdout"].strip == File.expand_path("program")
    raise unless invoke("run","app.rb","--","--format=compact") == "8\n"
  end

  def discovery
    File.write("more.rb", "raise 'never run'\nclass Cart\n  def cost(n, tax: 0) = n + tax\n  def bill = cost(1)\nend\n")
    raise unless invoke("find","cos",".").include?("Cart#cost more.rb:3")
    raise unless invoke("show","Cart#cost",".","--sig").include?("Cart#cost(n, tax: 0)")
    raise unless invoke("show","Cart#cost",".","--callers").include?("Cart#bill")
    raise unless invoke("show","Cart#bill",".","--body").include?("def bill = cost(1)")
    raise unless invoke("show","Hash#fetch","--example").include?('puts h.fetch')
    sample = JSON.parse(invoke("--format=json","find","#"))
    raise sample.inspect unless sample["matches"].size == 20 && sample["total"] > 20
    raise unless invoke("guide","checks").include?("rustyrb check")
    invoke("show","Cart#cost",".","--sig","--body",ok:false)
    File.write("duplicate.rb","class Cart; def cost = 2; end")
    raise unless invoke("show","Cart#cost",".",ok:false).include?("ambiguous")
  end

  def feedback
    File.write("bad.rb","def count(xs) = xs.size\nputs count([1,2])\n")
    msg=invoke("check","bad.rb",ok:false)
    raise msg unless %w[bad.rb:1 size length].all? { |part| msg.include?(part) }
    raise unless invoke("--format=json","check","bad.rb",ok:false)==invoke("check","--json","bad.rb",ok:false)
    File.write("bad.rb",'puts "ABC".downcase(:ascii)')
    repair = invoke("check","bad.rb",ok:false)
    raise repair unless repair.include?('with tr("A-Z", "a-z")')
    File.write("suite.rb",'describe "math" do; it("adds") { assert_equal 3, 1 + 2 }; end')
    summary=invoke("test","suite.rb")
    raise summary unless summary.include?("1 example, 0 failures") && !summary.include?("adds")
    raise unless invoke("test","--format","documentation","suite.rb").include?("adds")
    File.write("suite.rb",File.read("suite.rb").sub("equal 3","equal 4"))
    row = JSON.parse(invoke("--format=json","test","suite.rb",ok:false))
    raise row.inspect unless row["status"]==1 && row["stdout"].include?("math adds")
    failed=invoke("test","suite.rb",ok:false)
    raise failed unless failed.include?("math adds (FAILED)") && failed.include?("suite.rb:")
  end
end

Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    CLIOutputChecks.navigation
    CLIOutputChecks.discovery
    CLIOutputChecks.feedback
  end
end
puts "CLI formats, discovery, diagnostics and program output passed."
