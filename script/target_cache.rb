require "fileutils"
require "find"

module TargetCache
  ROOT = File.expand_path("../target", __dir__)
  SIGNATURE = "Signature: 8a477f597d28d172789f06886806bc55\n# This file is a cache directory tag created by cargo."
  INTERMEDIATES = %w[build deps incremental .fingerprint].freeze
  LOCKS = %w[.cargo-lock .cargo-build-lock .cargo-artifact-lock].freeze
  PROTECTED = /\.(?:app|sqlite\d*|db|git)(?:-wal|-shm|-journal)?\z/i

  module_function

  def run(mode, before: nil, root: ROOT)
    return unless File.directory?(root) && !File.symlink?(root)

    total = 0
    Find.find(root, ignore_error: false) do |path|
      next unless File.lstat(path).directory?
      Find.prune if PROTECTED.match?(path)
      next unless %w[debug release].include?(File.basename(path))
      # Cargo's separate build directory only has .cargo-build-lock.
      next unless cargo_cache?(File.dirname(path))
      next unless %w[.cargo-lock .cargo-build-lock].any? { |name| File.file?(File.join(path, name)) }

      total += process(path, mode, before)
      Find.prune
    end
    puts format("%s ~%.2f GiB of Cargo intermediates (excluding hard links)", mode == :sizes ? "Found" : "Removed", total / 1024.0**3)
  end

  def cargo_cache?(path)
    tag = File.join(path, "CACHEDIR.TAG")
    File.file?(tag) && !File.symlink?(tag) && File.read(tag, 128).start_with?(SIGNATURE)
  end

  def process(directory, mode, before)
    locks = []
    LOCKS.each do |name|
      path = File.join(directory, name)
      next unless File.exist?(path)
      return skip(directory, "unexpected lock") unless File.lstat(path).file?

      locks << File.open(path, File::RDWR | File::NOFOLLOW)
      return skip(directory, "busy") unless locks.last.flock(File::LOCK_EX | File::LOCK_NB)
    end

    paths = INTERMEDIATES.map { |name| File.join(directory, name) }
    paths.select! { |path| File.directory?(path) && !File.symlink?(path) }
    return 0 if paths.empty?

    bytes = 0
    Find.find(*paths, ignore_error: false) do |path|
      return skip(directory, "contains app, repository or database") if PROTECTED.match?(path)
      stat = File.lstat(path)
      return skip(directory, "recent") if before && stat.mtime >= before
      bytes += (stat.blocks ? stat.blocks * 512 : stat.size) if stat.file? && stat.nlink == 1
    end

    puts format("%8.1f MiB  %s", bytes / 1024.0**2, directory)
    $stdout.flush
    paths.each { |path| FileUtils.remove_entry(path) } if mode == :clean
    bytes
  ensure
    locks.each(&:close)
  end

  def skip(directory, reason)
    puts "Skipping #{directory} (#{reason})"
    0
  end
end
