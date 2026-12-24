require "tmpdir"
require "fileutils"
require "open3"

root = File.expand_path("..", __dir__)
bootstrap = File.read(File.join(root, "packages/rustyruby-gpui/lib/rustyruby/desktop/bootstrap.rs"))
# Compile the actual path selector without the GPUI and SeaORM runtime.
launcher, boundary = bootstrap.partition("async fn open_store")
raise "Could not isolate launch_options from open_store" if boundary.empty?

Dir.mktmpdir("rustyruby-desktop-paths-") do |directory|
  source = File.join(directory, "paths.rs")
  binary = File.join(directory, "paths")
  File.write(source, <<~RUST)
    const APP_DATA_KEY: &str = "rename-test";
    #{launcher}
    fn main() {
        let options = launch_options().unwrap();
        println!("{}", options.path);
        assert!(!options.initialize_only);
    }
  RUST
  out, err, status = Open3.capture3("rustc", "--edition=2021", source, "-o", binary)
  raise "launcher compilation failed: #{out}#{err}" unless status.success?
  base = if RUBY_PLATFORM.include?("darwin")
    File.join(directory, "Library/Application Support")
  else
    File.join(directory, "data")
  end
  current = File.join(base, "rustyruby/rename-test/data.sqlite")
  legacy = File.join(base, "ruby2rust/rename-test/data.sqlite")
  environment = {"HOME" => directory, "XDG_DATA_HOME" => File.join(directory, "data"),
                 "RUSTYRUBY_DATABASE" => nil, "RUBY2RUST_DATABASE" => nil}
  check = lambda do |expected, overrides = {}, *arguments|
    out, err, status = Open3.capture3(environment.merge(overrides), binary, *arguments)
    raise "wrong database selection: #{out}#{err}" unless status.success? && out.strip == expected
  end
  check.call(current)
  FileUtils.mkdir_p(File.dirname(legacy))
  File.write(legacy, "existing database")
  check.call(legacy)
  FileUtils.mkdir_p(File.dirname(current))
  File.write(current, "new database")
  check.call(current)
  override = File.join(directory, "explicit.sqlite")
  check.call(legacy, {"RUBY2RUST_DATABASE" => legacy})
  check.call(override, {"RUBY2RUST_DATABASE" => legacy, "RUSTYRUBY_DATABASE" => override})
  check.call(legacy, {"RUSTYRUBY_DATABASE" => override}, "--database", legacy)
  raise "path selection created a database" if File.exist?(override)
  raise "database content changed" unless File.read(legacy) == "existing database" && File.read(current) == "new database"
end
puts "Desktop rename: new/legacy database paths and explicit override precedence passed without moving data."
