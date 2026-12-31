# frozen_string_literal: true

require "open3"
require "tmpdir"
require "timeout"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/check"

module CheckChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)].freeze
  module_function

  def verify_diagnostics
    File.write("bad.rb", "def broken(\n")
    error = JSON.parse(cli("check", "--json", "bad.rb", success: false))
    raise error.inspect unless error["entries"].first.dig("diagnostic", "kind") == "syntax"
    File.write("bad.rb", "def typed(n) = n + 1\nputs typed(2)\nputs typed(false)\n")
    failure = JSON.parse(cli("check", "--json", "bad.rb", success: false))
    raise failure.inspect unless failure["entries"].first.dig("diagnostic", "kind") == "type_mismatch"
    cli("check", "--watcher", "app.rb", success: false)
    cli("check", "--json", "missing.rb", success: false)
    cli("check", success: false)
  end

  def write_test
    Dir.mkdir("test")
    File.write("bridge.rb", "require_relative 'lib'\n")
    File.write("test/a_test.rb", <<~APP)
      require "minitest/autorun"
      require_relative "../bridge"
      class Numbers < Minitest::Test
        def test_answer
          assert_equal 5, answer(4)
        end
      end
    APP
  end

  def write_spec
    File.write("test/b_spec.rb", <<~APP)
      require "minitest/spec"
      describe "unrelated" do
        it "fails when executed" do
          _(3).must_equal 4
        end
      end
    APP
  end

  def verify_selection(all)
    cli("check", "--test", "test")
    list = ->(*args) { cli("test", "--list", *args, "test").lines.map(&:chomp) }
    raise "transitive" unless list.call("--affected", "lib.rb") == all.take(1)
    raise "union" unless list.call("--affected", "bridge.rb", "--affected", all.last) == all
    raise "unknown fallback" unless list.call("--affected", "app.rb") == all
    raise "deleted fallback" unless list.call("--affected", "gone.rb") == all
    cli("test", "--list", "--name", "test_answer", "test", success: false)
    cli("test", "--affected", "lib.rb", "test")
    cli("test", "test", success: false)
  end

  def cli(*args, success: true, env: {})
    out, err, status = Open3.capture3(env, *CLI, *args)
    raise [args, out, err].inspect unless status.success? == success
    out
  end

  def verify_program
    File.write("app.rb", <<~'APP')
      require_relative "lib"
      File.write("executed", "bad")
      puts answer(4)
    APP
    File.write("lib.rb", "def answer(n) = n + 1\n")
    result = JSON.parse(cli("check", "--json", "app.rb", env: {"PATH" => "", "RUSTUP_TOOLCHAIN" => "missing"}))
    raise result.inspect unless result["ok"] && result["stage"] == "ruby"
    raise "executed program" if File.exist?("executed")
    File.write("lib.rb", "def answer(n)\n  n.unknown_method\nend\n")
    result = JSON.parse(cli("check", "--json", "app.rb", success: false))
    issue = result["entries"].first["diagnostic"]
    raise result.inspect unless issue["path"] == File.expand_path("lib.rb") && issue["line"] == 2 && issue["kind"] == "unsupported"
    File.write("lib.rb", "def answer(n) = n + 1\n")
    verify_diagnostics
  end

  def verify_watcher
    Open3.popen3(*CLI, "check", "--watch", "--json", "app.rb") do |_, out, _, waiter|
      begin
        read = -> { JSON.parse(Timeout.timeout(8) { out.readline }) }
        raise "initial" unless read.call["ok"]
        File.write("lib.rb", "def answer(n) = n.missing\n")
        raise "missed change" if read.call["ok"]
        File.delete("lib.rb")
        raise "missed deletion" if read.call["ok"]
        File.write("lib.rb", "def answer(n) = n + 1\n")
        raise "missed recovery" unless read.call["ok"]
      ensure
        Process.kill("INT", waiter.pid) if waiter.alive?
        Process.kill("KILL", waiter.pid) unless waiter.join(3)
      end
    end
  end

  def verify_tests
    write_test
    write_spec
    check = RustyRuby::Check.new("test", tests: true)
    all = %w[test/a_test.rb test/b_spec.rb]
    raise "initial suite" unless check.poll[:checked] == all && check.ok? && check.poll.nil?
    File.write("lib.rb", "def answer(n) = n.foo\n")
    result = check.poll
    raise result.inspect unless !result[:ok] && result[:checked] == all.take(1)
    File.write("lib.rb", "def answer(n) = n + 1\n")
    raise "recheck" unless check.poll[:ok] && check.poll.nil?
    verify_selection(all)
    verify_removals(check, all)
  end

  def verify_removals(check, all)
    File.delete(all.last)
    raise "removed test retained" unless check.poll[:entries].size == 1
    File.delete(all.first)
    raise "empty directory" if check.poll[:ok] || check.poll
    cli("check", "--test", "--json", "test", success: false)
  end

  def verify
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        verify_program
        verify_watcher
        verify_tests
      end
    end
    puts "Ruby checks, watch recovery and affected native tests passed."
  end
end

CheckChecks.verify
