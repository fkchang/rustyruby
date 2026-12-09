require "digest"
require_relative "application"

module Ruby2Rust
  module DebugBuild
    def self.call(arguments)
      test = false
      output = nil
      parser = OptionParser.new do |options|
        options.on("--test") { test = true }
        options.on("--out DIRECTORY") do |value|
          raise ArgumentError, "--out specified more than once" if output
          output = value
        end
      end
      arguments.each do |argument|
        next unless argument.start_with?("--")
        raise OptionParser::InvalidOption, argument unless %w[--test --out].include?(argument.split("=", 2).first)
      end
      parser.parse!(arguments)
      raise ArgumentError, Commands::HELP.fetch("debug-build") unless arguments.one? && output && !output.empty?

      path = File.realpath(arguments.first)
      compiled = test ? Application.new(path, tests: true).compile : Commands.program(path)
      locations = compiled.locations || compiled.mapping.transform_values { |line| [path, line] }
      lines = compiled.source.lines
      # Enclosing-method origins also cover generated closing braces, not Ruby statements.
      locations = locations.reject { |generated, _| lines.fetch(generated - 1).strip == "}" }
      locations = locations.transform_values { |file, line| [File.realpath(file), line] }
      files = ([path] + locations.values.map(&:first)).uniq
      hashes = files.to_h { |file| [file, Digest::SHA256.file(file).hexdigest] }
      Commands.toolchain.ensure!
      directory = File.expand_path(output)
      FileUtils.mkdir_p(File.dirname(directory))
      Dir.mkdir(directory) # A debug build owns a new directory; never overwrite artifacts.
      directory = File.realpath(directory)
      binary = File.join(directory, "program")
      Commands.compile_native(compiled, path, binary, test: test, debug: true)
      source = File.join(directory, (compiled.dependencies || {}).empty? ? "program.rs" : "cargo-project/src/main.rs")
      hashes.each do |file, digest|
        raise ArgumentError, "source changed during debug build: #{file}; build again" unless Digest::SHA256.file(file).hexdigest == digest
      end
      Dir["#{binary}.dSYM/**/*"].select { |file| File.file?(file) }.each do |file|
        hashes[file] = Digest::SHA256.file(file).hexdigest
      end
      manifest = {
        version: 1, entry: path, test: test, executable: binary, generated_source: source,
        locations: locations, hashes: hashes.merge(source => Digest::SHA256.file(source).hexdigest,
                                                  binary => Digest::SHA256.file(binary).hexdigest)
      }
      File.write(File.join(directory, "source-map.json"), JSON.pretty_generate(manifest) + "\n")
      FileUtils.cp(File.join(__dir__, "debugger.py"), File.join(directory, "debugger.py"))
      File.write(File.join(directory, "debug.lldb"), <<~LLDB)
        command script import #{JSON.generate(File.join(directory, "debugger.py"))}
        rb-load #{JSON.generate(File.join(directory, "source-map.json"))}
      LLDB
      puts "Debug build: #{directory}\nLaunch: lldb -s #{JSON.generate(File.join(directory, 'debug.lldb'))}"
    end
  end
end
