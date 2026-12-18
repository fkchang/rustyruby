# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require "open3"
require "rbconfig"
require "json"

ROOT = File.expand_path("..", __dir__)
CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")]
RAKE = [RbConfig.ruby, "-I#{ROOT}/lib", "-S", "rake"]

def run(*args, success: true)
  output, status = Open3.capture2e(*args)
  raise "#{args.inspect}: #{output}" unless status.success? == success
  output
end

Dir.mktmpdir("rustyruby-pr-test-") do |root|
  Dir.chdir(root) do
    ENV.update("GIT_CONFIG_GLOBAL" => File.join(root, "gitconfig"), "GIT_CONFIG_NOSYSTEM" => "1",
      "GIT_ALLOW_PROTOCOL" => "file", "GH_PROMPT_DISABLED" => "1", "XDG_CACHE_HOME" => File.join(root, "cache"))
    run("git", "config", "--global", "user.name", "Test")
    run("git", "config", "--global", "user.email", "ruby@example.test")
    run("git", "init", "--bare", "-b", "main", "remote")
    run("git", "init", "-b", "main", "source")
    run("git", "-C", "source", "commit", "--allow-empty", "-m", "Initial")
    run("git", "-C", "source", "push", File.join(root, "remote"), "main")
    run("git", "config", "--global", "url.#{root}/remote.insteadOf", "https://github.com/contributor/rustyruby.git")

    ENV["TEST_ROOT"] = root
    ENV["PATH"] = "#{root}#{File::PATH_SEPARATOR}#{ENV.fetch('PATH')}"
    File.write("gh", "#!#{RbConfig.ruby}\n" + <<~'FAKE')
      require "json"
      root = ENV.fetch("TEST_ROOT")
      File.open(File.join(root, "calls"), "a") { |file| file.puts JSON.generate(ARGV) }
      case ARGV.first(2)
      when ["repo", "clone"]
        exec("git", "clone", File.join(root, "remote"), ARGV.fetch(3))
      when ["api", "user"] then puts "contributor"
      when ["repo", "fork"] then exit 0
      when ["api", "repos/contributor/rustyruby"] then puts "fkchang/rustyruby"
      when ["pr", "create"] then puts "local draft created"
      else abort ARGV.inspect
      end
    FAKE
    File.chmod(0755, "gh")
    Dir.mkdir("my app")
    Dir.chdir("my app") do
      run("git", "init")
      File.write("private.txt", "stay local")
      run("git", "add", "private.txt")
      File.write("Rakefile", "require 'rustyruby/tasks'\n")
      run(*RAKE, "new:gpui_kit_component[status_badge]", "KIND=display")
      raise unless File.file?("components/status_badge/component.rs")
      run(*CLI, "new-gpui-kit-component", "custom_field")
      raise unless File.file?("components/custom_field/test.rs")
      run(*RAKE, "new:ruby_feature[integer_abs2]")
      path = "rustyrb_features/integer_abs2"
      File.write("#{path}/binding.rb", <<~'BINDING')
        expression(:abs2, receiver: :int, returns: :int) do |n|
          %Q{(#{n}).checked_pow(2).expect("abs2 overflow")}
        end
      BINDING
      File.write("#{path}/example.rb", "puts (-7).abs2\nputs 0.abs2\nputs 42.abs2\n")
      File.write("#{path}/private.txt", "also private")
      original = run("git", "status", "--porcelain")
      raise unless run(*RAKE, "makepr[#{path}]").include?("Local preview")
      run(*CLI, "makepr", path, "--publish", success: false)
      run(*CLI, "makepr", path, "--pub", success: false)
      command = [*CLI, "makepr", path, "--publish", "--summary", "Test abs2 on small integers"]
      binding = File.read("#{path}/binding.rb")
      File.write("#{path}/binding.rb", binding.sub("pow(2)", "pow(3)"))
      raise unless run(*command, success: false).include?("differs from CRuby")
      raise "Premature GitHub access" if File.exist?("../calls")
      File.write("#{path}/binding.rb", binding)
      raise unless run(*command).include?("local draft created")
      raise unless run("git", "status", "--porcelain") == original
      request = JSON.parse(File.readlines("../calls").last)
      raise unless request.include?("--draft") && request.include?("fkchang/rustyruby") && request.include?("main")
      branch = request.fetch(request.index("--head") + 1).delete_prefix("contributor:")
      files = run("git", "--git-dir=../remote", "ls-tree", "-r", "--name-only", branch).lines.map(&:chomp)
      manifest = JSON.parse(File.read("#{path}/component.json"))
      expected = manifest["files"].map { |name| "lib/rustyruby/features/integer_abs2/#{name}" }
      raise files.inspect unless files.sort == expected.sort
      expected.each do |file|
        raise file unless run("git", "--git-dir=../remote", "show", "#{branch}:#{file}") == File.read("#{path}/#{File.basename(file)}")
      end
    end
  end
end
puts "Verified CLI and Rake, native parity gate, isolated fork push and draft PR request."
