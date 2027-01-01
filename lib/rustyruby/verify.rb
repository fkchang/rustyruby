# frozen_string_literal: true

require "optparse"
require "tmpdir"

module RustyRuby
  class Verify
    def self.call(argv)
      new.run(argv)
    end

    def run(argv)
      parse(argv)
      @entry = argv.fetch(0)
      Dir.mktmpdir("rustyruby-verify-") do |dir|
        build(@output || File.join(dir, "program"))
      end
      Commands.tests([*@plugins, *@test_options, @tests]) if @tests
      puts "Native build passed#{@output ? " (#{@output})" : ""}."
    end

    private

    def parse(argv)
      @plugins = []
      @test_options = []
      parser = OptionParser.new do |opts|
        opts.require_exact = true
        opts.on("--repair") { @repair = true }
        opts.on("--release") { @release = true }
        opts.on("--out PATH") { |v| @output = v }
        opts.on("--tests PATH") { |v| @tests = v }
        opts.on("--cached") { @test_options << "--cached" }
        opts.on("--plugin PATH") { |v| @plugins.push("--plugin", v) }
      end
      parser.parse!(argv)
      validate(argv)
    end

    def validate(argv)
      raise ArgumentError, Commands::HELP.fetch("verify") unless argv.one? && !argv.first.start_with?("-")
      raise ArgumentError, "--cached requires --tests" if !@tests && @test_options.any?
      raise ArgumentError, "--repair cannot load custom plugins" if @repair && @plugins.any?
      raise ArgumentError, "missing tests: #{@tests}" if @tests && !File.exist?(@tests)
    end

    def build(output)
      args = [*@plugins, @entry, "--out", output]
      args << "--release" if @release
      Commands.build(args.dup, quiet: true)
    rescue Unsupported => error
      raise unless @repair && error.repair

      result = RepairLoop.new(@entry).run(apply: true)
      warn RepairLoop.format(result)
      raise ArgumentError, "verification stopped before native build" unless result[:ok]
      Commands.build(args, quiet: true)
    end
  end
end
