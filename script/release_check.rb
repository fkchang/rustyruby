# frozen_string_literal: true

require "fileutils"
require "open3"
require "optparse"
require "rbconfig"
require "rubygems/package"
require "shellwords"
require "tmpdir"

class ReleaseCheck
  ROOT = File.expand_path("..", __dir__)
  RUBY = RbConfig.ruby
  PACKAGES = %w[rustyruby rustyruby-process-stream rustyruby-ratatui
                rustyruby-ratcn rustyruby-seaorm rustyruby-gpui
                rustyruby-topcoat rustyruby-learn rustyruby-resources rustyruby-nobu].freeze
  COURSE = %w[uni-hello uni-collections uni-optional uni-result uni-parallel].freeze

  def initialize(work, core_only:, offline:, gem_cache:, output:)
    @packages = core_only ? PACKAGES.first(1) : PACKAGES
    @release = ENV.fetch("RUSTYRUBY_RELEASE_VERSION", "0.1.0.pre.5")
    @stage = File.join(work, "source")
    @app = File.join(work, "outside")
    @gems = File.join(work, "gems")
    @archives = File.join(work, "archives")
    @learn_cache = File.join(work, "learn")
    @cli = File.join(@gems, "bin", "rustyrb")
    @output = output
    @gem_caches = [gem_cache, *Gem.path.map { |path| File.join(path, "cache") }].compact
    @environment = ENV.keys.grep(/\ABUNDLE_/).to_h { |key| [key, nil] }.merge(
      "GEM_HOME" => @gems, "GEM_PATH" => @gems, "RUBYLIB" => nil, "RUBYOPT" => nil,
      "PATH" => [File.join(@gems, "bin"), File.dirname(RUBY), ENV.fetch("PATH")].join(File::PATH_SEPARATOR),
      "TMPDIR" => work, "XDG_CACHE_HOME" => File.join(work, "cache"), "XDG_CONFIG_HOME" => File.join(work, "config"),
      "R2R_LEARN_COMPILER" => nil, "R2R_LEARN_CACHE" => @learn_cache,
      "CARGO_PROFILE_DEV_DEBUG" => "0", "CARGO_INCREMENTAL" => "0",
      "RUSTYRUBY_RELEASE_VERSION" => nil
    )
    @environment["CARGO_NET_OFFLINE"] = "true" if offline
  end

  def verify
    FileUtils.mkdir_p([@stage, @app, @gems, @archives])
    run(ROOT, "git", "checkout-index", "--all", "--prefix=#{@stage}/")
    specifications = build_gems
    install_gems(specifications)

    %w[debug_workflow spec_workflow].each do |example|
      FileUtils.cp_r(File.join(@stage, "experiments", example), @app)
    end
    %w[aggregation ruby_job].each do |example|
      FileUtils.cp(File.join(@stage, "examples/programs", "#{example}.rb"), @app)
    end
    FileUtils.remove_entry(@stage)

    check_core
    check_skills
    run(@app, @cli, "new-ruby-feature", "integer_itself")
    expect(run(@app, @cli, "makepr", "rustyrb_features/integer_itself"), "Local preview only", "lib/rustyruby/features/integer_itself/binding.rb")
    unless @packages.size == 1
      install_profile("--with", "learn")
      check_installed(%w[rustyruby rustyruby-process-stream rustyruby-ratatui rustyruby-learn])
      check_learning
      install_profile("--with", "gpui,resources")
      check_installed(%w[rustyruby rustyruby-process-stream rustyruby-ratatui rustyruby-learn rustyruby-gpui rustyruby-resources])
      run(@app, @cli, "new-gpui-kit-component", "priority_picker")
      raise "Missing GPUI component" unless File.file?(File.join(@app, "components/priority_picker/test.rs"))
      check_single_targets
      install_profile("--profile", "nobu")
      check_installed(PACKAGES)
      check_resources
    end
    retain_archives if @output
    puts "Release check passed for #{@packages.size} gem(s) at #{@release}."
  end

  private

  def build_gems
    ENV["RUSTYRUBY_RELEASE_VERSION"] = @release
    @packages.to_h do |name|
      directory = File.file?(File.join(@stage, "#{name}.gemspec")) ? @stage : File.join(@stage, "packages", name)
      spec = Dir.chdir(directory) do
        package = Gem::Specification.load("#{name}.gemspec")
        unless package&.name == name && package.version.to_s == @release
          raise "Expected #{name}.gemspec to declare #{name} #{@release}"
        end
        package.runtime_dependencies.each do |dependency|
          next unless PACKAGES.include?(dependency.name)
          unless dependency.requirement == Gem::Requirement.new("= #{@release}")
            raise "#{name} must pin #{dependency.name} to #{@release}"
          end
        end
        Gem::Package.build(package, false, false, File.join(@archives, package.file_name))
        package
      end
      [name, spec]
    end
  end

  def install_gems(specifications)
    requirements = specifications.values.flat_map(&:runtime_dependencies).group_by(&:name)
    # Reline requires io-console, which has a native extension.
    reline = cached_dependency("reline", requirements.fetch("reline"))
    dependencies = [cached_dependency("io-console", reline.last.runtime_dependencies), reline]
    dependencies << cached_dependency("prism", requirements.fetch("prism")) if requirements.key?("prism")
    dependencies << cached_dependency("csv", requirements.fetch("csv")) if requirements.key?("csv")

    run(@app, RUBY, "-S", "gem", "install", "--local", "--no-document", *dependencies.map(&:first))
    run(@archives, RUBY, "-S", "gem", "install", "--local", "--no-document", specifications.fetch("rustyruby").file_name)
    check_installed(["rustyruby"])
    return unless specifications.key?("rustyruby-nobu")
    members = specifications.fetch("rustyruby-nobu").runtime_dependencies.map(&:name)
    raise "Incomplete Nobu collection" unless members.sort == (PACKAGES - ["rustyruby-nobu"]).sort
  end

  def install_profile(*options)
    run(@archives, @cli, "setup", *options, "--no-repl", "--yes", "--local")
  end

  def check_installed(expected)
    files = Dir[File.join(@gems, "specifications", "rustyruby-*.gemspec")]
    actual = files.map { |path| File.basename(path, "-#{@release}.gemspec") }
    raise "Expected #{expected.inspect}, installed #{actual.inspect}" unless actual.sort == expected.sort
  end

  def cached_dependency(name, requirements)
    archives = @gem_caches.flat_map { |cache| Dir.glob(File.join(cache, "#{name}-*.gem")) }
    candidates = archives.filter_map do |archive|
      spec = Gem::Package.new(archive).spec
      if spec.name == name && !spec.version.prerelease? && Gem::Platform.match_spec?(spec) &&
          spec.required_ruby_version.satisfied_by?(Gem.ruby_version) &&
          requirements.all? { |dependency| dependency.matches_spec?(spec) }
        [archive, spec]
      end
    end
    candidates.max_by { |_archive, spec| spec.version } ||
      raise("Missing compatible #{name} .gem archive. Use --gem-cache DIR or populate the RubyGems cache.")
  end

  def retain_archives
    Dir.mkdir(@output)
    begin
      FileUtils.cp(Dir.glob(File.join(@archives, "*.gem")), @output)
    rescue SystemCallError
      FileUtils.remove_entry(@output)
      raise
    end
    puts "Tested gems saved to #{@output}"
  end

  def check_core
    legacy = File.join(@gems, "bin", "ruby2rust")
    raise "Installed alias help differs" unless run(@app, @cli, "--help") == run(@app, legacy, "--help")
    version = run(@app, @cli, "--version")
    raise "Installed compiler reported #{version.inspect}" unless version == "rustyruby #{@release}\n"
    expect(run(@app, @cli, "doctor"), "Passed: native program and spec.")
    expect(run(@app, @cli, "setup", "--no-repl"), "Ready: compile, run, and test")
    expect(run(@app, @cli, "run", "ruby_job.rb"), "Ruby\n")
    expect(run(@app, @cli, "run", "aggregation.rb"), "Total: 248\nPassing: 2\n")
    File.write(File.join(@app, "strings.rb"), <<~'SOURCE')
      words = " grace\t ADA  ".split()
      puts words.map { |word| word.capitalize }.join(", ")
      puts "a::b::".split(":").length
      puts "aa-bb".tr("-", " ").squeeze
    SOURCE
    expect(run(@app, @cli, "run", "strings.rb"), "Grace, Ada\n3\na b\n")
    expect(run(File.join(@app, "debug_workflow"), @cli, "run", "main.rb"), "30\n")
    specs = File.join(@app, "spec_workflow")
    expect(run(specs, @cli, "test", "test"), "3 examples, 0 failures")
    expect(run(specs, @cli, "test", "--plugin", "binding.rb", "native"), "2 examples, 0 failures")
  end

  def check_skills
    paths = run(@app, @cli, "skills").lines.map(&:chomp)
    names = %w[rustyruby rustyruby-feature rustyruby-gpui-component rustyruby-optimize]
    raise "Incomplete agent skills" unless paths.map { |p| File.basename(File.dirname(p)) }.sort == names
    2.times { run(@app, @cli, "skills", "install") }
    paths.each do |source|
      name = File.basename(File.dirname(source))
      copy = File.join(@app, ".agents/skills", name, "SKILL.md")
      raise "Incorrect installed skill #{name}" unless FileUtils.compare_file(source, copy)
    end
    guide = File.read(File.join(@app, ".agents/skills/rustyruby-feature/SKILL.md"))
    run(@app, @cli, "new-ruby-feature", "integer_abs2")
    directory = File.join(@app, "rustyrb_features/integer_abs2")
    File.write(File.join(directory, "binding.rb"), guide.match(/```ruby\n(.*?)```/m)[1])
    File.write(File.join(directory, "example.rb"), "puts (-7).abs2\nputs 0.abs2\nputs 42.abs2\n")
    expect(run(@app, @cli, "feature", "check", directory), "stdout match")
    expect(run(directory, @cli, "run", "--plugin", "./binding.rb", "example.rb"), "49\n0\n1764\n")
    expect(run(@app, @cli, "cache", "info"), @environment.fetch("XDG_CACHE_HOME"))
  end

  def check_single_targets
    generator = File.join(@gems, "bin", "rustyrb-resource")
    run(@app, generator, "new", "single", "--example", "projects")
    directory = File.join(@app, "single")
    %w[tui desktop web].each do |target|
      run(directory, generator, "generate", "--ui", target, "--out", target)
      raise "Unexpected adapters for #{target}" unless Dir.children(File.join(directory, target)) == [target]
    end
  end

  def check_resources
    generator = File.join(@gems, "bin", "rustyrb-resource")
    %w[crew projects].each do |example|
      run(@app, generator, "new", example, "--example", example)
      directory = File.join(@app, example)
      run(directory, generator, "generate")
      %w[tui desktop].each do |adapter|
        app = File.join(directory, "generated", adapter)
        run(app, "bundle", "lock", "--local")
        rust = run(app, @cli, "emit", "app.rb")
        expect(rust, "fn main()")
      end
      web = File.join(directory, "generated", "web")
      expect(run(web, File.join(@gems, "bin", "rustyrb-topcoat"), "emit", "app.rb"), "fn main(")
    end
  end

  def check_learning
    package = File.join(@gems, "gems", "rustyruby-learn-#{@release}")
    examples = build_learning("examples", package)
    university = build_learning("university", package)
    raise "University mode missing" unless university.fetch("MODE") == "university"
    %w[CORE UI].each do |key|
      raise "University did not reuse the installed examples build" unless examples.fetch(key) == university.fetch(key)
    end
    catalog = run(@app, examples.fetch("CORE"), "catalog", package)
    expect(catalog, "item\thello\t", "item\tnative-spec\t", "item\tdata-records\t")
    records = File.join(package, "examples", "data_records.rb")
    expected = run(@app, RUBY, records)
    raise "Installed data records example differs from CRuby" unless run(@app, @cli, "run", records) == expected
    course = run(@app, university.fetch("CORE"), "catalog", package, "university", @cli, university.fetch("WORKSPACE"))
    lessons = course.lines.grep(/\Alesson\t/).map { |line| line.split("\t")[1] }
    raise "Expected University lessons #{COURSE.inspect}, got #{lessons.inspect}" unless lessons == COURSE
    expect(course, "progress\tuni-hello\t-")
  end

  def build_learning(command, package)
    workspace = File.join(@app, "#{command} workspace")
    output = run(@app, @cli, command, "--ui", "tui", "--workspace", workspace, "--build-only")
    paths = output.lines.grep(/\A[A-Z]+=/).to_h { |line| line.chomp.split("=", 2) }
    unless paths.fetch("ROOT") == package && paths.fetch("RUSTYRB") == @cli &&
        paths.fetch("WORKSPACE") == workspace && !File.exist?(workspace)
      raise "Unexpected installed paths for #{command}:\n#{output}"
    end
    %w[CORE UI].each do |key|
      artifact = paths.fetch(key)
      unless File.file?(artifact) && File.executable?(artifact) && File.realpath(artifact).start_with?("#{@learn_cache}/")
        raise "Missing installed #{command} #{key} executable: #{artifact}"
      end
    end
    paths
  end

  def expect(output, *strings)
    strings.each do |string|
      raise "Expected #{string.inspect} in:\n#{output}" unless output.include?(string)
    end
  end

  def run(directory, *command)
    puts "$ #{command.shelljoin}"
    out, err, status = Open3.capture3(@environment, [command.first, command.first], *command.drop(1), chdir: directory)
    raise "Command failed (#{status.exitstatus}) in #{directory}:\n#{out}#{err}" unless status.success?
    out + err
  end
end

options = {core_only: false, offline: false, gem_cache: nil, output: nil}
parser = OptionParser.new do |arguments|
  arguments.banner = "Usage: ruby script/release_check.rb [options]"
  arguments.on("--core-only", "Build and check only the compiler gem") { options[:core_only] = true }
  arguments.on("--offline", "Require cached Cargo crates as well as local gem archives") { options[:offline] = true }
  arguments.on("--gem-cache DIR", "Also search DIR for dependency .gem archives") do |directory|
    options[:gem_cache] = File.expand_path(directory)
  end
  arguments.on("--output DIR", "Save tested .gem archives to a new directory") do |directory|
    options[:output] = File.expand_path(directory)
  end
end

begin
  parser.parse!
  raise OptionParser::InvalidArgument, ARGV.join(" ") unless ARGV.empty?
  if options[:output] && (File.exist?(options[:output]) || File.symlink?(options[:output]))
    raise "Output directory already exists: #{options[:output]}"
  end
  $stdout.sync = true
  Dir.mktmpdir("rustyruby-release-") do |work|
    ReleaseCheck.new(File.realpath(work), **options).verify
  end
rescue OptionParser::ParseError, RuntimeError, KeyError, SystemCallError => error
  abort error.message
end
