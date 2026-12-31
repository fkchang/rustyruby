# frozen_string_literal: true

require_relative "../lib/rustyruby/catalog"
require_relative "../experiments/catalog_feedback/replay"

module CatalogChecks
  module_function
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)].freeze
  CATALOG = RustyRuby::Catalog

  INVALID = {
    'seen = []; seen.each { |x| puts x }' => "rustyrb catalog Array#each",
    'seen = []; puts seen.last' => "rustyrb catalog Array#last",
    'h = {}; puts h["x"]' => "rustyrb catalog Hash#[]",
    'items = []; puts items.include?(1); items << "x"' => "array element",
    'h = {}; p h["a"]; h[1] = 2' => "hash key",
    'puts "W".downcase(:ascii)' => 'text.tr("A-Z", "a-z")',
    'puts "-x"[1, 1]' => 'String#[]',
    'def part(word) = word[1, word.length - 1]; puts part("-word")' => 'delete_prefix("-")',
    'Row = Data.define(:name); row = Row.new("x"); a = [row, nil]; if a.empty? || a.last.name == row.name; puts 1; end' => "may be nil",
    'Row = Data.define(:name); a = [Row.new("x")]; puts a.last.name' => "may be nil"
  }.freeze

  def verify_lookup
    raw = run("catalog","--json")
    raise raw unless raw == run("catalog","--json") && JSON.parse(raw)["receivers"]["Array"].include?("include?")
    raise "missing limits" unless run("catalog", "String#downcase").include?("ASCII")
    raise "slicing advertised" if JSON.parse(run("catalog","--json","String#[]"))["supported"]
    run("catalog","Array#invented",success:false)
    run("catalog","--bogus",success:false)
  end


  ALIASES = <<~APP
    seen = []
    copy = seen
    puts copy.include?("abc")
    seen << "abc"
    puts copy.include?("abc")
    scores = {}
    puts scores.fetch("Ada", 5)
    rows = {}
    puts rows["Ada"] || 0
    if rows.length > 0
      rows["Ada"] = 4
    end
    puts rows.length
  APP

  def run(*args, success: true)
    out, err, status = Open3.capture3(*CLI, *args)
    raise "#{args}: #{out}#{err}" unless status.success? == success
    success ? out : err
  end

  def examples(path)
    CATALOG::DETAILS.each do |id, (_,_,source)|
      next unless source
      raise id unless CATALOG.lookup(id)[:supported]
      File.write(path, source)
      expected, err, status = Open3.capture3(RbConfig.ruby,path)
      raise "#{id}: #{err}" unless status.success? && expected == run("run",path)
    end
  end

  def diagnostics(path)
    INVALID.each do |source, hint|
      File.write(path, source)
      err = run("emit",path,success:false)
      raise "#{source}: expected #{hint}, got #{err}" unless err.include?(hint)
    end
  end

  def verify
    verify_lookup
    Dir.mktmpdir do |dir|
      file = File.join(dir,"sample.rb")
      examples(file)
      diagnostics(file)
      File.write(file, ALIASES)
      raise "read changed state" unless run("run",file) == "false\ntrue\n5\n0\n0\n"
    end
    failures = FailureReplay.run(CLI.last)
    raise failures.inspect unless failures.empty?
    puts "Catalog examples, negative cases, aliases and collection repair parity passed."
  end
end
CatalogChecks.verify
