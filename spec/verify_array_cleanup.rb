require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

Dir.mktmpdir("array-cleanup-") do |dir|
  path = File.join(dir, "main.rb")
  File.write(path, <<~'APP')
    def report(value)
      puts value
      value
    end
    crew = [{profile: {name: " Rusty "}}, {other: {name: "Tess"}}, {profile: {name: " Linus "}}]
    names = crew.filter_map { |member| member.dig(:profile, :name)&.strip }
    puts names.uniq.sort.join(", ")
    p ["0", "?", "21"].filter_map { |text| Integer(text, 10, exception: false) }.sum
    p [1, 2, 3, 4].filter_map(&:even?)
    p [1, 2, 3, 4].filter_map { |n| n * 2 if n.even? }
    p [nil, 2, 0].filter_map { |n| n * 2 unless n.nil? }
    p [0, 1, 2].filter_map { |v| report(v) unless v.zero? }
    p [1, 2, 3].filter_map { |v| v.even? if v.positive? }
    p [0, 1].filter_map { |v| report(v) }
    p [1, 2].filter_map { |v| puts v }
    p [nil, nil].compact
    p [0, nil, 1].compact.sum
    p ["", nil, "vault"].compact
    p [false, true].compact
    flags = {on: true, off: false}
    p [:on, :off, :missing].filter_map { |key| flags[key] }
    values = [false, nil, flags[:on], flags[:missing]]
    other = values
    p values.compact
    p values[1].nil?
    p values.first&.to_s
    p values.last.nil?
    p values.find { |v| v.nil? }.nil?
    p values
    p values.filter_map { |value| value }
    p values.compact!
    p other
    p other.compact!
    other << nil
    other << false
    other.compact!
    p values
    plain = [1, 2]
    p plain.compact!
    none = [nil, nil]
    p none.compact!
    p none
  APP
  reference, errors, status = Open3.capture3(RbConfig.ruby, path)
  raise errors unless status.success?
  actual, errors, status = Open3.capture3(RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__), "run", path)
  raise "native output #{actual.inspect} vs #{reference.inspect}\n#{errors}" unless status.success? && actual == reference

  compiler = RustyRuby::ReplCompiler.new(File.join(dir, "session.rb"))
  compiler.commit(compiler.prepare("values = [1, nil, 2]"))
  {"values.compact" => :int, "values.filter_map { |v| v }" => :int,
   "[0, 1].filter_map(&:even?)" => :bool}.each do |source, element|
    cell = compiler.prepare(source)
    raise "wrong type for #{source}" unless cell.local_types[cell.result_name] == [:shared, [:vec, element]]
  end
  {"values.compact(1)" => "takes no arguments", 'values << "x"' => "array element",
   'bad = [nil, 1, "x"]' => "array element", "values.filter_map { |v| v; v }" => "one expression"}.each do |source, message|
    begin
      compiler.prepare(source)
      raise "accepted #{source}"
    rescue RustyRuby::Unsupported => error
      raise unless error.message.include?(message)
    end
  end
end

puts "Array cleanup matched CRuby, including false, alias mutation, evaluation order and REPL types."
