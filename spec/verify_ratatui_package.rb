require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"

source = File.expand_path("..", __dir__)
root = ENV["R2R_PACKAGE_WORK"] || Dir.mktmpdir("rustyruby-ratatui-package-")
compiler = File.join(root, "compiler")
wrapper = File.join(root, "wrapper")
app = File.join(root, "app")
gems = File.join(root, "gems")
artifacts = File.join(root, "artifacts")
frames = File.join(root, "frames")
[compiler, wrapper, app, gems, artifacts, frames].each { |path| FileUtils.mkdir_p(path) }

Dir.chdir(source) do
  files = Gem::Specification.load("rustyruby.gemspec").files + ["rustyruby.gemspec"]
  files.each do |path|
    FileUtils.mkdir_p(File.join(compiler, File.dirname(path)))
    FileUtils.cp(path, File.join(compiler, path))
  end
end
FileUtils.cp_r(File.join(source, "packages/rustyruby-ratatui/."), wrapper)

ruby = RbConfig.ruby
gem_command = File.join(File.dirname(ruby), "gem")
run = lambda do |directory, environment, *command|
  output, error, status = Open3.capture3(environment, *command, chdir: directory)
  raise "#{command.join(' ')} failed (#{status.exitstatus}):\n#{output}#{error}" unless status.success?
  puts "#{command.join(' ')} => #{status.exitstatus}"
end
compiler_gem = File.join(artifacts, "rustyruby-0.0.1.gem")
wrapper_gem = File.join(artifacts, "rustyruby-ratatui-0.1.0.gem")
run.call(compiler, {}, ruby, gem_command, "build", "rustyruby.gemspec", "--output", compiler_gem)
run.call(wrapper, {}, ruby, gem_command, "build", "rustyruby-ratatui.gemspec", "--output", wrapper_gem)

environment = {"GEM_HOME" => gems, "GEM_PATH" => gems, "RUBYLIB" => nil,
               "RUBYOPT" => nil, "BUNDLE_GEMFILE" => nil}
installer = <<~'CODE'
  require "rubygems/installer"
  ARGV.each do |path|
    Gem::Installer.at(path, install_dir: ENV.fetch("GEM_HOME"),
      bin_dir: File.join(ENV.fetch("GEM_HOME"), "bin"),
      wrappers: true, ignore_dependencies: true).install
  end
CODE
# The multi-file counter uses the optional inline RBS parser.
dependencies = %w[io-console reline logger tsort prism rbs].map { |name| Gem::Specification.find_by_name(name).cache_file }
run.call(root, environment, ruby, "-e", installer, *dependencies, compiler_gem, wrapper_gem)

Dir.glob(File.join(source, "examples/tutorials/**/*.rb")).each do |path|
  relative = path.delete_prefix(File.join(source, "examples/tutorials/"))
  target = File.join(app, "examples/tutorials", relative)
  FileUtils.mkdir_p(File.dirname(target))
  FileUtils.cp(path, target)
end
%w[Gemfile Gemfile.lock].each do |name|
  FileUtils.cp(File.join(source, "examples/tutorials", name), File.join(app, "examples/tutorials", name))
end

cli = File.join(gems, "bin/rustyrb")
test_env = environment.merge("R2R_TUTORIAL_ROOT" => app,
  "R2R_TUTORIAL_CLI" => cli, "R2R_TUTORIAL_FRAMES_DIR" => frames,
  "R2R_TUTORIAL_ONLY" => nil)
test_env["CARGO_NET_OFFLINE"] = ENV["CARGO_NET_OFFLINE"] if ENV.key?("CARGO_NET_OFFLINE")
output, error, status = Open3.capture3(test_env, ruby, "spec/verify_ratatui_tutorials.rb", chdir: source)
File.write(File.join(root, "verification.log"), output + error)
puts output
raise "installed tutorial PTY verification failed (#{status.exitstatus}): #{error}" unless status.success?
puts "Clean install, PTY app, and rendered frames: #{root}"
