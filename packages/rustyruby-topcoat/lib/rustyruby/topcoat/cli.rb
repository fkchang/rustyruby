require "optparse"
require "pathname"
require "fileutils"
require "rustyruby/toolchain"
require_relative "../topcoat"
require_relative "project"

module RustyRuby::Topcoat
  module CLI
    HELP = <<~TEXT
      Usage: rustyrb-topcoat new DIRECTORY [--example tasks|library|roster]
             rustyrb-topcoat run [FILE.rb] [--database ABSOLUTE_PATH]
             rustyrb-topcoat build [FILE.rb]
             rustyrb-topcoat test [FILE.rb]
             rustyrb-topcoat emit [FILE.rb]

      --database opens an existing shared resource database without migrations or seeds.
      The default file is app.rb. Set PORT and TOPCOAT_DB to override the server
      port and SQLite path. Build prints the executable path. Emit prints main.rs.
    TEXT

    def self.call(arguments)
      command = arguments.shift
      return puts HELP if [nil, "-h", "--help"].include?(command) || arguments == ["--help"]
      return scaffold(arguments) if command == "new"
      database = nil
      if command == "run"
        OptionParser.new do |options|
          options.on("--database PATH") do |path|
            raise ArgumentError, "specify --database only once" if database
            raise ArgumentError, "--database requires an absolute path" unless Pathname.new(path).absolute?
            raise ArgumentError, "missing resource database: #{path}" unless File.file?(path)
            database = path
          end
        end.parse!(arguments)
      end
      unless %w[run build test emit].include?(command) && arguments.size <= 1
        raise ArgumentError, HELP
      end
      project = Project.new(arguments.first || "app.rb", database: database)
      return print project.source if command == "emit"

      toolchain = RustyRuby::Toolchain.new
      raise ArgumentError, toolchain.problems.join("\n") unless toolchain.refresh
      version = toolchain.versions.fetch("rustc").split[1].split("-").first
      if Gem::Version.new(version) < Gem::Version.new("1.99")
        raise ArgumentError, "Topcoat requires Rust 1.99+ (found #{version}). Select a newer toolchain with RUSTUP_TOOLCHAIN."
      end
      project.execute(command, toolchain)
    end

    def self.scaffold(arguments)
      example = "tasks"
      OptionParser.new do |options|
        options.on("--example NAME", %w[tasks library roster]) { |name| example = name }
      end.parse!(arguments)
      raise ArgumentError, HELP unless arguments.size == 1
      destination = File.expand_path(arguments.first)
      stem = example == "tasks" ? "app" : example
      copies = {"#{stem}.rb" => "app.rb", "#{stem}_test.rs" => "app_test.rs"}
      helper = "#{stem}_computed.rs"
      copies[helper] = "app_computed.rs" if File.file?(File.join(ROOT, "examples", helper))
      copies["001_tasks.sql"] = "001_tasks.sql" if example == "tasks"
      Dir.mkdir(destination)
      copies.each do |from, to|
        FileUtils.cp(File.join(ROOT, "examples", from), File.join(destination, to))
      end
      FileUtils.cp(File.join(ROOT, "templates/demo.css"), File.join(destination, "style.css"))
      File.write(File.join(destination, ".gitignore"), ".rustyruby/\n!001_tasks.sql\n")
      puts "Created #{destination}. Run rustyrb-topcoat run from that directory."
    end
  end
end
