require "json"
require "fileutils"
require "open3"
require "optparse"
require "tmpdir"
require "rbconfig"

require_relative "cli_output"
require_relative "build_cache"
require_relative "program"
require_relative "conversions"
require_relative "test_reporter"
require_relative "setup"
require_relative "repl"

module RustyRuby
  # Load command-specific dependencies only when selected.
  autoload :AgentContext, File.expand_path("agent_context", __dir__)
  autoload :Catalog, File.expand_path("catalog", __dir__)
  autoload :Check, File.expand_path("check", __dir__)
  autoload :CompilerService, File.expand_path("compiler_service", __dir__)
  autoload :Effects, File.expand_path("effects", __dir__)
  autoload :MCPServer, File.expand_path("mcp_server", __dir__)
  autoload :MethodMap, File.expand_path("method_map", __dir__)
  autoload :RepairLoop, File.expand_path("repair_loop", __dir__)
  autoload :Verify, File.expand_path("verify", __dir__)
  autoload :SourceMap, File.expand_path("source_map", __dir__)
  autoload :Parity, File.expand_path("parity", __dir__)
  autoload :TestCache, File.expand_path("test_cache", __dir__)

  module Commands
    HELP = {
      "find" => "Usage: rustyrb find TERM [DIR] [--json] [--all]\nSearch built-in names and optionally local Ruby definitions. First 20 matches by default.",
      "show" => "Usage: rustyrb show ID [DIR] [--sig|--callers|--example|--body] [--json]\nTry: rustyrb show 'Array#first' --example or rustyrb show 'Shop#total' lib --callers. DIR selects local source.",
      "guide" => "Usage: rustyrb guide [TOPIC] [--json]\nOmit TOPIC for the index.",
      "new-ruby-feature" => "Usage: rustyrb new-ruby-feature NAME [--directory PATH] [--local]\nEdit binding.rb and example.rb. Run rustyrb feature check PATH, then rustyrb makepr PATH for a local preview.",
      "new-gpui-kit-component" => "Usage: rustyrb new-gpui-kit-component NAME [--kind KIND] [--directory PATH] [--local]\nEdit component.rs and test.rs. Run rustyrb component check PATH, then rustyrb makepr PATH for a local preview.",
      "makepr" => "Usage: rustyrb makepr [PATH] [--summary TEXT] [--publish]\nCheck the bundle and preview its files locally. --publish requires --summary and uses git and gh to open a draft PR against fkchang/rustyruby.",
      "skills" => "Usage: rustyrb skills [list | install [--to DIRECTORY]]\nList bundled skill paths or copy to .agents/skills. Existing edits are preserved.",
      "cache" => "Usage: rustyrb cache [info|prune|clean]",
      "g" => "Usage: rustyrb g gpui-kit-component NAME | ruby-feature NAME [--directory PATH] [--local]",
      "generate" => "Usage: rustyrb generate gpui-kit-component NAME | ruby-feature NAME [--directory PATH] [--local]",
      "component" => "Usage: rustyrb component check|demo PATH | export PATH --out DIRECTORY",
      "feature" => "Usage: rustyrb feature check PATH | export PATH --out DIRECTORY",
      "setup" => "Usage: rustyrb setup [--profile nobu|minimal | --with LIST] [--yes] [--no-repl] [--local] [--dry-run]\nChoose tools interactively, or select learn, ratcn, gpui, seaorm, topcoat, resources, ratatui or process-stream. --local uses gems in the current directory.",
      "doctor" => "Usage: rustyrb doctor\nDiagnose tools with temporary build/run checks; never install or reconfigure them.",
      "repl" => "Usage: rustyrb repl [--evcxr PATH] [--rust-backtrace]\nExperimental Ruby prompt over Evcxr 0.23: scalars, collections, and one-time classes. Commands: \\rust, \\reset, \\quit.",
      "verify" => "Usage: rustyrb verify [--repair] [--tests PATH [--cached]] [--release] [--out PATH] [--plugin PATH] ENTRY.rb\nBuild without running the application. --repair writes only on eligible Ruby rejections, without plugins. --tests runs native tests after the build.\nTry: rustyrb verify app.rb --tests test\nPreview fixes with rustyrb repair app.rb before authorizing writes. Review the diff even if native tests fail.",
      "parity" => "Usage: rustyrb parity [--seed N] [--cases N] [--generator integers|words] [--input FILE] [--oracle FILE] [--json] ENTRY.rb\nCompare trusted CRuby and native one-line-in, one-line-out programs. Shrink the first output mismatch when it reproduces alone.\nTry: rustyrb parity --seed 4512 --cases 512 filter.rb\nReplay: rustyrb parity --input rows.txt filter.rb (replaces generation).\n--oracle runs a separate Ruby reference. Each row needs one UTF-8 output line. Crashes are errors.",
      "repair" => "Usage: rustyrb repair [--apply] [--json] ENTRY.rb\nPreview up to eight compiler-suggested edits. --apply writes only after all Ruby checks pass.\nUse for unsupported size, ASCII case conversion or STDIN.each_line calls. Run your native tests afterward.",
      "mcp" => "Usage: rustyrb mcp [--allow-write] ENTRY.rb\nServe check, map, catalog, context and repair over MCP stdio. Writes require --allow-write and apply=true.",
      "serve" => "Usage: rustyrb serve ENTRY.rb\nLocal JSON lines on stdin and stdout. Operations: check, map, catalog, context, reset, shutdown.",
      "check" => "Usage: rustyrb check [--json] [--watch] [--test] [--plugin PATH_OR_FEATURE ...] ENTRY.rb\nCheck Ruby lowering without invoking Rust or running the program. --test also accepts a test directory.",
      "test" => "Usage: rustyrb test [--list] [--cached | --affected FILE ... | --max-allocs N] [--plugin PATH_OR_FEATURE ...] [--format documentation|native] [--name TEXT] [FILE_OR_DIRECTORY ...]\nDocumentation output is the default; both Minitest::Spec and Minitest::Test are supported.\n--affected follows Ruby source dependencies at file level. --list prints selected files. --cached reuses proven pure passes and --cached --list previews individual tests.\n--max-allocs limits each native test body. Use assert_allocations(N) { ... } to exclude setup.\nTry: rustyrb test --max-allocs 0 test/math_test.rb\nBudgets require standalone tests without Cargo dependencies. CLI limits cannot be combined with --list, --cached or --affected.",
      "debug-build" => "Usage: rustyrb debug-build [--test] FILE.rb --out NEW_DIRECTORY\nKeep the executable, generated Rust, source map, and LLDB commands.",
      "script" => "Usage: rustyrb FILE.rb [-- ARGS...]",
      "loco-controller" => "Usage: rustyrb loco-controller FILE.rb|APP_DIR\nPrint the posts controller for a SQLite Loco scaffold.",
      "run" => "Usage: rustyrb run [--plugin PATH_OR_FEATURE ...] FILE.rb [-- ARGS...]\nCompile and run a Ruby script; pass its arguments after --.",
      "build" => "Usage: rustyrb build [--plugin PATH_OR_FEATURE ...] [--release] [--force] FILE.rb [--out BINARY]\nWrite a native executable (default: ./<source-stem>); --force replaces an existing regular file.",
      "examples" => "Usage: rustyrb examples [--ui tui|desktop] [--workspace PATH] [--build-only] [--rebuild]\nBuild and open the native examples browser. --workspace selects the learner copy directory.\n--build-only prints artifact and workspace paths without opening a UI.",
      "university" => "Usage: rustyrb university [--ui tui|desktop] [--workspace PATH] [--build-only] [--rebuild]\nStart or resume RustyRuby University. Both interfaces share lesson copies and progress in the selected workspace.\nAlias: rustyrb tutorial.",
      "emit" => "Usage: rustyrb emit [--pretty] [--test] [--line-map] [--plugin PATH_OR_FEATURE ...] FILE.rb\nPrint generated Rust without running it. --pretty uses rustfmt when available. --line-map prefixes a tab-separated source map record.",
      "context" => "Usage: rustyrb context [--focus METHOD] ENTRY.rb\nRead a task from stdin and print a prompt with method locations and selected catalog notes.",
      "catalog" => "Usage: rustyrb catalog [--json] [Receiver[#method]]\nList the built-in completion subset. Try rustyrb catalog Array#include?",
      "map" => "Usage: rustyrb map [--source] [--json] [--effects] [--compact] [--focus METHOD] ENTRY_OR_DIR\nTry: rustyrb map --compact --focus cost app.rb\nFor ordinary Ruby: rustyrb map --source --focus 'Shop#total' lib\n--source reads files without running them. Links are tentative. Dynamic callers can be missing. Omit --effects in this mode.\n--effects adds inferred effects. --compact prints names and locations. --focus keeps one method and its direct neighbors.",
      "explain" => "Usage: rustyrb explain [--plugin PATH_OR_FEATURE ...] [ENTRY.rb] FILE.rb:LINE\nShow the Rust generated for a Ruby source line."
    }.freeze

    def self.call(arguments)
      command = arguments.shift
      command = "university" if command == "tutorial"
      if %w[-h --help].include?(arguments.first)
        help = HELP.fetch(command)
        puts CLIOutput.compact? ? CLIOutput.help(command, help) : help
        return
      end

      case command
      when "skills"
        require_relative "skills"
        Skills.call(arguments)
      when "cache" then BuildCache.call(arguments)
      when "g", "generate", "new-ruby-feature", "new-gpui-kit-component"
        require_relative "generators"
        arguments.unshift(command.delete_prefix("new-")) if command.start_with?("new-")
        Generators.call(arguments)
      when "makepr"
        require_relative "contribution_pr"
        ContributionPR.call(arguments)
      when "component", "feature"
        require_relative "generators"
        command == "component" ? Generators.component(arguments) : Generators.feature(arguments)
      when "repl"
        Repl.call(arguments)
      when "setup"
        require_relative "setup_menu"
        SetupMenu.new(Setup.new(toolchain)).run(arguments)
      when "doctor"
        raise ArgumentError, HELP.fetch(command) unless arguments.empty?
        exit 1 unless Setup.new(toolchain, output: $stdout).doctor
      when "loco-controller"
        raise ArgumentError, HELP.fetch(command) unless arguments.size == 1 && !arguments.first.start_with?("-")
        require_relative "loco"
        path = arguments.first
        print(File.directory?(path) ? Loco.project_controller(path) : Loco.controller(path))
      when "script" then script(arguments)
      when "verify" then Verify.call(arguments)
      when "parity" then Parity.call(arguments)
      when "repair"
        RepairLoop.call(arguments)
      when "mcp"
        MCPServer.call(arguments)
      when "serve"
        CompilerService.call(arguments)
      when "check"
        Check.call(arguments)
      when "test" then tests(arguments)
      when "debug-build"
        require_relative "debug_build"
        DebugBuild.call(arguments)
      when "run" then run(arguments)
      when "build" then build(arguments)
      when "examples", "university"
        require_relative "learning"
        Learning.call(arguments, university: command == "university")
      when "emit" then emit(arguments)
      when "context"
        AgentContext.call(arguments)
      when "find", "show", "guide"
        require_relative "discovery"
        Discovery.call(command, arguments)
      when "catalog"
        Catalog.call(arguments)
      when "map" then method_map(arguments)
      when "explain" then explain(arguments)
      end
    rescue RustyRuby::Unsupported, Toolchain::Error, OptionParser::ParseError, ArgumentError, LoadError, SystemCallError, JSON::ParserError => error
      abort "rustyrb: #{error.message}"
    end

    def self.emit(arguments)
      flags = []
      plugins = parse_plugins(arguments, emit_flags: flags)
      raise ArgumentError, HELP.fetch("emit") unless arguments.size == 1
      compiled = program(arguments.first, plugins: plugins, tests: flags.include?("--test"))
      pretty = flags.include?("--pretty")
      if flags.include?("--line-map")
        require_relative "preview_map"
        preview = PreviewMap.new(compiled)
        source, ranges = pretty ? preview.render { |code| formatted_rust(code) } : preview.render
        puts "linemap\t#{ranges}"
        print source
      else
        print(pretty ? formatted_rust(compiled.source) : compiled.source)
      end
    end

    def self.formatted_rust(source)
      formatted, _, status = Open3.capture3("rustfmt", "--edition", "2021", "--emit", "stdout",
        "--config", "max_width=80", stdin_data: source)
      formatted.force_encoding(Encoding::UTF_8)
      status.success? && formatted.valid_encoding? && !formatted.empty? ? formatted : source
    rescue SystemCallError
      source
    end

    def self.method_map(arguments)
      options = map_options(arguments)
      json = options.delete(:json)
      if CLIOutput.compact? && !json && !options[:compact]
        options[:compact] = true
        options[:directional] = true if options[:focus]
      end
      raise ArgumentError, HELP.fetch("map") unless arguments.one? && !arguments.first.start_with?("-")
      return SourceMap.call(arguments.first, json: json, **options) if options.delete(:source)
      map = MethodMap.new(arguments.first, **options)
      program(arguments.first, method_map: map, effects: options[:effects])
      return puts map.to_s unless json
      puts(options[:compact] ? JSON.generate(map.report) : JSON.pretty_generate(map.report))
    end

    def self.map_options(arguments)
      options = {}
      while arguments.first&.start_with?("-")
        case arguments.shift
        when "--json" then options[:json] = true
        when "--compact" then options[:compact] = true
        when "--source" then options[:source] = true
        when "--effects" then options[:effects] = Effects.new
        when "--focus"
          raise ArgumentError, HELP.fetch("map") if options[:focus] || arguments.empty? || arguments.first.start_with?("-")
          options[:focus] = arguments.shift
        else raise ArgumentError, HELP.fetch("map")
        end
      end
      options
    end

    def self.program(path, plugins: [], tests: false, method_map: nil, sources: nil, effects: nil, max_allocs: nil)
      raise ArgumentError, "source file does not exist: #{path}" unless File.file?(path)
      registry = RustyRuby::Conversions.new
      plugins.each { |spec| registry.load(spec) }
      if tests
        require_relative "application"
        return Application.new(path, tests: true, conversions: registry, max_allocs: max_allocs).compile(sources: sources, effects: effects)
      end
      RustyRuby::Program.new(path, conversions: registry).compile(method_map: method_map, sources: sources, effects: effects)
    end

    def self.toolchain
      @toolchain ||= Toolchain.new
    end

    def self.script(arguments)
      require "digest"
      source = arguments.shift
      arguments.shift if arguments.first == "--"
      target = File.expand_path(File.basename(source, ".rb"))
      cache = File.join(Dir.pwd, ".rustyruby")
      FileUtils.mkdir_p(cache)
      receipt = File.join(cache, Digest::SHA256.hexdigest(target))
      File.open(receipt, "a+") do |file|
        file.flock(File::LOCK_EX)
        file.rewind
        owned = File.file?(target) && file.read == [File.realpath(source), Digest::SHA256.file(target).hexdigest].join("\n")
        build([*(owned ? ["--force"] : []), source, "--out", target], quiet: true)
        file.rewind
        file.truncate(0)
        file.write([File.realpath(source), Digest::SHA256.file(target).hexdigest].join("\n"))
      end
      system([target, target], *arguments)
      propagate_status($?)
    end

    def self.test_files(arguments, allow_empty: false)
      files = (arguments.empty? ? ["test"] : arguments).flat_map do |path|
        File.directory?(path) ? Dir[File.join(path, "**", "{*_test,test_*,*_spec}.rb")].sort : [path]
      end.uniq
      raise ArgumentError, "no test or spec files found" if files.empty? && !allow_empty
      files
    end

    def self.test_options(arguments)
      options = {plugins: [], affected: [], format: CLIOutput.compact? ? "compact" : "documentation"}
      parser = OptionParser.new do |opts|
        opts.on("--plugin PATH_OR_FEATURE") { |v| options[:plugins] << v }
        opts.on("--format FORMAT", %w[native documentation]) { |v| options[:format] = v }
        opts.on("--max-allocs N", Integer) { |v| options[:max_allocs] = v }
        opts.on("--cached") { options[:cached] = true }
        opts.on("--list") { options[:list] = true }
        opts.on("--affected FILE") { |v| options[:affected] << v }
        opts.on("--name TEXT") { |v| options[:name] = v }
      end
      validate_test_flags(arguments)
      parser.parse!(arguments)
      options
    end

    def self.validate_test_flags(arguments)
      allowed = %w[--plugin --format --name --affected --list --cached --max-allocs]
      arguments.each do |argument|
        next unless argument.start_with?("--")
        raise OptionParser::InvalidOption, argument unless allowed.include?(argument.split("=", 2).first)
      end
    end

    def self.tests(arguments)
      options = test_options(arguments)
      if (limit = options[:max_allocs])
        raise ArgumentError, "expected nonnegative allocation limit" unless (0..2**64-1).cover?(limit)
        raise ArgumentError, "use --max-allocs on unfiltered test files" if options[:cached] || options[:list] || options[:affected].any?
      end
      run_tests(test_files(arguments), **options)
    end

    def self.run_tests(files, plugins:, format:, name: nil, cached: false, list: false, affected: [], max_allocs: nil)
      raise ArgumentError, "--list selects files and cannot filter individual tests by --name" if list && name
      if cached
        raise ArgumentError, "--cached supports --list and --plugin, not --affected, --name or native format" if !affected.empty? || name || format == "native"
        return TestCache.run(files, plugins, list, compact: format == "compact")
      end
      if list || !affected.empty?
        selected = Check.select_tests(files, affected, plugins)
        return puts selected.keys if list
        files = selected.keys
      end
      reporter = TestReporter.new(name: name, compact: format == "compact") if format != "native" || name
      execute_tests(files, plugins, selected, reporter, max_allocs)
    end

    def self.execute_tests(files, plugins, selected, reporter, max_allocs)
      failed = false
      files.each do |path|
        compiled = selected ? selected.fetch(path) : program(path, plugins: plugins, tests: true, max_allocs: max_allocs)
        Dir.mktmpdir("rustyruby-test-") do |directory|
          binary = File.join(directory, "tests")
          compile_native(compiled, path, binary, test: true)
          if reporter
            reporter.run(binary, compiled.tests)
          else
            failed = true unless run_test_binary(binary, compiled)
          end
        end
      end
      failed = !reporter.finish if reporter
      exit 1 if failed
    end

    def self.run_test_binary(binary, compiled)
      flags = metered?(compiled) ? %w[--test-threads=1 --nocapture] : []
      system([binary, binary], *flags)
    end

    def self.parse_plugins(arguments, emit_flags: nil)
      plugins = []
      parser = OptionParser.new do |options|
        if emit_flags
          options.on("--pretty") { emit_flags << "--pretty" }
          options.on("--test") { emit_flags << "--test" }
          options.on("--line-map") { emit_flags << "--line-map" }
        end
        options.on("--plugin PATH_OR_FEATURE") do |spec|
          raise OptionParser::MissingArgument, "--plugin" if spec.empty?
          plugins << spec
        end
      end
      # OptionParser accepts abbreviations; keep the public options exact.
      arguments.each do |argument|
        next unless argument.start_with?("--")
        name = argument.split("=", 2).first
        next if emit_flags && %w[--pretty --test --line-map].include?(name)
        raise OptionParser::InvalidOption, name unless name == "--plugin"
      end
      parser.parse!(arguments)
      plugins
    end

    def self.run(arguments)
      separator = arguments.index("--")
      inputs = separator ? arguments.take(separator) : arguments
      script_args = separator ? arguments.drop(separator + 1) : []
      plugins = parse_plugins(inputs)
      raise ArgumentError, HELP.fetch("run") unless inputs.size == 1 && !inputs.first.start_with?("-")

      path = inputs.first
      compiled = program(path, plugins: plugins)
      Dir.mktmpdir("rustyruby-") do |directory|
        binary = File.join(directory, "program")
        compile_native(compiled, path, binary)
        system([binary, binary], *script_args)
        propagate_status($?)
      end
    end

    def self.build(arguments, quiet: false)
      release = false
      force = false
      output = nil
      plugins = []
      parser = OptionParser.new do |options|
        options.on("--plugin PATH_OR_FEATURE") do |spec|
          raise OptionParser::MissingArgument, "--plugin" if spec.empty?
          plugins << spec
        end
        options.on("--release") { release = true }
        options.on("--force") { force = true }
        options.on("--out BINARY") do |value|
          raise OptionParser::InvalidOption, "--out specified more than once" if output
          raise OptionParser::MissingArgument, "--out" if value.empty?
          output = value
        end
      end
      arguments.each do |argument|
        next unless argument.start_with?("--")
        raise OptionParser::InvalidOption, argument unless %w[--plugin --out --release --force].include?(argument.split("=", 2).first)
      end
      parser.parse!(arguments)
      raise ArgumentError, HELP.fetch("build") unless arguments.size == 1

      path = arguments.first
      source = File.realpath(path)
      target = File.expand_path(output || File.basename(path, File.extname(path)), Dir.pwd)
      raise ArgumentError, "output would overwrite source file: #{target}" if target == source || (File.exist?(target) && File.identical?(target, source))
      verify_output(target, source, force)
      compiled = program(path, plugins: plugins)

      Dir.mktmpdir(".rustyruby-", File.dirname(target)) do |directory|
        binary = File.join(directory, "program")
        compile_native(compiled, path, binary, release: release)
        verify_output(target, source, force)
        if force
          File.rename(binary, target)
        else
          File.link(binary, target)
        end
      end
      puts target unless quiet
      target
    end

    def self.verify_output(target, source, force)
      raise ArgumentError, "output is a symlink: #{target}" if File.symlink?(target)
      raise ArgumentError, "output would overwrite source file: #{target}" if File.exist?(target) && File.identical?(target, source)
      if File.exist?(target)
        raise ArgumentError, "output is not a regular file: #{target}" unless File.file?(target)
        raise ArgumentError, "output already exists (use --force): #{target}" unless force
      end
    end

    def self.explain(arguments)
      plugins = parse_plugins(arguments)
      raise ArgumentError, HELP.fetch("explain") unless (1..2).cover?(arguments.size)
      match = /\A(.+):([1-9][0-9]*)\z/.match(arguments.last)
      raise ArgumentError, HELP.fetch("explain") unless match
      entry = arguments.size == 2 ? arguments.first : match[1]
      puts program(entry, plugins: plugins).explain(Integer(match[2]), file: arguments.size == 2 ? match[1] : nil)
    end

    def self.metered?(compiled)
      compiled.tests&.any? { |test| test[:metered] }
    end

    def self.meter_flags(compiled, binary)
      return [] unless metered?(compiled)
      raise ArgumentError, "allocation budgets require a standalone test without Cargo dependencies" unless compiled.dependencies.empty?
      library = File.join(File.dirname(binary), "librustyrb_allocations.rlib")
      path = File.join(__dir__, "allocations.rs")
      _, err, status = Open3.capture3(toolchain.environment, toolchain.rustc, "--edition=2021", "-O",
        "--crate-name", "rustyrb_allocations", "--crate-type", "rlib", path, "-o", library)
      raise ArgumentError, "allocation meter build failed: #{err}" unless status.success?
      ["--extern", "rustyrb_allocations=#{library}"]
    end

    def self.compile_native(compiled, path, binary, release: false, test: false, debug: false)
      toolchain.ensure!
      meter = test ? meter_flags(compiled, binary) : []
      return compile_with_cargo(compiled, path, binary, release: release, test: test, debug: debug) unless (compiled.dependencies || {}).empty?

      source = File.join(File.dirname(binary), "program.rs")
      File.write(source, compiled.source)
      flags = release ? ["-C", "opt-level=3"] : []
      flags += ["-C", "debuginfo=2"] if debug
      flags.push("--test", *meter) if test
      _stdout, stderr, status = Open3.capture3(toolchain.environment, toolchain.rustc, "--edition=2021", "--crate-name", "rustyruby_program",
                                               "--error-format=json", "-A", "unused_variables", *flags, source, "-o", binary)
      report_native_errors(stderr, compiled, path, source)
      propagate_status(status) unless status.success?
    end

    def self.report_native_errors(stderr, compiled, path, source)
      stderr.each_line do |line|
        begin
          diagnostic = JSON.parse(line)
          next unless diagnostic.is_a?(Hash)
          report_diagnostic(diagnostic, compiled, path, source)
        rescue JSON::ParserError
          warn line.chomp
        end
      end
    end

    def self.write_cargo_project(compiled, directory)
      source = File.join(directory, "src", "main.rs")
      FileUtils.mkdir_p(File.dirname(source))
      key = BuildCache.framework(compiled.dependencies) ? BuildCache::PROJECT_KEY : ""
      File.write(source, compiled.source + key)
      dependencies = compiled.dependencies.map do |name, version|
        requirement = if version.is_a?(Hash)
          fields = version.key?(:path) ? ["path = #{JSON.generate(version.fetch(:path))}"] :
            ["version = #{JSON.generate(version.fetch(:version))}"]
          fields << "package = #{JSON.generate(version.fetch(:package))}" if version.key?(:package)
          fields << "features = #{JSON.generate(version.fetch(:features))}" if version.key?(:features)
          fields << "default-features = #{version.fetch(:default_features)}" if version.key?(:default_features)
          "{ #{fields.join(', ')} }"
        else
          JSON.generate(version.to_s)
        end
        "#{JSON.generate(name.to_s)} = #{requirement}"
      end
      File.write(File.join(directory, "Cargo.toml"),
        (["[package]", 'name = "rustyruby_program"', 'version = "0.1.0"', 'edition = "2021"',
          "", "[dependencies]"] + dependencies).join("\n") + "\n")
      source
    end

    def self.compile_with_cargo(compiled, path, binary, release: false, test: false, debug: false)
      toolchain.ensure!
      directory = File.join(File.dirname(binary), "cargo-project")
      source = write_cargo_project(compiled, directory)
      target_dir = File.join(File.dirname(binary), "cargo-target")
      command = [toolchain.cargo, *(test ? ["test", "--no-run"] : ["build"]), "--manifest-path", File.join(directory, "Cargo.toml"),
                 "--message-format=json", *(release ? ["--release"] : [])]
      if compiled.package_root
        require "digest"
        # Independent entry points may import different sets of crates.
        graph = Digest::SHA256.hexdigest(JSON.generate(compiled.dependencies.sort))[0, 20]
        locks = File.join(compiled.package_root, "rustyruby-locks")
        FileUtils.mkdir_p(locks)
        lock = File.join(locks, "#{graph}.lock")
        local = File.join(directory, "Cargo.lock")
        if File.file?(lock)
          FileUtils.cp(lock, local)
          command << "--locked"
        end
      end
      environment = toolchain.environment.merge("CARGO_TARGET_DIR" => target_dir)
      if debug
        split = RbConfig::CONFIG.fetch("host_os").include?("darwin") ? "packed" : "off"
        environment.merge!("CARGO_PROFILE_DEV_DEBUG" => "2", "CARGO_PROFILE_TEST_DEBUG" => "2",
                           "CARGO_PROFILE_DEV_SPLIT_DEBUGINFO" => split, "CARGO_PROFILE_TEST_SPLIT_DEBUGINFO" => split)
      end
      warn "Building Rust dependencies and application with Cargo; the first build may take longer." if $stderr.tty? && !CLIOutput.compact?
      framework = BuildCache.framework(compiled.dependencies)
      BuildCache.with(framework, directory, environment) do |env|
        stdout, stderr, status = Open3.capture3(env, *command)
        record_cargo_lock(local, lock) if lock && status.success? && !command.include?("--locked")
        executable = cargo_executable(stdout, compiled, path, source, directory)
        warn stderr.rstrip unless stderr.empty? || status.success?
        propagate_status(status) unless status.success?
        raise ArgumentError, "Cargo did not produce a native executable" unless executable && File.file?(executable)
        FileUtils.cp(executable, binary, preserve: true)
        FileUtils.cp_r("#{executable}.dSYM", "#{binary}.dSYM") if debug && File.directory?("#{executable}.dSYM")
      end
    end

    def self.record_cargo_lock(local, lock)
      Dir.mktmpdir(".lock-", File.dirname(lock)) do |tmp|
        pending = File.join(tmp, "Cargo.lock")
        FileUtils.cp(local, pending)
        begin
          File.link(pending, lock)
        rescue Errno::EEXIST
          raise ArgumentError, "Cargo resolution changed during build; retry" unless FileUtils.compare_file(pending, lock)
        end
      end
    end

    def self.cargo_executable(stdout, compiled, path, source, directory)
      executable = nil
      stdout.each_line do |line|
        begin
          event = JSON.parse(line)
          case event["reason"]
          when "compiler-message"
            report_diagnostic(event.fetch("message"), compiled, path, source, base: directory)
          when "compiler-artifact"
            executable = event["executable"] if event.dig("target", "kind")&.include?("bin") && event["executable"]
          end
        rescue JSON::ParserError
          warn line.chomp
        end
      end
      executable
    end

    def self.report_diagnostic(diagnostic, compiled, path, source, base: nil)
      if diagnostic["level"] == "error"
        primary = diagnostic.fetch("spans", []).find do |span|
          span["is_primary"] && File.expand_path(span["file_name"], base || Dir.pwd) == source
        end
        if primary
          at = compiled.locations&.[](primary["line_start"])
          ruby_line = compiled.ruby_line_for(primary["line_start"])
          at ||= [path, ruby_line] if ruby_line
          warn "#{at.join(':')}: #{diagnostic['message']}" if at
          return CLIOutput.diagnostic_notes(diagnostic) if at && CLIOutput.compact?
        end
      end
      warn diagnostic["rendered"] || diagnostic["message"]
    end

    def self.propagate_status(status)
      exit(status.exitstatus || 128 + status.termsig) unless status.success?
    end
  end
end
