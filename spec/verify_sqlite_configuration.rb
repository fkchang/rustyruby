require "tmpdir"
require "open3"
require "fileutils"

Dir.mktmpdir("rustyruby-config-") do |directory|
  parser = File.read(File.expand_path("../packages/rustyruby-seaorm/lib/rustyruby/seaorm/_configuration.rs", __dir__))
  source = <<~RUST
    #[derive(Debug)]
    pub struct Error { kind: &'static str, message: String }
    impl Error {
      fn new(kind: &'static str, message: impl Into<String>) -> Self { Self { kind, message: message.into() } }
    }
    #{parser}
    fn main() {
      match configuration() {
        Ok(config) => println!("{} {}", config.url, config.pool),
        Err(error) => fatal::<()>(error),
      }
    }
  RUST
  rust = File.join(directory, "config.rs")
  binary = File.join(directory, "config")
  config = File.join(directory, "database.yml")
  File.write(rust, source)
  output, error, status = Open3.capture3("rustc", "--edition=2021", rust, "-o", binary)
  raise "parser compile: #{output}#{error}" unless status.success?
  environment = {"DATABASE_URL" => nil, "RUSTYRUBY_DATABASE_CONFIG" => config, "RUSTYRUBY_ENV" => "development"}
  ["'db/O''Brien.sqlite3'", '"db/a"b.sqlite3"', '"db/a\\nb.sqlite3"', '"'].each do |value|
    File.write(config, "development:\n  adapter: sqlite3\n  database: #{value}\n")
    _, error, status = Open3.capture3(environment, binary)
    raise "accepted quoted syntax #{value}: #{error}" if status.success? || !error.include?("configuration") || error.include?("panicked")
  end
  File.write(config, "development:\n  adapter: sqlite3\n  database: db/contacts.sqlite # local database\n  pool: 3\n")
  output, error, status = Open3.capture3(environment, binary)
  raise "valid configuration: #{output}#{error}" unless status.success? && output == "sqlite://db/contacts.sqlite?mode=rwc 3\n"
end
puts "SQLite configuration quote rejection and scalar parsing checks passed"
