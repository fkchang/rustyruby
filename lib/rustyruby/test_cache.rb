# frozen_string_literal: true

require "digest"
require "tempfile"
require_relative "effects"
require_relative "check"

module RustyRuby
  # Only positive results from an exact native test invocation are reusable.
  # Receipts contain hashes, never executables or serialized Ruby objects.
  class TestCache
    def self.run(files, plugins, list, compact: false)
      toolchain = Commands.toolchain
      raise ArgumentError, toolchain.problems.join(", ") unless toolchain.refresh
      sources = Dir[File.join(__dir__, "**/*.rb")].sort.map { |path| Digest::SHA256.file(path).hexdigest }
      scope = [RUBY_DESCRIPTION, Prism::VERSION, toolchain.rustc, toolchain.versions, sources,
               ENV.values_at("RUSTUP_TOOLCHAIN", "RUST_MIN_STACK", "RUST_TEST_THREADS")]
      reporter = TestReporter.new(compact: compact)
      files.each { |path| new(path, plugins, scope).run(reporter, list) }
      exit 1 unless list || reporter.finish
    end

    def initialize(path, plugins, scope)
      @path = path
      @effects = Effects.new
      source = CheckSources.new
      @compiled = Commands.program(path, plugins: plugins, tests: true, sources: source, effects: @effects)
      @enabled = plugins.empty? && !source.external && !Commands.metered?(@compiled) && @effects.simple?(@compiled)
      root = File.join(File.dirname(BuildCache.root), "test-passes-v1")
      @receipt = File.join(root, digest(File.realpath(path)) + ".json")
      @unit = digest([scope, @compiled.source])
      @keys = @enabled ? keys(scope) : {}
      @prior = read
      @hits = @keys.select { |name, key| @prior.fetch("passed", {})[name] == key }
    end

    def run(reporter, list)
      return show_plan if list
      if @unit == @prior["unit"] && @hits.size == @compiled.tests.size
        reporter.reuse(@hits.size)
        return
      end
      Dir.mktmpdir("rustyruby-test-") do |dir|
        binary = File.join(dir, "tests")
        Commands.compile_native(@compiled, @path, binary, test: true)
        pending = @compiled.tests.reject { |t| @hits.key?(t[:name]) }
        reporter.reuse(@hits.size)
        reporter.run(binary, pending) do |name|
          @hits[name] = @keys[name] if @keys.key?(name)
        end
        save if @enabled
      end
    end

    private

    def digest(value)
      Digest::SHA256.hexdigest(JSON.generate(value))
    end

    def keys(scope)
      tests = @compiled.tests
      functions = @effects.helpers
      definitions = @compiled.definitions
      bodies = functions.zip(definitions.last(functions.size)).to_h
      shared = digest([scope, definitions.drop(tests.size).take(definitions.size - tests.size - bodies.size)])
      keys = {}
      tests.each_with_index do |test, i|
        effects, calls = @effects.examples.fetch(i)
        next unless effects.empty? && calls.all? { |key| bodies.key?(key) }
        keys[test[:name]] = digest([shared, definitions.fetch(i), calls.map { |key| bodies.fetch(key) }])
      end
      keys
    end

    def show_plan
      @compiled.tests.each_with_index do |test, i|
        label = [*test[:groups].map { |g| g[:description] }, test[:description]].join(" ")
        effects = @effects.examples.fetch(i).first
        reason = @enabled ? "new or changed" : "unsupported context"
        reason = effects.join(", ") unless effects.empty?
        action = @hits.key?(test[:name]) ? "reuse" : "run (#{reason})"
        puts "#{test[:location].join(':')} #{label} — #{action}"
      end
    end

    def read
      return {} unless @enabled
      saved = JSON.parse(File.binread(@receipt))
      return {} unless saved.is_a?(Hash) && saved["passed"].is_a?(Hash)
      return {} unless digest([saved["unit"], saved["passed"]]) == saved["checksum"]
      saved
    rescue SystemCallError, JSON::ParserError
      {}
    end

    def save
      dir = File.dirname(@receipt)
      FileUtils.mkdir_p(dir, mode: 0700)
      Tempfile.create("passes", dir) do |file|
        file.write(JSON.generate(unit: @unit, passed: @hits, checksum: digest([@unit, @hits])))
        file.close
        File.rename(file.path, @receipt)
      end
    rescue SystemCallError => error
      warn "rustyrb: could not save test results: #{error.message}"
    end
  end
end
