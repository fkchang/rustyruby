# frozen_string_literal: true

require "open3"
require "tmpdir"
require_relative "../lib/rustyruby/agent_context"

module AgentContextChecks
  module_function

  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__), "context"].freeze
  CONTEXT = RustyRuby::AgentContext

  def verify_selectors
    requests = {
      "Raise the weekly overtime threshold." => [],
      "Allow non-ASCII characters in names." => [],
      "Count distinct values." => %w[Array#include?],
      "Use the highest grade per student." => %w[Hash#[]],
      "Change string slicing and ignore case." => %w[String#downcase String#[]],
      "Hash#fetch with a missing key" => %w[Hash#fetch],
      "Use Array#last, Array#last and String#tr for each unique value" => %w[Array#last String#tr],
      "Only the first item." => %w[Array#first]
    }
    requests.each do |text, ids|
      raise text unless CONTEXT.select(text) == ids
    end
  end

  def verify_prompt(file)
    first = run("--focus","inner",file, request:"Count distinct values.")
    second = run(file, request:"Ignore case.")
    raise first unless first == run("--focus","inner",file, request:"Count distinct values.")
    raise second unless [first,second].all? { |s| s.start_with?(CONTEXT::PREFIX) }
    raise first unless first.include?("inner app.rb:1") && first.include?("outer app.rb:2") && !first.include?("unused")
    raise first unless first.include?("Array#include?") && !first.include?("String#downcase")
    raise second unless second.include?("String#downcase") && second.include?("unused app.rb:3")
    run(file, request:" ", success:false)
    run("--focus","missing",file,request:"anything",success:false)
    run("--unknown",file,request:"anything",success:false)
  end

  def run(*args, request:, success: true)
    out, err, status = Open3.capture3(*CLI, *args, stdin_data: request)
    raise [args,out,err].inspect unless status.success? == success
    raise out unless success || out.empty?
    out
  end

  def verify
    verify_selectors
    Dir.mktmpdir do |dir|
      file = File.join(dir,"app.rb")
      File.write(file, "def inner(x) = x + 1\ndef outer(x) = inner(x)\ndef unused(x) = x\nputs outer(5)\n")
      verify_prompt(file)
    end
    puts "Stable instructions, catalog selection, focus, determinism and invalid requests passed."
  end
end

AgentContextChecks.verify
