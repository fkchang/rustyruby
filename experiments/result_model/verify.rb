require "open3"
require "tmpdir"
require "prism"

Dir.mktmpdir("rustyruby-result-design-") do |directory|
  binary = File.join(directory, "semantics")
  out, err, status = Open3.capture3("rustc", "--edition=2021", "--test", File.join(__dir__, "semantics.rs"), "-o", binary)
  abort "Rust proof failed to compile:\n#{out}#{err}" unless status.success?
  out, err, status = Open3.capture3(binary)
  abort "Rust proof failed:\n#{out}#{err}" unless status.success?
  puts out

  {
    "no_result_boundary" => [<<~RUST, "?"],
      fn bad() -> i64 {
          let result: Result<i64, &str> = Err("failure");
          result?
      }
      fn main() {}
    RUST
    "moved_result" => [<<~RUST, "moved value"],
      fn main() {
          let result: Result<String, std::io::Error> = Ok("owned".into());
          let value = match result { Ok(value) => value, Err(error) => error.to_string() };
          println!("{} {:?}", value, result);
      }
    RUST
    "nonclone_error" => [<<~RUST, "Clone"],
      fn main() {
          let result: Result<String, std::io::Error> = Err(std::io::Error::other("failure"));
          let _copy = result.clone();
      }
    RUST
    "nonexhaustive_match" => [<<~RUST, "non-exhaustive"],
      fn main() {
          let result: Result<i64, &str> = Ok(1);
          let _value = match result { Ok(value) => value };
      }
    RUST
  }.each do |name, (source, expected)|
    path = File.join(directory, "#{name}.rs")
    File.write(path, source)
    _, err, status = Open3.capture3("rustc", "--edition=2021", path, "-o", binary)
    abort "Expected rejection for #{name}: #{err}" if status.success? || !err.include?(expected)
    puts "Verified Rust rejection: #{name}"
  end

  syntax = File.read(File.join(__dir__, "proposed_syntax.rb.txt"))
  parsed = Prism.parse(syntax)
  abort parsed.errors.map(&:message).join("\n") unless parsed.errors.empty?
  puts "Proposed Ruby spelling parses with Prism; it is NOT compiler support."
end
