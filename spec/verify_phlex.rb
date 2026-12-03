require "open3"
require "tmpdir"

module PhlexChecks
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/ruby2rust")]

  def self.success(*command)
    out, err, status = Open3.capture3(*command)
    abort "#{command.join(' ')} failed: #{err}" unless status.success?
    out
  end

  def self.check_page(file, binary, inputs)
    success(*CLI, "build", "--release", file, "--out", binary)
    inputs.each do |args|
      expected = success(RbConfig.ruby, file, *args)
      actual, err, status = Open3.capture3(binary, *args)
      unless status.success? && err.empty? && actual.b == expected.b
        abort "#{file} #{args.inspect}: expected #{expected.inspect}, got #{[actual, err, status.exitstatus].inspect}"
      end
    end
  end

  def self.verify
    version = success(RbConfig.ruby, "-rphlex", "-e", 'print Gem.loaded_specs.fetch("phlex").version')
    Dir.mktmpdir do |dir|
      inputs = [[], [""], ["A & B < \"C\" > 'D'"], ["caf\u00e9"]]
      %w[tags score_card nested_cards].each do |name|
        file = File.join(ROOT, "examples/phlex", "#{name}.rb")
        check_page(file, File.join(dir, name), name == "nested_cards" ? inputs : [[]])
      end
      original = File.read(File.join(ROOT, "examples/phlex/nested_cards.rb"))
      variant = File.join(dir, "variant.rb")
      # A newly named helper yields twice and forwards each nested callback.
      # Text at the end of an element block prints only if no content was written.
      changed = original.gsub("score_card", "honor_roll")
        .sub("article(class: \"score-card\") { yield }", 'article(title: message) { yield; yield; "unused" }')
        .sub("h2 { title }", 'h2 { plain ""; title }')
      File.write(variant, changed)
      check_page(variant, File.join(dir, "variant"), inputs)
      typo = changed.sub("strong { plain message }", "strnog { plain message }")
      File.write(variant, typo)
      out, err, status = Open3.capture3(*CLI, "emit", variant)
      line = typo.lines.index { |l| l.include?("strnog") } + 1
      abort "unknown method missing its Ruby diagnostic" unless
        !status.success? && out.empty? && err.include?("#{variant}:#{line}:") && err.include?("strnog")
      explanation = success(*CLI, "explain", File.join(ROOT, "examples/phlex/score_card.rb:7"))
      abort "missing yield source mapping" unless explanation.include?("content(out)") && explanation.include?("yield")
    end
    puts "Phlex #{version}: tags, ScorePage, nested wrappers and renamed/repeated yield matched byte-for-byte."
  end
end

PhlexChecks.verify
