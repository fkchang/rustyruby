require "json"
require "open3"
require "tmpdir"

module MethodMapChecks
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb"), "map"].freeze

  def self.run(*args)
    out, err, status = Open3.capture3(*CLI, *args)
    raise err unless status.success? && err.empty?
    out
  end

  def self.reject(*args)
    out, err, status = Open3.capture3(*CLI, *args)
    raise "expected a diagnostic for #{args}" unless !status.success? && out.empty? && !err.empty?
  end

  def self.verify_blocks(entry)
    File.write(entry, <<~APP)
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
    rows = JSON.parse(run("--json", entry)).fetch("methods").to_h { |r| [r["id"], r] }
    raise rows.inspect unless rows["outer"]["callees"] == %w[apply twice] && rows["apply"]["callees"].empty?
    raise rows.inspect unless rows["Idle#width"]["signatures"] == ["(String) -> Integer"]
  end

  def self.verify
    Dir.mktmpdir do |dir|
      entry = File.join(dir, "app.rb")
      Dir.mkdir(File.join(dir, "lib"))
      File.write(File.join(dir, "lib/a.rb"), <<~APP)
        class A
          def length(n) = n + 1
        end
        def unused(x) = missing(x)
      APP
      File.write(entry, <<~APP)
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
      verify_blocks(entry)
      File.write(entry, "def known(n) = n\nputs missing(1)\n")
      reject("--json", entry)
      File.write(entry, "def known(n) = n\nputs send(:known, 1)\n")
      reject("--json", entry)
      reject("--json")
      reject("--bogus", entry)
    end
    search = run("--json", File.join(ROOT, "examples/programs/scores.rb"))
    raise search unless JSON.parse(search)["methods"].first["signatures"] == ["(Array<Integer>, Integer) -> Optional<Integer>"]
    sample = File.join(ROOT, "examples/chat_canvas/hosted/match.rb")
    rows = JSON.parse(run("--json", sample)).fetch("methods")
    raise rows.inspect unless rows.to_h { |r| [r["id"], r["callees"]] } ==
      {"cost" => ["word_cost"], "match_lines" => %w[cost topics], "topics" => [], "word_cost" => []}
    puts "Method map passed for helpers, typed receivers, relative files and Red Leader."
  end
end

MethodMapChecks.verify
