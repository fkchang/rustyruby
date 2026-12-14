require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "verify_ratatui_tutorials"

module RatcnPackageChecks
  ROOT = File.expand_path("..", __dir__)
  RUBY = RbConfig.ruby
  GEM = File.join(File.dirname(RUBY), "gem")
  ARCHIVES = %w[bundler-4.1.0 io-console-0.9.5 reline-0.7.0 prism-1.9.0].freeze

  def self.run(environment, directory, *command)
    output, error, status = Open3.capture3(environment, *command, chdir: directory)
    raise "#{command.join(' ')} failed (#{status.exitstatus}):\n#{output}#{error}" unless status.success?
    output
  end

  def self.stage(root)
    app = File.join(root, "app")
    gems = File.join(root, "gems")
    FileUtils.mkdir_p([app, gems])
    FileUtils.cp_r(File.join(ROOT, "examples/ratcn_review/."), app)

    core = File.join(root, "rustyruby-0.0.1.gem")
    ratcn = File.join(root, "rustyruby-ratcn-0.1.0.gem")
    run({}, ROOT, RUBY, GEM, "build", "rustyruby.gemspec", "--output", core)
    run({}, File.join(ROOT, "packages/rustyruby-ratcn"), RUBY, GEM, "build", "rustyruby-ratcn.gemspec", "--output", ratcn)

    caches = [ENV["R2R_RATCN_GEM_CACHE"], *Gem.path.map { |path| File.join(path, "cache") }].compact
    dependencies = ARCHIVES.map do |name|
      caches.map { |cache| File.join(cache, "#{name}.gem") }.find { |path| File.file?(path) } ||
        raise("missing cached #{name}.gem; set R2R_RATCN_GEM_CACHE to its directory")
    end
    environment = ENV.keys.grep(/\ABUNDLE_/).to_h { |key| [key, nil] }.merge(
      "GEM_HOME" => gems, "GEM_PATH" => gems, "RUBYLIB" => nil, "RUBYOPT" => nil,
      "BUNDLE_IGNORE_CONFIG" => "true"
    )
    run(environment, root, RUBY, GEM, "install", "--local", "--no-document",
      *dependencies, core, ratcn)
    [app, environment, File.join(gems, "bin")]
  end

  def self.generate_project(root, app, environment)
    project = File.join(root, "cargo-project")
    code = <<~'RUBY'
      require "digest"
      require "rustyruby/commands"
      abort "legacy Ratatui gem installed" unless Gem::Specification.find_all_by_name("rustyruby-ratatui").empty?
      compiled = RustyRuby::Commands.program("app.rb")
      unless compiled.dependencies["ratatui"] == "=0.30.2" &&
          compiled.dependencies.dig("ratcn", :version) == "=0.1.1"
        abort "unexpected Rust dependency graph: #{compiled.dependencies.inspect}"
      end
      RustyRuby::Commands.write_cargo_project(compiled, ARGV.fetch(0))
      puts Digest::SHA256.hexdigest(JSON.generate(compiled.dependencies.sort))[0, 20]
    RUBY
    graph = run(environment, app, RUBY, "-e", code, project).strip
    [project, graph]
  end

  def self.verify
    Dir.mktmpdir("rustyruby-ratcn-package-") do |root|
      app, environment, bin = stage(root)
      run(environment, app, RUBY, File.join(bin, "bundle"), "check")
      cli_source = run(environment, app, RUBY, File.join(bin, "rustyrb"), "emit", "app.rb")
      unless cli_source.include?("mod ratcn_panel") && !cli_source.include?(ROOT)
        raise "installed CLI did not resolve the packaged panel binding"
      end
      puts "Installed CLI resolved require 'rustyruby/ratcn' outside the checkout."

      project, graph = generate_project(root, app, environment)
      FileUtils.cp(File.join(app, "rustyruby-locks", "#{graph}.lock"), File.join(project, "Cargo.lock"))
      target = File.expand_path(ENV.fetch("R2R_RATCN_TARGET_DIR", File.join(root, "cargo-target")))
      run(environment.merge("CARGO_INCREMENTAL" => "0", "CARGO_PROFILE_DEV_DEBUG" => "0"),
        project, "cargo", "build", "--locked", "--target-dir", target)
      native = File.join(target, "debug", "rustyruby_program")
      verify_pty(native)
      if (destination = ENV["R2R_RATCN_DEMO_BINARY"])
        FileUtils.mkdir_p(File.dirname(destination))
        FileUtils.cp(native, destination)
        puts "Verified demo: #{File.expand_path(destination)}"
      end
    end
  end

  def self.verify_pty(native)
    RatatuiTutorialChecks.with_session(native) do |app|
      app.await("packaged app draws controls and choices") do |screen, _|
        screen.include?("□ Approved") && screen.include?("Build spare") && screen.include?("Release shared")
      end
      app.key(" ")
      app.await("packaged checkbox") { |screen, _| screen.include?("■ Approved") }
      app.key("\t\r")
      app.await("packaged button") { |screen, _| screen.include?("Approval reviewed") }

      app.key("\tzz")
      app.await("packaged filter empty state") { |screen, _| screen.include?("No matches") && !screen.include?("Build shared") }
      app.key("\e")
      app.await("packaged scoped Escape") { |screen, _| screen.include?("Build shared") }
      app.key("shared\t\e[B\r")
      app.await("packaged literal choice") { |screen, _| screen.include?("Build accepted") && !screen.include?("Build spare") }

      app.key("\t\tshared\t\e[B\r")
      app.await("packaged runtime choice changes") { |screen, _| screen.include?("Release accepted") && !screen.include?("Release shared") }
      app.key("\x03")
      app.finish
      raise "installed Ratcn app did not exit cleanly" unless app.status.success?
    end
    puts "Installed Ratcn passed mounted controls, two searchable pickers, scoped actions, and terminal cleanup."
  end
end

RatcnPackageChecks.verify if $PROGRAM_NAME == __FILE__
