require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"

module StrsimStudyChecks
  ROOT = File.expand_path("../..", __dir__)
  EXAMPLE = File.join(ROOT, "experiments/strsim_spec")
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/ruby2rust")]

  def self.capture(*command, success: true)
    out, err, status = Open3.capture3([command.first, command.first], *command.drop(1))
    raise "unexpected exit #{status.exitstatus}: #{command.inspect}\n#{out}#{err}" unless status.success? == success
    out
  end

  def self.includes(output, text)
    raise "missing #{text.inspect}:\n#{output}" unless output.include?(text)
  end

  def self.verify
    ruby_spec = File.join(EXAMPLE, "ruby_spec.rb")
    rust_spec = File.join(EXAMPLE, "rust_spec.rb")
    binding = File.join(EXAMPLE, "binding.rb")
    includes(capture(RbConfig.ruby, ruby_spec), "8 runs, 9 assertions, 0 failures")
    ruby_output = capture(*CLI, "test", "--format", "documentation", ruby_spec)
    rust_output = capture(*CLI, "test", "--format", "documentation", "--plugin", binding, rust_spec)
    raise "documentation differs across implementations" unless ruby_output == rust_output
    includes(rust_output, "8 examples, 0 failures")

    Dir.mktmpdir("ruby2rust-strsim-") do |dir|
      words = [""] + (1..3).flat_map { |length| %w[a b é].repeated_permutation(length).map(&:join) }
      pairs = words.product(words)
      pairs += [["é", "e\u0301"], ["😀", ""], ["a😀b", "a😀c"], ["", "\u0301"]]
      driver = <<~RUBY
        ARGV.each do |pair|
          parts = pair.split("|", -1)
          puts distance(parts.fetch(0), parts.fetch(1))
        end
      RUBY
      %w[ruby rust].each do |implementation|
        source = File.join(dir, "#{implementation}.rb")
        File.write(source, "require_relative #{File.join(EXAMPLE, "#{implementation}_distance").inspect}\n" + driver)
        options = implementation == "rust" ? ["--plugin", binding] : []
        capture(*CLI, "build", *options, source, "--out", File.join(dir, implementation))
      end
      args = pairs.map { |left, right| "#{left}|#{right}" }
      rust = capture(File.join(dir, "rust"), *args)
      native_ruby = capture(File.join(dir, "ruby"), *args)
      # Rust strings are UTF-8; give CRuby the same input domain even under LC_ALL=C.
      cruby = capture(RbConfig.ruby, "-EUTF-8", File.join(dir, "ruby.rb"), *args)
      unless rust == native_ruby && native_ruby == cruby
        mismatch = rust.lines.zip(native_ruby.lines, cruby.lines).each_with_index.find { |values, _| values.uniq.length > 1 }
        values, index = mismatch
        raise "differential mismatch for #{pairs[index].inspect}: Rust/native Ruby/CRuby = #{values.inspect}"
      end
      raise "wrong number of differential results" unless rust.lines.length == pairs.length

      copy = File.join(dir, "mutated")
      FileUtils.cp_r(EXAMPLE, copy)
      port = File.join(copy, "ruby_distance.rb")
      File.write(port, File.read(port).sub("? 0 : 1", "? 0 : 2"))
      output = capture(*CLI, "test", "--format", "documentation", File.join(copy, "ruby_spec.rb"), success: false)
      includes(output, "(FAILED)")
      puts "Shared contract: eight upstream cases / nine assertions passed on Rust, CRuby, and compiled Ruby."
      puts "Differential check: #{pairs.length} pairs matched across all three; changed substitution cost was caught."
    end
  end
end

StrsimStudyChecks.verify
