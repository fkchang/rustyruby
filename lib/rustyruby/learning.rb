require "digest"
require "fileutils"
require "json"
require "open3"
require "optparse"
require "rbconfig"
require "tmpdir"

module RustyRuby
  module Learning
    module_function

    def call(arguments, university: false)
      ui = "tui"
      workspace = nil
      build_only = false
      rebuild = false
      parser = OptionParser.new do |options|
        options.banner = Commands::HELP.fetch(university ? "university" : "examples")
        options.on("--ui UI", %w[tui desktop]) { |value| ui = value }
        options.on("--workspace PATH") do |path|
          raise OptionParser::InvalidArgument, "--workspace requires a directory" if path.empty?
          workspace = File.expand_path(path)
        end
        options.on("--build-only") { build_only = true }
        options.on("--rebuild") { rebuild = true }
      end
      seen = {}
      arguments.each do |argument|
        next unless argument.start_with?("--")
        name = argument.split("=", 2).first
        raise OptionParser::InvalidOption, argument unless %w[--ui --workspace --build-only --rebuild].include?(name)
        raise OptionParser::InvalidOption, "#{name} specified more than once" if seen[name]
        seen[name] = true
      end
      parser.parse!(arguments)
      raise ArgumentError, parser.to_s unless arguments.empty?
      workspace ||= default_workspace

      package = package_root
      compiler = File.expand_path(ENV.fetch("R2R_LEARN_COMPILER", $PROGRAM_NAME))
      raise ArgumentError, "compiler launcher is missing or not executable: #{compiler}" unless File.file?(compiler) && File.executable?(compiler)
      check_tools(ui)
      core, destination = build_artifacts(package, ui, rebuild: rebuild)
      browser = File.join(destination, ui == "tui" ? "learn-tui" : "RustyRuby Examples.app/Contents/MacOS/LearnBrowser")
      if build_only
        puts "CORE=#{core}\nUI=#{browser}\nROOT=#{package}\nRUSTYRB=#{compiler}\nWORKSPACE=#{workspace}"
        puts "MODE=university" if university
        return
      end

      argv = if ui == "tui"
        [browser, core, package, compiler, workspace]
      else
        # Launch Services brings the bundle forward and passes this invocation its own workspace.
        bundle = File.join(destination, "RustyRuby Examples.app")
        keymap = ENV["RUSTYRB_LEARN_KEYMAP"] == "emacs" ? ["--env", "RUSTYRB_LEARN_KEYMAP=emacs"] : []
        ["/usr/bin/open", "-n", "-W", *keymap, bundle, "--args",
          "--core", core, "--root", package, "--rustyrb", compiler, "--workspace", workspace]
      end
      argv << (ui == "tui" ? "university" : "--university") if university
      system(launch_environment, *argv)
      Commands.propagate_status($?)
    end

    def default_workspace
      data_home = ENV["XDG_DATA_HOME"]
      data_home = File.join(Dir.home, ".local", "share") unless data_home && File.absolute_path?(data_home)
      File.expand_path("rustyruby/examples", data_home)
    end

    def package_root
      checkout = File.expand_path("../../packages/rustyruby-learn", __dir__)
      return checkout if File.file?(File.join(checkout, "core.rb"))
      found = Gem::Specification.find_all_by_name("rustyruby-learn").find do |spec|
        File.file?(File.join(spec.full_gem_path, "core.rb"))
      end
      raise ArgumentError, "learning package is unavailable; install rustyruby-learn (gem install rustyruby-learn)" unless found
      found.full_gem_path
    end

    def dependency_root(name)
      checkout = File.expand_path("../../packages/#{name}", __dir__)
      return checkout if File.directory?(checkout)
      Gem::Specification.find_by_name(name).full_gem_path
    rescue Gem::LoadError
      raise ArgumentError, "required package is missing: #{name}. Run rustyrb setup --with #{name.delete_prefix('rustyruby-')} --no-repl"
    end

    def check_tools(ui)
      if ui == "desktop"
        raise ArgumentError, "desktop examples require macOS" unless RUBY_PLATFORM.include?("darwin")
        selected = ENV["RUSTUP_TOOLCHAIN"]
        if selected && selected != "1.100.1"
          raise ArgumentError, "desktop examples require Rust 1.100.1; RUSTUP_TOOLCHAIN is #{selected}"
        end
      end
      chain = Commands.toolchain
      unless chain.refresh && chain.ready?
        raise ArgumentError, "native build tools unavailable: #{chain.problems.join('; ')}"
      end
      return unless ui == "desktop"
      _out, err, status = Open3.capture3(launch_environment, *desktop_command("rustc"), "--version")
      raise ArgumentError, "desktop examples require installed Rust 1.100.1 (rustup toolchain install 1.100.1): #{err.strip}" unless status.success?
    rescue Errno::ENOENT => error
      raise ArgumentError, "native build tool is missing: #{error.message}"
    end

    def launch_environment
      environment = Commands.toolchain.environment
      ruby_dir = File.dirname(RbConfig.ruby)
      paths = [ruby_dir, *environment.fetch("PATH").split(File::PATH_SEPARATOR)]
      environment.merge("PATH" => paths.uniq.join(File::PATH_SEPARATOR))
    end

    def desktop_command(tool)
      chain = Commands.toolchain
      rustup = chain.find("rustup")
      return [rustup, "run", "1.100.1", tool] if rustup

      version = chain.versions.fetch(tool)
      return [chain.public_send(tool)] if version.start_with?("#{tool} 1.100.1 ")

      raise ArgumentError, "desktop examples require rustup or direct Rust 1.100.1 tools"
    end

    def build_artifacts(package, ui, rebuild:)
      process = dependency_root("rustyruby-process-stream")
      ratatui = dependency_root("rustyruby-ratatui") if ui == "tui"
      gpui = dependency_root("rustyruby-gpui") if ui == "desktop"
      compiler_files = Dir[File.join(__dir__, "**", "*.rb")].reject { |path| path == __FILE__ }
      process_files = Dir[File.join(process, "rustyruby", "**", "*")].select { |path| File.file?(path) }
      bindings = File.join(package, "rustyruby/bindings")
      workspace_files = %w[learn_workspace.rb _learn_workspace.rs].map { |name| File.join(bindings, name) }
      core_key = fingerprint([File.join(package, "core.rb"), *workspace_files, *process_files, *compiler_files], "core")
      ui_inputs = if ui == "tui"
        [File.join(package, "ui/tui/main.rb"), *Dir[File.join(bindings, "{learn_tui*,_learn_tui*}.{rb,rs}")],
          *Dir[File.join(ratatui, "rustyruby", "**", "*")].select { |path| File.file?(path) }, *process_files]
      else
        [*Dir[File.join(package, "ui/gpui", "*.{rb,rs}")],
          File.join(bindings, "learn_gpui.rb"), File.join(gpui, "lib/rustyruby/desktop/text_keymap.rs"),
          File.join(gpui, "rustyruby/Cargo.lock")]
      end
      ui_key = fingerprint([*ui_inputs, *workspace_files, *compiler_files], ui)
      base = File.expand_path(ENV.fetch("R2R_LEARN_CACHE", File.join(ENV.fetch("XDG_CACHE_HOME", File.join(Dir.home, ".cache")), "rustyruby", "examples")))
      FileUtils.mkdir_p(base)
      core_dir = cached_build(base, "core-#{core_key}", "learn-core", rebuild: rebuild) do |staging|
        build_core(package, process, staging)
      end
      expected = ui == "tui" ? "learn-tui" : "RustyRuby Examples.app/Contents/MacOS/LearnBrowser"
      destination = cached_build(base, "#{ui}-#{ui_key}", expected, rebuild: rebuild) do |staging|
        ui == "tui" ? build_tui(package, process, ratatui, staging) : build_desktop(package, gpui, staging)
      end
      [File.join(core_dir, "learn-core"), destination]
    end

    def fingerprint(inputs, kind)
      digest = Digest::SHA256.new
      digest.update([kind, RUBY_VERSION, ENV["RUSTUP_TOOLCHAIN"], Commands.toolchain.versions].inspect)
      inputs.sort.each { |path| digest.update(path); digest.update(File.binread(path)) }
      digest.hexdigest
    end

    def cached_build(base, key, expected, rebuild:)
      destination = File.join(base, key)
      File.open(File.join(base, ".build.lock"), "w") do |lock|
        lock.flock(File::LOCK_EX)
        if File.exist?(destination) || File.symlink?(destination)
          raise ArgumentError, "cache path is not an owned build: #{destination}" unless File.directory?(destination) && !File.symlink?(destination) && File.file?(File.join(destination, ".rustyruby-learn-build")) && File.file?(File.join(destination, expected))
          return destination unless rebuild
        end
        staging = Dir.mktmpdir(".build-", base)
        begin
          warn "Building native examples #{key.split('-', 2).first}..."
          yield staging
          File.write(File.join(staging, ".rustyruby-learn-build"), "rustyruby-learn 0.1.0\n")
          FileUtils.remove_entry(destination) if File.exist?(destination)
          File.rename(staging, destination)
        rescue StandardError => error
          log = File.join(staging, "cargo.log")
          if File.file?(log)
            saved = File.join(base, "#{key}.failure-#{Process.pid}.log")
            FileUtils.cp(log, saved)
            raise ArgumentError, "#{error.message}; build log: #{saved}"
          end
          raise
        ensure
          FileUtils.remove_entry(staging) if File.exist?(staging)
        end
      end
      destination
    end

    def build_core(package, process, staging)
      Commands.build(["--plugin", File.join(process, "rustyruby/bindings/process_stream.rb"),
        "--plugin", File.join(package, "rustyruby/bindings/learn_workspace.rb"),
        File.join(package, "core.rb"), "--out", File.join(staging, "learn-core")], quiet: true)
    end

    def build_tui(package, process, ratatui, staging)
      bindings = File.join(package, "rustyruby/bindings")
      original = File.read(File.join(bindings, "learn_tui.rb"))
      binding = File.join(staging, "learn_tui.rb")
      process_binding = File.join(process, "rustyruby/bindings/process_stream.rb")
      ratatui_binding = File.join(ratatui, "rustyruby/bindings/widgets.rb")
      # Resolve sibling gems explicitly and anchor local imports at the package
      # before evaluating the binding from the build directory.
      original.sub!(/\Ause_plugin .*\nuse_plugin .*\n/) do
        "use_plugin #{process_binding.inspect}\nuse_plugin #{ratatui_binding.inspect}\n"
      end || raise(ArgumentError, "unexpected learn TUI binding imports")
      original.gsub!(/^use_plugin ['"](\.\/[^'"]+)['"]$/) do
        "use_plugin #{File.expand_path(Regexp.last_match(1), bindings).inspect}"
      end
      File.write(binding, original)
      Commands.build(["--plugin", binding, File.join(package, "ui/tui/main.rb"),
        "--out", File.join(staging, "learn-tui")], quiet: true)
    end

    def build_desktop(package, gpui, staging)
      cargo = File.join(staging, "cargo")
      program = Commands.program(File.join(package, "ui/gpui/app.rb"),
        plugins: [File.join(package, "rustyruby/bindings/learn_gpui.rb")])
      Commands.write_cargo_project(program, cargo)
      manifest = File.join(cargo, "Cargo.toml")
      FileUtils.cp(File.join(gpui, "rustyruby/Cargo.lock"), File.join(cargo, "Cargo.lock"))
      File.open(manifest, "a") { |file| file.puts "\n[profile.dev]\ndebug = 0" }
      events = File.join(staging, "cargo.jsonl")
      log = File.join(staging, "cargo.log")
      target = File.expand_path(ENV.fetch("LEARN_GPUI_TARGET_DIR", File.join(staging, "cargo-target")))
      framework = "gpui" unless ENV.key?("LEARN_GPUI_TARGET_DIR")
      success = BuildCache.with(framework, cargo, launch_environment) do |env|
        system(env, *desktop_command("cargo"), "build",
          "--manifest-path", manifest, "--target-dir", target,
          "--message-format=json-render-diagnostics", out: events, err: log)
      end
      raise ArgumentError, "desktop build failed; see #{log}" unless success
      binary = File.foreach(events).filter_map do |line|
        event = JSON.parse(line)
        event["executable"] if event["reason"] == "compiler-artifact" && event.dig("target", "name") == "rustyruby_program"
      end.last
      raise ArgumentError, "Cargo did not produce the learning executable; see #{log}" unless binary
      contents = File.join(staging, "RustyRuby Examples.app", "Contents")
      FileUtils.mkdir_p(File.join(contents, "MacOS"))
      FileUtils.cp(binary, File.join(contents, "MacOS", "LearnBrowser"), preserve: true)
      File.write(File.join(contents, "Info.plist"), <<~XML)
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
          <key>CFBundleExecutable</key><string>LearnBrowser</string>
          <key>CFBundleIdentifier</key><string>dev.rustyruby.learn-gpui</string>
          <key>CFBundleName</key><string>RustyRuby Examples</string>
          <key>CFBundlePackageType</key><string>APPL</string>
          <key>CFBundleVersion</key><string>1</string>
        </dict></plist>
      XML
      raise ArgumentError, "invalid app bundle plist" unless system("/usr/bin/plutil", "-lint", File.join(contents, "Info.plist"), out: File::NULL)
    end
  end
end
