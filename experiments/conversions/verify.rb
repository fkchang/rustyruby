require "fileutils"
require "open3"
require "tmpdir"
require "rbconfig"

module ConversionChecks
  ROOT = File.expand_path("../..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/ruby2rust")]
  SUM = File.join(ROOT, "experiments/conversions/sum.rb")
  INDEX = File.join(ROOT, "experiments/conversions/each_with_index.rb")
  REPORT = File.join(ROOT, "experiments/conversions/totals.rb")

  def self.capture(*cmd, input: "", env: {})
    out, err, status = Open3.capture3(env, *cmd, stdin_data: input)
    [out, err, status.exitstatus]
  end

  def self.verify
    Dir.mktmpdir do |dir|
      binary = File.join(dir, "totals")
      plugins = ["--plugin", SUM, "--plugin", INDEX]
      _, err, status = capture(*CLI, "build", "--release", *plugins, REPORT, "--out", binary)
      abort err unless status == 0
      ["", "Skip,0\n", "Zoe,95\nAda,80\nbad row\n"].each do |input|
        ruby = capture(RbConfig.ruby, REPORT, input: input)
        native = capture(binary, input: input)
        abort "totals mismatch: #{native.inspect} vs #{ruby.inspect}" unless native == ruby && ruby.last == 0
      end
      _, err, status = capture(binary, input: "A,9223372036854775807\nB,80\n")
      abort "missing checked overflow: #{err}" unless status != 0 && err.include?("integer outside i64 range")
      [ [SUM, "each_with_index"], [INDEX, "sum"] ].each do |enabled, missing|
        line = File.readlines(REPORT).index { |s| s.include?(missing) } + 1
        _, err, status = capture(*CLI, "emit", "--plugin", enabled, REPORT)
        abort "disabled plugin: #{err}" unless status != 0 && err.include?("#{REPORT}:#{line}:") && err.include?(missing)
      end
      line = File.readlines(REPORT).index { |s| s.include?("scores.sum") } + 1
      out, err, status = capture(*CLI, "explain", *plugins, "#{REPORT}:#{line}")
      abort "lost plugin source mapping: #{out}#{err}" unless status == 0 && out.include?("checked_add")
      source = File.join(dir, "negative.rb")
      File.write(source, "puts [-8, 2, 0].sum\n")
      out, err, status = capture(*CLI, "run", "--plugin", "sum", source, env: {"RUBYLIB" => File.dirname(SUM)})
      abort "load path conversion: #{out}#{err}" unless [out, err, status] == ["-6\n", "", 0]
      # Mirror an installed, inactive gem so lookup also covers namespaced features.
      gems = File.join(dir, "gems")
      gem_lib = File.join(gems, "gems", "score_ext-1.0", "lib", "score_ext")
      specs = File.join(gems, "specifications")
      FileUtils.mkdir_p([gem_lib, specs])
      FileUtils.cp(SUM, File.join(gem_lib, "sum.rb"))
      File.write(File.join(specs, "score_ext-1.0.gemspec"), <<~GEM)
        Gem::Specification.new do |s|
          s.name = "score_ext"
          s.version = "1.0"
          s.summary = "A fixture conversion"
          s.authors = ["ruby2rust"]
          s.files = ["lib/score_ext/sum.rb"]
        end
      GEM
      env = {"GEM_PATH" => ([gems] + Gem.path).join(File::PATH_SEPARATOR)}
      out, err, status = capture(*CLI, "run", "--plugin", "score_ext/sum", source, env: env)
      abort "installed gem conversion: #{out}#{err}" unless [out, err, status] == ["-6\n", "", 0]
      _, err, status = capture(*CLI, "emit", "--plugin", SUM, "--plugin", SUM, source)
      abort "duplicate plugin: #{err}" unless status != 0 && err.include?("duplicate conversion plugin")
      competing = File.join(dir, "competing_sum.rb")
      FileUtils.cp(SUM, competing)
      _, err, status = capture(*CLI, "emit", "--plugin", SUM, "--plugin", competing, source)
      abort "duplicate conversion: #{err}" unless status != 0 && err.include?("ambiguous")
      File.write(source, "[1].each_with_index { |item| puts item }\n")
      _, err, status = capture(*CLI, "emit", "--plugin", INDEX, source)
      abort "block arity: #{err}" unless status != 0 && err.include?("#{source}:1:") && err.include?("2")
      File.write(source, "puts [\"wrong\"].sum\n")
      _, err, status = capture(*CLI, "emit", "--plugin", SUM, source)
      abort "wrong receiver: #{err}" unless status != 0 && err.include?("#{source}:1:")
      File.write(source, "Invoice = Data.define(:sum)\nputs Invoice.new(7).sum\n")
      out, err, status = capture(*CLI, "run", "--plugin", SUM, source)
      abort "record reader: #{out}#{err}" unless [out, err, status] == ["7\n", "", 0]
    end
    puts "Opt-in conversions passed native totals, diagnostics, source mapping, and record reader checks."
  end
end

ConversionChecks.verify
