require "open3"
require "rbconfig"
require "tmpdir"
require "fileutils"

root = File.expand_path("..", __dir__)
source = File.join(root, "spec/fixtures/programs/generic_extensions.rb")
cli = ENV.fetch("R2R_GENERIC_CLI", File.join(root, "bin/ruby2rust"))
ruby = ENV.fetch("R2R_GENERIC_RUBY", RbConfig.ruby)
environment = {"CARGO_NET_OFFLINE" => "true"}
environment["GEM_HOME"] = ENV.fetch("GEM_HOME") if ENV.key?("GEM_HOME")
environment["GEM_PATH"] = ENV.fetch("GEM_PATH") if ENV.key?("GEM_PATH")

Dir.mktmpdir("ruby2rust-generic-extensions-") do |dir|
  app = File.join(dir, "generic_extensions.rb")
  binary = File.join(dir, "generic_extensions")
  FileUtils.cp(source, app)
  output, errors, status = Open3.capture3(environment, ruby, cli, "build", app, "--out", binary, chdir: dir)
  raise "generic build failed: #{output}#{errors}" unless status.success?

  expected, errors, status = Open3.capture3(ruby, source)
  raise "CRuby source failed: #{errors}" unless status.success?
  actual, errors, status = Open3.capture3(binary)
  raise "native source failed: #{errors}" unless status.success?
  raise "CRuby/native generic output differs:\n#{expected}\n--- native ---\n#{actual}" unless actual == expected

  flag_source = File.join(root, "spec/fixtures/programs/boolean_reader.rb")
  flag_app = File.join(dir, "boolean_reader.rb")
  flag_binary = File.join(dir, "boolean_reader")
  FileUtils.cp(flag_source, flag_app)
  output, errors, status = Open3.capture3(environment, ruby, cli, "build", flag_app,
    "--out", flag_binary, chdir: dir)
  raise "boolean reader build failed: #{output}#{errors}" unless status.success?
  expected, errors, status = Open3.capture3(ruby, flag_source)
  raise "boolean reader CRuby failed: #{errors}" unless status.success?
  actual, errors, status = Open3.capture3(flag_binary)
  raise "boolean reader native failed: #{errors}" unless status.success?
  raise "boolean reader parity failed" unless actual == expected

  {
    "json_string" => ["require 'json'\nputs JSON.parse('12').to_s\n", "JSON value is not a string"],
    "index_bounds" => ["require \"json\"\nitems = [\"a\"]\nindex = 1\nputs items.fetch(index)\n", "array index outside checked bounds"],
    "negative_index" => ["require \"json\"\nitems = [\"a\"]\nindex = -1\nputs items.fetch(index)\n", "negative array index"]
  }.each do |name, (program, diagnostic)|
    path = File.join(dir, "#{name}.rb")
    result = File.join(dir, name)
    File.write(path, program)
    output, errors, status = Open3.capture3(environment, ruby, cli, "build", path, "--out", result, chdir: dir)
    raise "#{name} build failed: #{output}#{errors}" unless status.success?
    output, errors, status = Open3.capture3(result)
    raise "#{name} did not fail with #{diagnostic}: #{output}#{errors}" if status.success? ||
      !(output + errors).include?(diagnostic)
  end
end

puts "Generic JSON, String, array, boolean-reader, format, and clock parity passed; checked failures stayed visible."
