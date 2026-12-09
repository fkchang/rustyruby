require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

module InstalledWorkflowChecks
  ROOT = File.expand_path("..", __dir__)
  RUBY = RbConfig.ruby

  def self.run(environment, directory, *command, input: "")
    out, err, status = Open3.capture3(environment, [command.first, command.first], *command.drop(1), chdir: directory, stdin_data: input)
    raise "#{command.inspect}\n#{out}#{err}" unless status.success?
    out + err
  end

  def self.includes(output, *texts)
    texts.each { |text| raise "missing #{text.inspect}\n#{output}" unless output.include?(text) }
  end

  def self.verify
    Dir.mktmpdir("ruby2rust-installed-") do |directory|
      directory = File.realpath(directory)
      gems = File.join(directory, "gems")
      artifact = File.join(directory, "ruby2rust.gem")
      gem_command = File.join(File.dirname(RUBY), "gem")
      run({}, ROOT, RUBY, gem_command, "build", "ruby2rust.gemspec", "--output", artifact)
      environment = {"GEM_HOME" => gems, "GEM_PATH" => gems, "RUBYLIB" => nil, "RUBYOPT" => nil,
                     "BUNDLE_GEMFILE" => nil, "PATH" => "#{File.dirname(RUBY)}:#{ENV.fetch('PATH')}"}
      installation = run(environment, directory, RUBY, gem_command, "install", "--local", artifact,
                         "--install-dir", gems, "--bindir", File.join(gems, "bin"), "--no-document")
      includes(installation, "ruby2rust setup")
      cli = File.join(gems, "bin/ruby2rust")
      includes(run(environment, directory, cli, "doctor"), "Passed: native program and spec")
      includes(run(environment, directory, cli, "setup"), "Ready: compile, run, and test")
      if (engine = ENV["RUBY2RUST_EVCXR"])
        output = run(environment, directory, cli, "repl", "--evcxr", engine,
                     input: "count = 1\nputs \"ONCE\"\ncount += 1\nputs count\n:quit\n")
        includes(output, "ONCE\n2\n")
        raise "installed REPL replayed output" unless output.scan(/^ONCE$/).length == 1
        puts "Installed gem: optional Evcxr frontend retained state without replay."
      end
      app = File.join(directory, "application")
      FileUtils.cp_r(File.join(ROOT, "experiments/debug_workflow"), app)
      spec_app = File.join(directory, "specs")
      FileUtils.cp_r(File.join(ROOT, "experiments/spec_workflow"), spec_app)
      includes(run(environment, app, cli, "run", "main.rb"), "30")
      includes(run(environment, spec_app, cli, "test", "test"), "3 examples, 0 failures")
      includes(run(environment, spec_app, cli, "test", "--plugin", "binding.rb", "native"), "2 examples, 0 failures")

      debug = File.join(app, "debug")
      run(environment, app, cli, "debug-build", "main.rb", "--out", debug)
      manifest = JSON.parse(File.read(File.join(debug, "source-map.json")))
      source = manifest.fetch("generated_source")
      generated_line = manifest.fetch("locations").find { |_, (file, line)| file == File.join(app, "rules.rb") && line == 7 }.first
      raw = run(environment, app, "lldb", "--batch", manifest.fetch("executable"),
                "-o", "breakpoint set --file rules.rb --line 7",
                "-o", "breakpoint set --file #{source.inspect} --line #{generated_line}",
                "-o", "run", "-o", "frame variable v_score", "-o", "continue")
      includes(raw, "no locations", "program.rs:", "v_score = 12")
      mapped = run(environment, app, "lldb", "--batch", "-s", File.join(debug, "debug.lldb"),
                   "-o", "rb-break rules.rb:7", "-o", "rb-run", "-o", "rb-locals score", "-o", "rb-continue")
      includes(mapped, "Ruby #{app}/rules.rb:7", "score = 12", "Process exited: 0")
      puts "Installed gem: standalone program, default specs, and hand-written Rust crate tests passed outside checkout."
      puts "Plain LLDB: Rust source breakpoint and native local passed; raw Ruby breakpoint unresolved as expected."
      puts "Bundled adapter: original Ruby breakpoint and scalar local passed."
    end
  end
end

InstalledWorkflowChecks.verify
