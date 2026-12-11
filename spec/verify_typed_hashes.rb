require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

cli = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  def add_win(scores)
    scores[:wins] += 1
  end
  def label(text)
    puts text
    text
  end
  class Vault
    attr_reader :scores
    def initialize(scores)
      @scores = scores
    end
    def win
      @scores[:wins] += 1
    end
  end
  names = Hash.of(Symbol, String).new
  puts names.empty?
  names[:alice] = "Alice"
  puts names.fetch(:alice)
  flags = Hash.of(String, Boolean).new
  flags["active"] = true
  puts flags.fetch("active")
  decimals = Hash.of(Integer, Float).new
  decimals[1] = 1.25
  puts decimals.fetch(1)
  stats = Hash.of(String, Hash.of(Symbol, Integer)).new
  inner = {wins: 3, losses: 1}
  stats[label("alice")] = inner
  stats["bob"] = {}
  stats.fetch("bob")[:wins] = 5
  stats.fetch("bob")[:losses] = 2
  stats.fetch("alice")[:wins] += stats.fetch("bob").fetch(:losses)
  puts inner.fetch(:wins)
  row = stats.fetch("alice")
  add_win(row)
  puts stats.fetch("alice").fetch(:wins)
  vault = Vault.new(row)
  vault.win
  puts inner.fetch(:wins)
  alias_stats = stats
  alias_stats["carol"] = {wins: 8, losses: 0}
  stats.keys.each { |key| puts key }
  stats.each { |name, scores| scores[:wins] += 1 }
  puts inner.fetch(:wins)
  # Rebinding one name must not redirect the other aliases.
  inner = {wins: 99, losses: 0}
  puts inner.fetch(:wins)
  puts stats.fetch("alice").fetch(:wins)
  deep = {world: {users: {alice: 42}}}
  deep.fetch(:world).fetch(:users)[:alice] = 43
  puts deep.fetch(:world).fetch(:users).fetch(:alice)
  puts stats["missing"].nil?
  from_values = stats.values.fetch(0)
  from_values[:wins] += 1
  puts stats.fetch("alice").fetch(:wins)
  # Checked optional access preserves the same nested hash identity.
  maybe_row = stats["alice"]
  unless maybe_row.nil?
    maybe_row[:wins] += 1
  end
  puts stats.fetch("alice").fetch(:wins)
  changing = {a: 1, b: 2}
  changing.each do |key, value|
    changing[:b] = 9
    puts value
  end
  changing[:c] = 3
  puts changing.fetch(:c)
  # Preserve group_by while changing the shared hash runtime.
  groups = [1, 2, 3, 4].group_by { |n| n % 2 }
  groups.fetch(0).each { |n| puts n }
SOURCE
Dir.mktmpdir("rustyruby-typed-hashes-") do |directory|
  native_path = File.join(directory, "native.rb")
  ruby_path = File.join(directory, "ruby.rb")
  File.write(native_path, source)
  ruby_source = source.dup
  ["Hash.of(Symbol, String)", "Hash.of(String, Boolean)", "Hash.of(Integer, Float)", "Hash.of(String, Hash.of(Symbol, Integer))"].each do |type|
    ruby_source = ruby_source.gsub("#{type}.new", "{}")
  end
  File.write(ruby_path, ruby_source)
  expected, ruby_err, ruby_status = Open3.capture3(RbConfig.ruby, ruby_path)
  out, err, status = Open3.capture3(*cli, "run", native_path)
  raise "hash parity failed:\n#{out}\n#{err}\nexpected:\n#{expected}" unless status.success? && ruby_status.success? && out == expected && err == ruby_err
  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  [
    ['Hash.of(Float, String).new', "hash key type"],
    ['Hash.of(Symbol).new', "Hash.of(KeyType, ValueType)"],
    ['Hash.of(Symbol, Array).new', "constant Array"],
    ['Hash.of(Symbol, Integer).new(0)', "takes no default"],
    ['h = Hash.of(Symbol, Integer).new; h[:x] = "wrong"', "for hash value, received"],
    ['h = {a: {x: 1}, b: {x: "wrong"}}', "for hash value, received"],
    ['h = {a: {x: 1}}; h[:a][:x] = 2', "Use fetch"]
  ].each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted invalid hash: #{input}"
    rescue RustyRuby::Unsupported => error
      raise "wrong diagnostic: #{error.message}" unless error.message.include?(message)
    end
  end
end
puts "Typed/nested hashes: CRuby parity for order, nested mutation, aliases, helpers, fields, rebinding, and group_by; invalid types rejected."

if (engine = ENV["RUSTYRUBY_EVCXR"])
  input = <<~'SOURCE'
    names = Hash.of(Symbol, String).new
    names[:alice] = "Alice"
    names
    stats = Hash.of(String, Hash.of(Symbol, Integer)).new
    stats["alice"] = {}
    stats.fetch("alice")[:wins] = 3
    row = stats.fetch("alice")
    row[:wins] += 1
    stats
    stats.fetch("alice")[:wins] += 1
    stats
    stats["bad"] = {wins: "wrong"}
    stats
    stats.fetch("alice")[:losses] = 2
    stats
    names = {}
    names
    \quit
  SOURCE
  expected = <<~'OUTPUT'
    => {}
    => "Alice"
    => {:alice => "Alice"}
    => {}
    => {}
    => 3
    => {:wins => 3}
    => 4
    => {"alice" => {:wins => 4}}
    => 5
    => {"alice" => {:wins => 5}}
    => {"alice" => {:wins => 5}}
    => 2
    => {"alice" => {:wins => 5, :losses => 2}}
    => {}
    => {}
  OUTPUT
  out, err, status = Open3.capture3(*cli, "repl", "--evcxr", engine, stdin_data: input)
  raise "live hashes failed:\n#{out}\n#{err}" unless status.success? && out == expected && err.include?("for hash value, received") && !err.match?(/Native evaluation failed|Runtime error:/)
  out, err, status = Open3.capture3(*cli, "repl", "--evcxr", engine, stdin_data: <<~'SOURCE')
    h = {a: 1}
    alias_h = h
    h.each { |key, value| alias_h[:b] = 2 }
    _
    \quit
  SOURCE
  raise "adding a key during iteration did not reset safely: #{out}\n#{err}" unless status.success? && err.include?("cannot add a new key during hash iteration") && err.include?("Session reset") && out.end_with?("=> nil\n")
  puts "Live REPL: typed empty hashes persist, nested hashes share mutations, and type rejection preserves state."
end
