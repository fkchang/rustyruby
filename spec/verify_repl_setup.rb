require "tmpdir"
require "fileutils"
require "open3"
require "rbconfig"
require "json"

ROOT = File.expand_path("..", __dir__)
RUBY = RbConfig.ruby

def executable(path, body)
  FileUtils.mkdir_p(File.dirname(path))
  File.write(path, "#!#{RUBY}\n#{body}\n")
  File.chmod(0755, path)
end

Dir.mktmpdir("rustyruby-repl-setup-check-") do |root|
  checkout = File.join(root, "checkout")
  FileUtils.mkdir_p(checkout)
  %w[lib bin].each { |path| FileUtils.cp_r(File.join(ROOT, path), checkout) }
  templates = File.join(root, "templates")
  executable(File.join(templates, "rustc"), <<~'CODE')
    root = File.expand_path("..", __dir__)
    case ARGV
    when ["--version"] then puts "rustc #{File.basename(root)} (fixture)"
    when ["--print", "sysroot"] then puts root
    else
      source = File.read(ARGV.find { |arg| arg.end_with?(".rs") })
      message = ARGV.include?("--test") ? "1 passed" : "rustyruby-ready"
      abort "unexpected compilation" unless ARGV.include?("--test") || source.include?(message)
      binary = ARGV.fetch(ARGV.index("-o") + 1)
      File.write(binary, "#!#{RbConfig.ruby}\nputs #{message.inspect}\n")
      File.chmod(0755, binary)
    end
  CODE
  executable(File.join(templates, "cargo"), <<~'CODE')
    require "fileutils"
    require "json"
    if ARGV == ["--version"]
      puts "cargo #{File.basename(File.expand_path('..', __dir__))} (fixture)"
      exit
    end
    File.open(ENV.fetch("INSTALL_LOG"), "a") { |f| f.puts JSON.generate(["cargo", *ARGV]) }
    abort "simulated Cargo failure" if ENV["FAIL_CARGO"]
    abort "unpinned Cargo install" unless ARGV[0,4] == ["install", "--locked", "--version", "0.23.0"] && ARGV.last == "evcxr_repl"
    root = ARGV.fetch(ARGV.index("--root") + 1)
    FileUtils.mkdir_p(File.join(root, "bin"))
    FileUtils.cp(ENV.fetch("BACKEND_TEMPLATE"), File.join(root, "bin/evcxr"))
  CODE
  executable(File.join(templates, "evcxr"), <<~'CODE')
    if ARGV == ["--version"]
      puts "evcxr 0.23.0"
      exit
    end
    abort "simulated backend startup failure" if ENV["FAIL_BACKEND"]
    STDOUT.sync = true
    print ">> "
    while (line = STDIN.gets)
      puts "rustyruby-repl-ready" if line.include?("rustyruby-repl-ready")
      puts line[/R2R_DONE_[0-9a-f]+/]
      print "\u0091>> "
    end
  CODE

  scenario = lambda do |name, default: "1.98.1", &block|
    directory = File.join(root, name)
    shim = File.join(directory, "cargo/bin")
    installed = File.join(directory, "installed")
    FileUtils.mkdir_p(File.join(installed, default, "bin"))
    %w[rustc cargo].each do |tool|
      FileUtils.cp(File.join(templates, tool), File.join(installed, default, "bin", tool))
      executable(File.join(shim, tool), <<~CODE)
        version = ENV.fetch("RUSTUP_TOOLCHAIN", #{default.inspect})
        exec(File.join(#{installed.inspect}, version, "bin", #{tool.inspect}), *ARGV)
      CODE
    end
    executable(File.join(shim, "rustup"), <<~'CODE')
      require "fileutils"
      require "json"
      installed = ENV.fetch("INSTALLED")
      active = ENV.fetch("RUSTUP_TOOLCHAIN", ENV.fetch("DEFAULT_RUST"))
      case ARGV[0,2]
      when ["show", "active-toolchain"]
        puts "#{active} (#{ENV['DIRECTORY_OVERRIDE'] ? 'directory override' : 'default'})"
      when ["toolchain", "list"]
        puts Dir.children(installed)
      when ["which", "--toolchain"]
        puts File.join(installed, ARGV[2], "bin", ARGV[3])
      when ["component", "add"]
        File.open(ENV.fetch("INSTALL_LOG"), "a") { |f| f.puts JSON.generate(["rustup", *ARGV]) }
        abort "simulated component failure" if ENV["FAIL_COMPONENT"]
        abort "wrong component" unless ARGV[2] == "rust-src"
        name = ARGV.fetch(ARGV.index("--toolchain") + 1)
        FileUtils.mkdir_p(File.join(installed, name, "lib/rustlib/src/rust/library"))
      when ["toolchain", "install"]
        File.open(ENV.fetch("INSTALL_LOG"), "a") { |f| f.puts JSON.generate(["rustup", *ARGV]) }
        abort "wrong toolchain" unless ARGV[2] == "1.98.1"
        bin = File.join(installed, ARGV[2], "bin")
        FileUtils.mkdir_p(bin)
        %w[rustc cargo].each { |tool| FileUtils.cp(File.join(ENV.fetch("TEMPLATES"), tool), File.join(bin, tool)) }
      else abort "unexpected rustup mutation: #{ARGV.inspect}"
      end
    CODE
    log = File.join(directory, "install.log")
    environment = {"PATH" => shim, "CARGO_HOME" => File.dirname(shim), "XDG_CONFIG_HOME" => File.join(directory, "config"),
                   "RUSTUP_TOOLCHAIN" => nil, "RUSTYRB_EVCXR" => nil, "RUSTYRUBY_EVCXR" => nil, "RUBY2RUST_EVCXR" => nil,
                   "INSTALL_LOG" => log, "INSTALLED" => installed, "DEFAULT_RUST" => default, "TEMPLATES" => templates,
                   "BACKEND_TEMPLATE" => File.join(templates, "evcxr")}
    run = lambda do |arguments = [], extra = {}, success: true, contains: nil|
      out, err, status = Open3.capture3(environment.merge(extra), RUBY, File.join(checkout, "bin/rustyrb"), "setup", *arguments, chdir: directory)
      raise "#{name}: unexpected status #{status.exitstatus}: #{out}#{err}" unless status.success? == success
      raise "#{name}: missing #{contains}: #{out}#{err}" if contains && !(out + err).include?(contains)
      out + err
    end
    block.call(directory, shim, installed, log, run)
    puts "PASS #{name}"
  end

  scenario.call("consent-and-repeat") do |dir, shim, installed, log, run|
    run.call([], {}, success: false, contains: "REPL setup needs permission")
    raise "unattended setup installed tools" if File.exist?(log)
    run.call(["--no-repl"], {}, contains: "Ready: compile")
    raise "compile-only setup installed REPL tools" if File.exist?(log)
    run.call(["--yes"], {}, contains: "Ready: start the REPL")
    events = File.read(log)
    raise "missing isolated install" unless events.include?("--root") && events.include?("cargo/rustyruby/evcxr-0.23.0")
    run.call([], {}, contains: "Ready: start the REPL")
    raise "repeat setup installed again" unless File.read(log) == events
  end
  scenario.call("old-default", default: "1.94.0") do |dir, shim, installed, log, run|
    run.call(["--yes"], {}, contains: "Ready: start the REPL")
    raise "default replaced" if File.read(log).include?('"default"')
    preference = JSON.parse(File.read(File.join(dir, "config/rustyruby/toolchain.json")))
    raise "tested selection not remembered" unless preference["toolchain"] == "1.98.1"
  end
  scenario.call("explicit-old", default: "1.94.0") do |dir, shim, installed, log, run|
    run.call(["--yes"], {"RUSTUP_TOOLCHAIN" => "1.94.0"}, success: false, contains: "Selected Rust toolchain")
    run.call(["--yes"], {"DIRECTORY_OVERRIDE" => "1"}, success: false, contains: "Selected Rust toolchain")
    raise "explicit toolchain replaced" if File.exist?(log)
  end
  scenario.call("explicit-compatible") do |dir, shim, installed, log, run|
    run.call(["--yes"], {"RUSTUP_TOOLCHAIN" => "1.98.1"}, contains: "Ready: start the REPL")
    raise "explicit selection changed" if File.exist?(File.join(dir, "config/rustyruby/toolchain.json"))
  end
  scenario.call("existing-backend") do |dir, shim, installed, log, run|
    FileUtils.cp(File.join(templates, "evcxr"), File.join(shim, "evcxr"))
    run.call(["--yes"], {}, contains: "Ready: start the REPL")
    raise "existing backend replaced" if File.read(log).include?('"cargo"')
  end
  scenario.call("incompatible-backend") do |dir, shim, installed, log, run|
    path = File.join(shim, "evcxr")
    executable(path, 'puts "evcxr 0.24.0"')
    original = File.read(path)
    run.call(["--yes"], {"RUSTYRB_EVCXR" => path}, success: false, contains: "0.23.x is required")
    raise "invalid explicit backend caused installation" if File.exist?(log)
    run.call(["--yes"], {}, contains: "Ready: start the REPL")
    raise "other Evcxr overwritten" unless File.read(path) == original
  end
  scenario.call("component-failure") do |dir, shim, installed, log, run|
    run.call(["--yes"], {"FAIL_COMPONENT" => "1"}, success: false, contains: "rustup failed")
    raise "Cargo ran after failed sources" if File.read(log).include?('"cargo"')
  end
  scenario.call("cargo-failure") do |dir, shim, installed, log, run|
    run.call(["--yes"], {"FAIL_CARGO" => "1"}, success: false, contains: "cargo failed")
    run.call(["--yes"], {}, contains: "Ready: start the REPL")
  end
  scenario.call("backend-failure") do |dir, shim, installed, log, run|
    run.call(["--yes"], {"FAIL_BACKEND" => "1"}, success: false, contains: "REPL setup failed")
  end
end
puts "REPL setup installation, consent, idempotence, override preservation, and failure checks passed."
