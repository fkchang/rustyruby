require "fileutils"
require "open3"
require "tmpdir"
require "rbconfig"

module NativeImportChecks
  ROOT = File.expand_path("../..", __dir__)
  PLUGIN = File.join(ROOT, "experiments/terminal_bindings/bindings/semver.rb")
  EXAMPLE = File.join(ROOT, "experiments/terminal_bindings/native/versions.rb")
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")]
  INPUT = %w[2.4.1 1.0.0-beta.3+abc broken 01.0.0 18446744073709551615.1.2 18446744073709551616.0.0]

  def self.capture(*command)
    out, err, status = Open3.capture3(*command)
    [out, err, status.exitstatus]
  end

  def self.success(*command)
    out, err, status = capture(*command)
    abort "#{command.inspect}: #{err}" unless status == 0
    out
  end

  def self.verify
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "src"))
      FileUtils.cp(File.join(__dir__, "semver_reference.rs"), File.join(dir, "src/main.rs"))
      manifest = File.join(dir, "Cargo.toml")
      File.write(manifest, <<~TOML)
        [package]
        name = "semver_reference"
        version = "0.1.0"
        edition = "2021"
        [dependencies]
        semver = "=1.0.27"
      TOML
      reference = capture("cargo", "run", "--quiet", "--manifest-path", manifest, "--", *INPUT)
      abort "reference failed: #{reference.inspect}" unless reference.last == 0
      binary = File.join(dir, "versions")
      success(*CLI, "build", "--release", "--plugin", PLUGIN, EXAMPLE, "--out", binary)
      native = capture(binary, *INPUT)
      abort "version mismatch: #{native.inspect} vs #{reference.inspect}" unless native == reference
      abort "empty argv produced output" unless capture(binary) == ["", "", 0]
      run = capture(*CLI, "run", "--plugin", PLUGIN, EXAMPLE, "--", *INPUT)
      abort "run mismatch: #{run.inspect}" unless run == reference
      lines = File.readlines(EXAMPLE)
      {"Version.try_parse" => "semver::Version::parse", "version.major" => ".major"}.each do |ruby, rust|
        line = lines.index { |l| l.include?(ruby) } + 1
        out = success(*CLI, "explain", "--plugin", PLUGIN, "#{EXAMPLE}:#{line}")
        abort "missing source mapping: #{out}" unless out.include?(rust)
      end
      _, err, status = capture(*CLI, "emit", EXAMPLE)
      abort "missing import location: #{err}" unless status != 0 && err.include?("#{EXAMPLE}:1:")
      file = File.join(dir, "alias.rb")
      # Change both the visible type name and the Ruby method name on a copy.
      File.write(file, File.read(EXAMPLE).sub("as: :Version", "as: :Release").gsub("Version.try_parse", "Release.read"))
      plugin = File.join(dir, "semver.rb")
      File.write(plugin, File.read(PLUGIN).sub(":try_parse", ":read"))
      signature = File.join(dir, "semver.rbs")
      File.write(signature, File.read(PLUGIN.sub(/\.rb$/, ".rbs")).sub("try_parse", "read"))
      out = success(*CLI, "emit", "--plugin", plugin, file)
      abort "alias binding lost" unless out.include?("semver::Version::parse")
      # prerelease metadata is an object, even though Rust can display it.
      # Rust must check the binding's declared u64 type before passing it to puts.
      File.write(plugin, File.read(plugin).sub("u64_field :major", "u64_field :major, rust: :pre"))
      _, err, status = capture(*CLI, "build", "--plugin", plugin, file, "--out", File.join(dir, "bad-field"))
      field_line = File.readlines(file).index { |l| l.include?("version.major") } + 1
      abort "unverified field binding: #{err}" unless status != 0 && err.include?("#{file}:#{field_line}:")
      File.write(signature, File.read(signature).sub("(String)", "(Integer)"))
      _, err, status = capture(*CLI, "emit", "--plugin", plugin, file)
      abort "unchecked RBS: #{err}" unless status != 0 && err.include?(signature)
      import = lines.first
      File.write(file, import + "version = Version.try_parse(42)\n")
      _, err, status = capture(*CLI, "emit", "--plugin", PLUGIN, file)
      abort "missing Ruby diagnostic: #{err}" unless status != 0 && err.include?("#{file}:2:")
      # As in Ruby, a call on a value that may be nil fails only if it is nil when it runs.
      File.write(file, import + "version = Version.try_parse(\"1.0.0\")\nputs version.major\n")
      out = success(*CLI, "emit", "--plugin", PLUGIN, file)
      abort "no run-time nil check" unless out.include?("undefined method 'major' for nil")
    end
    puts "RBS-backed semver import matched a hand-written Rust program, including invalid input and u64 boundaries."
  end
end

NativeImportChecks.verify
