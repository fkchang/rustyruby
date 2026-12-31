# frozen_string_literal: true

require "json"
require "open3"
require "tmpdir"

module TestCacheChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)].freeze
  module_function

  CART = <<~APP
    require "minitest/autorun"
    require_relative "rules"
    describe "cart" do
      it("total") { assert_equal 8, price(2) }
      it("other") { _(stable(4)).must_equal 3 }
      it("reads") { assert_equal "ok", status }
      it("env") { assert_equal "yes", reports }
    end
  APP

  UNCERTAIN = <<~APP
    require "minitest/autorun"
    def stamp
      Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
    end
    def draw
      rng = Random.new(42)
      rng.rand(6)
    end
    describe "untracked" do
      it("clock") { assert stamp >= 0 }
      it("entropy") { assert draw >= 0 }
      it("visible") { puts "hello" }
      it("unsupported inference") { assert_equal 2, [1, 2].count }
    end
  APP

  def verify_initial
    rows = JSON.parse(cli("map", "--effects", "--json", "main.rb"))["methods"].to_h { |row| [row["id"],row["effects"]] }
    raise rows.inspect unless rows["price"] == [] && rows["status"] == ["filesystem"] &&
      rows["reports"] == ["environment"] && rows["noisy"] == ["output"]
    includes(run("--list"), "reads — run (filesystem)", "total — run (new or changed)")
    raise "preview wrote passes" unless Dir["rustyruby/**/*.json"].empty?
    includes(run, "4 examples, 0 failures")
    includes(run, "2 run, 2 reused")
  end

  def verify_changes
    File.write("state", "broken")
    includes(run(success: false), "reads (FAILED)", "2 run, 2 reused")
    File.write("state", "ok")
    File.write("leaf.rb", "def discount(n) = n + 3\n")
    includes(run("--list"), "total — run (new or changed)", "other — reuse")
    2.times { includes(run(success: false), "total (FAILED)", "3 run, 1 reused") }
    File.write("test.rb", File.read("test.rb").sub("8, price", "10, price"))
    includes(run, "3 run, 1 reused")
    File.write(Dir["rustyruby/**/*.json"].fetch(0), "{")
    raise "corrupt cache reused" if run.include?("reused")
    raise "default reused" if cli("test","test.rb").include?("reused")
    run("--affected","rules.rb", success: false)
    run("--name", "total", success: false)
  end

  def verify_class
    File.write("test.rb", <<~APP)
      require "minitest/autorun"
      require_relative "rules"
      class Cart < Minitest::Test
        def test_total
          assert_equal 10, price(2)
        end
      end
    APP
    includes(run, "1 example, 0 failures")
    includes(run, "0 run, 1 reused")
    File.write("leaf.rb", "def discount(n) = n.no_such_method\n")
    run(success: false)
  end

  def cli(*args, success: true)
    out, err, status = Open3.capture3({"XDG_CACHE_HOME" => Dir.pwd}, *CLI, *args)
    raise "#{args}: #{out}#{err}" unless status.success? == success
    out
  end

  def run(*args, success: true)
    cli("test", "--cached", *args, "test.rb", success: success)
  end

  def includes(text, *words)
    raise text unless words.all? { |word| text.include?(word) }
  end

  def fixtures
    File.write("state", "ok")
    File.write("leaf.rb", "def discount(n) = n + 2\n")
    File.write("rules.rb", <<~APP)
      require_relative "leaf"
      def price(n) = discount(n) * 2
      def stable(n) = n - 1
      def read_state = File.read("state")
      def status = read_state
      def reports = ENV.fetch("RR_MISSING_FIXTURE", "yes")
      def noisy = puts "hello"
    APP
    File.write("main.rb", "require_relative 'rules'\nputs price(2), stable(4), status, reports\n")
    File.write("test.rb", CART)
  end

  def verify_uncertain
    File.write("test.rb", UNCERTAIN)
    includes(run("--list"), "clock — run (process", "entropy — run (random", "visible — run (output)", "unsupported inference — run (unknown)")
    2.times { raise "uncertain result reused" if run.include?("reused") }
  end

  def verify
    fixtures
    verify_initial
    verify_changes
    verify_class
    verify_uncertain
    puts "Effect propagation, pure passes, file changes, transitive edits, failures and corrupt receipts passed."
  end
end

Dir.mktmpdir { |dir| Dir.chdir(dir) { TestCacheChecks.verify } }
