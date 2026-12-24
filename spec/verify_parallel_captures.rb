require "open3"
require "rbconfig"
require "tmpdir"

module ParallelCaptureChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
  CASES = [
    ['prices = {1 => 10}', 'prices.fetch(n, 0)', 'a Hash', 'captured prices'],
    ['require "set"; keys = Set.new([1])', 'keys.include?(n)', 'a Set', 'captured keys'],
    ['rng = Random.new(42)', 'rng.rand(n)', 'a Random generator', 'captured rng'],
    ['xs = [1]; other = xs', 'other.length', 'an aliased Array', 'captured other'],
    ['cursor = [1, 2].each', 'cursor.next', 'an Enumerator', 'captured cursor'],
    ['Box = Data.define(:map); box = Box.new({1 => 2})', 'box.map.length', 'a Hash', 'captured box'],
    ['table = {1 => 2}', '[1].map { |i| table.fetch(i, n) }', 'a Hash', 'captured table'],
    ['total = 0', 'total += n', 'cannot assign', 'outer local total'],
    ['', '{n => 1}', 'a Hash', 'worker result']
  ].freeze

  ALLOWED = <<~'APP'
    require "parallel"
    Item = Data.define(:id)
    def price(id)
      rates = {1 => 10, 2 => 20}
      rates.fetch(id, 0)
    end
    factor = 2
    row = {1 => 0}
    items = [Item.new(2), Item.new(1)]
    results = Parallel.map(items, in_threads: 2) { |row| price(row.id) * factor }
    puts results
    puts row.length
  APP

  def self.reject(path, code, *messages)
    File.write(path, "require \"parallel\"\n#{code}\n")
    _, err, status = Open3.capture3(*CLI, "emit", path)
    expected = ["#{path}:", "Parallel.map", *messages]
    return if !status.success? && expected.all? { |message| err.include?(message) }

    raise "Expected #{expected.inspect} when emitting #{code}, got #{err}"
  end

  def self.invalid(path)
    CASES.each do |setup, body, type, role|
      reject(path, "#{setup}\np Parallel.map([1, 2], in_threads: 2) { |n| #{body} }", "#{path}:3:", type, role)
    end
    reject(path, 'p Parallel.map([{1 => 2}], in_threads: 2) { |h| h.length }', 'a Hash', 'input element')
    reject(path, "def apply = Parallel.map([1], in_threads: 2) { |n| yield n }\np apply { |i| i }", "yield")
    reject(path, <<~'APP', 'a mutable Scale instance', 'captured self')
      class Scale
        attr_accessor :factor
        def initialize(n) = @factor = n
        def apply = Parallel.map([1, 2], in_threads: 2) { |n| n * factor }
      end
      p Scale.new(3).apply
    APP
  end

  def self.valid(path)
    File.write(path, ALLOWED)
    expected, error, status = Open3.capture3(RbConfig.ruby, path)
    raise error unless status.success?
    out, err, status = Open3.capture3(*CLI, "run", path)
    raise "Safe captures: #{out.inspect} #{err}" unless status.success? && out == expected
  end
end

Dir.mktmpdir("parallel-captures") do |dir|
  path = File.join(dir, "main.rb")
  ParallelCaptureChecks.invalid(path)
  ParallelCaptureChecks.valid(path)
end
puts "Parallel capture diagnostics passed before rustc. Worker-local state and safe captures matched CRuby."
