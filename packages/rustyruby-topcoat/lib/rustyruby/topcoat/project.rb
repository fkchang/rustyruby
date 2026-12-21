require "rustyruby/build_cache"

module RustyRuby::Topcoat
  class Project
    TEMPLATES = File.join(ROOT, "templates")

    def initialize(path, database: nil)
      @database = database
      raise ArgumentError, "expected an existing .rb file: #{path}" unless path.end_with?(".rb") && File.file?(path)
      @path = File.expand_path(path)
      @name = File.basename(path, ".rb")
      raise ArgumentError, "invalid application name" if ["", ".", ".."].include?(@name)
      @root = File.dirname(@path)
      @storage = File.join(@root, ".rustyruby", "topcoat")
      @directory = File.join(@storage, "build", @name)
    end

    def source
      compiler = Compiler.new
      generated = compiler.compile(File.read(@path, encoding: "UTF-8"), shared_roster: !@database.nil?)
      @helper = compiler.uses_computed ? File.join(@root, "#{@name}_computed.rs") : nil
      raise ArgumentError, "missing computed helpers at #{@helper}" if @helper && !File.file?(@helper)
      generated
    rescue ArgumentError => error
      raise ArgumentError, "#{@path}: #{error.message}"
    end

    def execute(command, toolchain)
      generated = source
      testing = command == "test"
      FileUtils.mkdir_p(@directory, mode: 0o700)
      File.open(File.join(@directory, "build.lock"), "a") do |lock|
        lock.flock(File::LOCK_EX)
        prepare(generated, testing)
        cargo = [toolchain.cargo, testing ? "test" : "build", "--locked", "--target-dir", "target"]
        success = RustyRuby::BuildCache.with("topcoat", @directory, toolchain.environment) do |env|
          system(env, *cargo, chdir: @directory, out: testing ? $stdout : $stderr)
        end
        exit($?.exitstatus || 1) unless success
      end
      return if testing
      binary = File.join(@directory, "target", "debug", "ruby-topcoat#{RbConfig::CONFIG['EXEEXT']}")
      return puts binary if command == "build"
      database = @database || ENV.fetch("TOPCOAT_DB", File.join(@storage, "#{@name}.sqlite3"))
      FileUtils.mkdir_p(File.dirname(database), mode: 0o700) unless @database
      exec({"TOPCOAT_DB" => database}, [binary, binary])
    end

    private

    def prepare(generated, testing)
      src = File.join(@directory, "src")
      FileUtils.mkdir_p(src)
      %w[Cargo.toml Cargo.lock].each { |file| copy(File.join(TEMPLATES, file), @directory) }
      %w[database.rs shared_roster.rs debounce.js button.rs card.rs].each { |file| copy(File.join(TEMPLATES, file), src) }
      css = File.join(@root, "style.css")
      copy(File.file?(css) ? css : File.join(TEMPLATES, "demo.css"), src, "demo.css")
      copy(@helper, src, "computed.rs") if @helper
      if testing
        test = File.join(@root, "#{@name}_test.rs")
        raise ArgumentError, "no native tests found at #{test}" unless File.file?(test)
        copy(test, src, "app_test.rs")
        fixture = File.join(@root, "001_tasks.sql")
        copy(fixture, src) if File.file?(fixture)
        generated << "\n#[cfg(test)] include!(\"app_test.rs\");\n"
      end
      generated += RustyRuby::BuildCache::PROJECT_KEY
      path = File.join(src, "main.rs")
      File.write(path, generated) unless File.file?(path) && File.read(path) == generated
    end

    def copy(source, directory, name = File.basename(source))
      target = File.join(directory, name)
      FileUtils.cp(source, target) unless File.file?(target) && FileUtils.compare_file(source, target)
    end
  end
end
