require "json"
require "open3"
require "tmpdir"

module MethodMapChecks
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb"), "map"].freeze

  WITH_BLOCK = <<~APP
    class Idle
      # @rbs (String) -> Integer
      def width(text) = text.length
    end
    def twice(n) = n * 2
    def apply(n)
      yield n
    end
    def outer(n)
      apply(n) { |x| twice(x) }
    end
    puts outer(5)
  APP

  WITH_RECEIVERS = <<~APP
    require_relative "lib/a"
    class B
      def length(n) = n * 2
    end
    def length(n) = n
    def score(n)
      a = A.new
      a.length(n) + a.length(n) + "abc".length
    end
    puts score(3)
    puts B.new.length(4)
    puts length(2)
  APP

  def self.verify_receivers(dir, entry)
    raw = run("--json", entry)
    raise "unstable output" unless raw == Dir.chdir(dir) { run("--json", "app.rb") }
    report = JSON.parse(raw)
    rows = report.fetch("methods").to_h { |row| [row.fetch("id"), row] }
    raise raw unless report["version"] == 1 && report["callees"] == %w[B#length length score]
    raise raw unless rows.keys == %w[A#length B#length length score unused]
    raise raw unless rows["A#length"] == {"id" => "A#length", "file" => "lib/a.rb", "line" => 2,
      "signatures" => ["(Integer) -> Integer"], "callers" => ["score"], "callees" => []}
    raise raw unless rows["score"]["callees"] == ["A#length"] && rows["B#length"]["callers"] == ["<entry>"]
    raise raw unless rows["unused"]["signatures"].empty? && rows["unused"]["callees"].empty?
    raise "text location missing" unless run(entry).include?("lib/a.rb:2")
    verify_focus(entry, rows)
  end

  def self.verify_unknown(entry)
    File.write(entry, "def known(n) = n\nputs missing(1)\n")
    reject("--json", entry)
    File.write(entry, "def known(n) = n\nputs send(:known, 1)\n")
    reject("--json", entry)
    reject("--json")
    reject("--bogus", entry)
  end

  def self.verify_samples
    search = run("--json", File.join(ROOT, "examples/programs/scores.rb"))
    raise search unless JSON.parse(search)["methods"].first["signatures"] == ["(Array<Integer>, Integer) -> Optional<Integer>"]
    sample = File.join(ROOT, "examples/chat_canvas/hosted/match.rb")
    rows = JSON.parse(run("--json", sample)).fetch("methods")
    raise rows.inspect unless rows.to_h { |r| [r["id"], r["callees"]] } ==
      {"cost" => ["word_cost"], "match_lines" => %w[cost topics], "topics" => [], "word_cost" => []}
    verify_neighborhood(sample)
  end

  def self.run(*args)
    out, err, status = Open3.capture3(*CLI, *args)
    raise err unless status.success? && err.empty?
    out
  end

  def self.reject(*args)
    out, err, status = Open3.capture3(*CLI, *args)
    raise "expected a diagnostic for #{args}" unless !status.success? && out.empty? && !err.empty?
  end

  def self.verify_focus(entry, rows)
    compact = run("--compact", entry)
    expected = rows.values.map { |r| "#{r['id']} #{r['file']}:#{r['line']}\n" }.join
    raise compact unless compact == expected
    raw = run("--compact", "--focus", "A#length", "--json", entry)
    raise raw unless raw.lines.one? && raw == run("--json", "--focus", "A#length", "--compact", entry)
    data = JSON.parse(raw)
    raise raw unless data["focus"] == "A#length" && data["compact"] && !data.key?("callees")
    raise raw unless data["methods"] == %w[A#length score].map { |id| rows[id].slice("id", "file", "line") }
    raise compact unless run("--focus", "length", "--compact", entry) == "length app.rb:5\n"
    raise compact unless run("--compact", "--focus", "unused", entry) == "unused lib/a.rb:4\n"
    reject("--focus", "B#missing", entry)
    reject("--focus", "score", "--focus", "length", entry)
    reject("--focus", "--compact", entry)
    reject("--focus", entry)
  end

  def self.verify_neighborhood(sample)
    data = JSON.parse(run("--json", "--focus", "cost", sample))
    raise data.inspect unless data["focus"] == "cost" && data["callees"] == ["match_lines"]
    rows = data["methods"].to_h { |r| [r["id"], r] }
    raise data.inspect unless rows.keys == %w[cost match_lines word_cost]
    raise data.inspect unless rows["match_lines"]["callees"] == ["cost"] && rows["word_cost"]["callers"] == ["cost"]
    raise data.inspect unless rows["cost"]["signatures"] == ["(String, String) -> Integer"]
    leaf = JSON.parse(run("--focus", "word_cost", "--json", sample))
    raise leaf.inspect unless leaf["callees"].empty? && leaf["methods"].map { |m| m["id"] } == %w[cost word_cost]
  end

  def self.verify_blocks(entry)
    File.write(entry, WITH_BLOCK)
    rows = JSON.parse(run("--json", entry)).fetch("methods").to_h { |r| [r["id"], r] }
    raise rows.inspect unless rows["outer"]["callees"] == %w[apply twice] && rows["apply"]["callees"].empty?
    raise rows.inspect unless rows["Idle#width"]["signatures"] == ["(String) -> Integer"]
  end

  def self.write_library(dir)
    Dir.mkdir(File.join(dir, "lib"))
    File.write(File.join(dir, "lib/a.rb"), <<~APP)
      class A
        def length(n) = n + 1
      end
      def unused(x) = missing(x)
    APP
  end

  def self.verify
    Dir.mktmpdir do |dir|
      entry = File.join(dir, "app.rb")
      write_library(dir)
      File.write(entry, WITH_RECEIVERS)
      verify_receivers(dir, entry)
      verify_blocks(entry)
      verify_unknown(entry)
    end
    verify_samples
    puts "Compact and focused method map passed for helpers, typed receivers, relative files and Red Leader."
  end
end

MethodMapChecks.verify
