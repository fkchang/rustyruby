require "fileutils"
require "find"

module RustyRuby
  module BuildCache
    FRAMEWORKS = %w[gpui ratcn topcoat].freeze
    IDLE = 7 * 86_400
    # Cargo fingerprints env! inputs. Two generated apps can have identical
    # crate names and older source mtimes even when their contents differ.
    PROJECT_KEY = %Q(\nconst _: Option<&str> = option_env!("RUSTYRUBY_BUILD_PROJECT");\n)
    module_function

    def framework(dependencies)
      names = dependencies.map { |key, spec| (spec.is_a?(Hash) && spec[:package] || key).to_s }
      return "gpui" if names.include?("gpui-kit")
      "ratcn" if names.include?("ratcn")
    end

    def root
      base = ENV["XDG_CACHE_HOME"]
      base = File.join(Dir.home, ".cache") if base.to_s.empty? || !File.absolute_path?(base)
      File.expand_path(File.join(base, "rustyruby", "build-v1"))
    end

    def with(framework, project, environment)
      return yield(environment) unless FRAMEWORKS.include?(framework)

      env = environment.merge("RUSTYRUBY_BUILD_PROJECT" => File.realpath(project))
      return yield(env) if ENV.key?("CARGO_BUILD_BUILD_DIR") || env.key?("CARGO_BUILD_BUILD_DIR") ||
        ENV["RUSTYRUBY_BUILD_CACHE"] == "off"

      lock = acquire(framework)
      return yield(env) unless lock

      directory = File.join(root, framework)
      return yield(env) if File.symlink?(directory)
      env["CARGO_BUILD_BUILD_DIR"] = directory
      env["CARGO_INCREMENTAL"] = "0" unless ENV.key?("CARGO_INCREMENTAL") || env.key?("CARGO_INCREMENTAL")
      %w[CARGO_PROFILE_DEV_DEBUG CARGO_PROFILE_TEST_DEBUG].each do |key|
        env[key] = "0" unless ENV.key?(key) || env.key?(key)
      end
      yield(env)
    ensure
      lock&.close
    end

    def acquire(framework)
      FileUtils.mkdir_p(root, mode: 0o700)
      return if File.symlink?(root)
      FRAMEWORKS.each { |name| sweep(name, :prune) }
      # Never adopt a pre-existing directory that lacks our ownership marker.
      existing = File.exist?(File.join(root, framework))
      lock = open_lock(framework, create: !existing)
      lock.flock(File::LOCK_EX)
      FileUtils.touch(lock.path)
      lock
    rescue SystemCallError => error
      lock&.close
      warn "rustyrb: shared build cache unavailable (#{error.message}), using local Cargo output"
      nil
    end

    def open_lock(name, create: false)
      path = File.join(root, "#{name}.lock")
      raise Errno::ELOOP, path if File.symlink?(path)
      flags = File::RDWR
      flags |= File::NOFOLLOW if defined?(File::NOFOLLOW)
      flags |= File::CREAT if create
      File.open(path, flags, 0o600)
    end

    def sweep(name, operation)
      directory = File.join(root, name)
      return unless File.directory?(directory) && !File.symlink?(directory)
      return if File.symlink?(File.join(root, "#{name}.lock"))
      lock = open_lock(name)
      return :busy unless lock.flock(File::LOCK_EX | File::LOCK_NB)
      return :recent if operation == :prune && lock.stat.mtime > Time.now - IDLE
      tag = File.join(directory, "CACHEDIR.TAG")
      return unless File.file?(tag) && !File.symlink?(tag) &&
        File.read(tag, 128).start_with?("Signature: 8a477f597d28d172789f06886806bc55")
      return size(directory) if operation == :info
      return :protected unless clear(directory)
      FileUtils.touch(lock.path)
      :removed
    rescue Errno::ENOENT
      nil
    ensure
      lock&.close
    end

    def size(directory)
      bytes = 0
      Find.find(directory) do |path|
        stat = File.lstat(path)
        bytes += stat.size if stat.file?
      end
      format("%.1f MiB", bytes / 1048576.0)
    end

    def clear(directory)
      # Only Cargo owns these children. Preserve unrelated files and outputs.
      paths = %w[debug release].flat_map do |profile|
        path = File.join(directory, profile)
        next [] if File.symlink?(path) || !File.directory?(path)
        %w[build deps incremental .fingerprint].map { |part| File.join(path, part) }
      end
      paths.select! { |path| File.directory?(path) && !File.symlink?(path) }
      return true if paths.empty?
      Find.find(*paths, ignore_error: false) do |path|
        return false if /\.(?:app|sqlite\d*|db|git)(?:-wal|-shm|-journal)?\z/i.match?(path)
      end
      paths.each { |path| FileUtils.remove_entry(path) }
      true
    end

    def call(args)
      operation = args.empty? ? "info" : args.first
      raise ArgumentError, Commands::HELP["cache"] unless args.size <= 1 && %w[info prune clean].include?(operation)
      puts root
      return if File.symlink?(root)
      FRAMEWORKS.each { |name| puts "#{name}  #{sweep(name, operation.to_sym) || 'no managed cache'}" }
    end
  end
end
