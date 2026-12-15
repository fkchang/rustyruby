require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/preview_map"

module PreviewMapChecks
  ROOT = File.expand_path("..", __dir__)
  EXAMPLES = File.join(ROOT, "packages/rustyruby-learn/examples")
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb"), "emit"]

  def self.mapped(path, *args)
    output, error, status = Open3.capture3(*CLI, *args, "--line-map", path)
    raise error unless status.success?
    header, source = output.force_encoding("UTF-8").split("\n", 2)
    raise "missing preview header" unless header.start_with?("linemap\t")
    rows = {}
    header.delete_prefix("linemap\t").split(",").each do |run|
      ruby, first, last = run.split(":").map { |value| Integer(value) }
      (first..last).each do |line|
        raise "overlapping preview" if rows.key?(line)
        rows[line] = ruby
      end
    end
    [source, rows]
  end

  def self.verify
    path = File.join(EXAMPLES, "crew_directory.rb")
    compiled = RustyRuby::Commands.program(path)
    raw, rows = mapped(path)
    raise "changed original source or debugger mapping" unless raw == compiled.source && rows == compiled.mapping

    pretty, rows = mapped(path, "--pretty")
    raise "preview changed Rust" unless pretty == RustyRuby::Commands.formatted_rust(raw)
    lines = pretty.lines
    driver = lines.index { |line| line.include?("let mut v_driver") } + 1
    lookout = lines.index { |line| line.include?("let mut v_lookout") } + 1
    raise "driver and lookout ranges crossed" unless (driver...lookout).all? { |i| rows[i] == 3 } && rows[lookout] == 4
    raise "runtime helper mapped to draft" if rows.key?(1)
    raise "blank Ruby row mapped" if rows.value?(2)

    # Simulate an unavailable formatter and an unexpected formatter rewrite.
    map = RustyRuby::PreviewMap.new(compiled)
    raise "unformatted fallback changed mapping" unless map.render { |s| s } == map.render
    raise "broken anchors guessed locations" unless map.render { |_| "fn main() {}" } == map.render

    iteration, rows = mapped(File.join(EXAMPLES, "iteration.rb"), "--pretty")
    nested = rows.key(3)
    raise "lost split outer loop" unless nested && rows.key(2) < nested &&
      rows.any? { |line, ruby| ruby == 2 && line > nested } && iteration.include?("v_index")

    main, rows = mapped(File.join(ROOT, "experiments/debug_workflow/main.rb"), "--pretty")
    entry = main.lines.index { |line| line.include?("fn main()") } + 1
    raise "included helper linked to entry file" unless rows.keys.all? { |line| line > entry } &&
      rows.values.uniq == [3, 4, 5]

    Dir.mktmpdir("mapped-preview-") do |dir|
      file = File.join(dir, "duplicates.rb")
      File.write(file, "puts \"// rustyruby-source-0 café\".strip\n\nputs \"// rustyruby-source-0 café\".strip\n")
      text, rows = mapped(file, "--pretty")
      raise "marker collision or repeated statement" unless text.scan("rustyruby-source-0").size == 2 &&
        rows.values.uniq == [1, 3]
    end
    puts "Preview maps passed for formatted blocks, nested runs, repeated Ruby, Unicode and raw fallback."
  end
end

PreviewMapChecks.verify
