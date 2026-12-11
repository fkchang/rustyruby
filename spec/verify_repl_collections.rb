require "open3"
require "rbconfig"
require "tmpdir"

module ReplCollectionChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]

  def self.verify
    engine = ENV.fetch("RUSTYRUBY_EVCXR") { abort "Set RUSTYRUBY_EVCXR to evcxr 0.23.x." }
    input = <<~'RUBY'
      puts "ONCE"
      :reset
      :quit
      :rust
      :exit
      :a
      :"two words"
      puts :a
      :a.to_s
      "hello #{2 + 3}"
      _
      1 + 1
      _ * 3
      2 / 3
      -2 / 3
      2 / -3
      -2 / -3
      2.0 / 3
      puts _
      class Foo
        def bar
          puts "bar"
        end
      end
      f = Foo.new
      f.bar
      items = [1, 2]
      items << 3
      other = (items)
      other << 4
      items
      items[0]
      items[-1]
      items[99]
      items.map { |value| value * 2 }
      _ << 10
      items
      counts = {a: 1, b: 2}
      copy = counts
      copy[:a] += counts.fetch(:b)
      counts
      counts[:missing]
      counts.fetch(:missing, 7)
      copy[:c] = 4
      counts.keys
      counts.keys.each { |key| puts key }
      counts[:a] = "wrong"
      _
      items << "wrong"
      items
      fresh = Hash.new; fresh[:first] = "one"
      fresh[:second] = "two"
      fresh
      growing = {example: ""}; growing = {}
      growing[:a] = "one"
      growing
      empty = []
      _
      seeded = []; seeded << 9
      seeded
      defaults = Hash.new(0); defaults[:x] += 1
      defaults[:missing]
      alias_defaults = defaults
      alias_defaults[:y] += alias_defaults[:x]
      defaults
      items = []
      other
      counts = {}
      copy
      puts [1, 2]
      nil
      puts nil
      \reset
      _
      \quit
    RUBY
    expected = <<~'OUTPUT'
      ONCE
      => nil
      => :reset
      => :quit
      => :rust
      => :exit
      => :a
      => :two words
      a
      => nil
      => "a"
      => "hello 5"
      => "hello 5"
      => 2
      => 6
      => 0
      => -1
      => -1
      => 0
      => 0.6666666666666666
      0.6666666666666666
      => nil
      => :bar
      => #<Foo>
      bar
      => nil
      => [1, 2]
      => [1, 2, 3]
      => [1, 2, 3]
      => [1, 2, 3, 4]
      => [1, 2, 3, 4]
      => 1
      => 4
      => nil
      => [2, 4, 6, 8]
      => [2, 4, 6, 8, 10]
      => [1, 2, 3, 4]
      => {:a => 1, :b => 2}
      => {:a => 1, :b => 2}
      => 3
      => {:a => 3, :b => 2}
      => nil
      => 7
      => 4
      => [:a, :b, :c]
      a
      b
      c
      => [:a, :b, :c]
      => [:a, :b, :c]
      => [1, 2, 3, 4]
      => "one"
      => "two"
      => {:first => "one", :second => "two"}
      => {}
      => "one"
      => {:a => "one"}
      => {:a => "one"}
      => [9]
      => [9]
      => 1
      => 0
      => {:x => 1}
      => 1
      => {:x => 1, :y => 1}
      => []
      => [1, 2, 3, 4]
      => {}
      => {:a => 3, :b => 2, :c => 4}
      1
      2
      => nil
      => nil

      => nil
      Session reset; previous statements will not be replayed.
      => nil
    OUTPUT
    out, err, status = Open3.capture3(*CLI, "repl", "--evcxr", engine, stdin_data: input)
    raise "collection session failed:\n#{out}\n#{err}" unless status.success? && out.b == expected.b
    ["for hash value, received String", "for array element, received String", "create and populate it in one submission"].each do |message|
      raise "missing rejection #{message}: #{err}" unless err.include?(message)
    end
    raise "backend failure or replay: #{err}" if err.match?(/Native evaluation failed|Runtime error:/) || out.lines.count("ONCE\n") != 1
    puts "Live collections: arrays/hashes, direct aliases, mutation/rebinding, defaults, lookup, map/each, result display, _, nil/puts, and rejection recovery passed."
  end
end

ReplCollectionChecks.verify
