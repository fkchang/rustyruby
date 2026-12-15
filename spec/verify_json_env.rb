require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

module JsonEnvVerification
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")].freeze

  module_function

  def run
    Dir.mktmpdir("rustyruby-json-env-") do |directory|
      path = File.join(directory, "main.rb")
      source = <<~'RUBY'
        require 'json'
        def fallback
          puts "fallback evaluated"
          "default"
        end
        puts ENV.fetch("R2R_PRESENT", fallback)
        puts ENV.fetch("R2R_EMPTY", "unused")
        puts ENV.fetch("R2R_MISSING", fallback)
        puts JSON.generate({z: "line\n\"quote\"", a: "hé"})
        puts JSON.generate({"second" => 2, "first" => 1})
        names = ["Rusty", "Linus"]
        aliases = names
        puts JSON.generate(aliases.fetch(0))
        puts JSON.generate(names)
        puts JSON.generate([1, 2, 3])
        puts JSON.generate([true, false])
        puts JSON.generate([nil, nil])
        puts JSON.generate([])
        puts JSON.generate({})
        puts JSON.generate([[1, 2], [3]])
        puts JSON.generate({outer: {inner: 7}})
        lookup = {known: "yes"}
        puts JSON.generate([lookup[:known], lookup[:missing]])
        puts JSON.generate(JSON.parse('{"z":1,"a":2}'))
        puts JSON.generate(1.5)
        puts JSON.generate(nil)
      RUBY
      File.write(path, source)
      environment = {"R2R_PRESENT" => "actual", "R2R_EMPTY" => "", "R2R_MISSING" => nil}
      expected, ruby_error, ruby_status = Open3.capture3(environment, RbConfig.ruby, path)
      output, error, status = Open3.capture3(environment, *CLI, "run", path)
      raise "CRuby fixture failed: #{ruby_error}" unless ruby_status.success?
      raise "native JSON/ENV failed: #{error}" unless status.success? && error.empty?
      raise "JSON/ENV parity differs: #{expected.inspect} != #{output.inspect}" unless expected == output

      { 'ENV.fetch(1)' => "expected a String",
        'ENV.fetch("a", "b", "c")' => "String key and optional String fallback",
        'JSON.generate({1 => 2})' => "String or Symbol hash keys",
        'JSON.generate(Time.at(0))' => "does not support Time values" }.each do |input, diagnostic|
        File.write(path, "require 'json'\nputs #{input}\n")
        begin
          RustyRuby::Application.new(path).compile
          raise "accepted #{input}"
        rescue RustyRuby::Unsupported => problem
          raise "wrong diagnostic: #{problem.message}" unless problem.message.include?(diagnostic)
        end
      end
      File.write(path, "puts ENV.fetch(\"R2R_SECRET_KEY\")\n")
      _, error, status = Open3.capture3({"R2R_SECRET_KEY" => nil}, *CLI, "run", path)
      raise "missing ENV key accepted" if status.success? || !error.include?("ENV.fetch missing key") || error.include?("R2R_SECRET_KEY")
      File.write(path, "require 'json'\nputs JSON.generate(1e308 * 1e308)\n")
      _, error, status = Open3.capture3(*CLI, "run", path)
      raise "nonfinite JSON Float accepted" if status.success? || !error.include?("cannot serialize nonfinite Float")

      compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
      raise "ENV completion missing" unless compiler.completion.candidates("ENV.fe") == ["ENV.fetch"]
      cell = compiler.prepare('value = ENV.fetch("R2R_EMPTY", "fallback")' + "\n")
      raise "REPL ENV type missing" unless cell.local_types[:value] == :string && cell.rust.include?("r2r_env_fallback")
      compiler.commit(cell)
      cell = compiler.prepare('present = ENV.fetch("R2R_PRESENT")' + "\n")
      raise "REPL ENV missing-key diagnostic absent" unless cell.rust.include?("ENV.fetch missing key")
    end
    puts "CRuby JSON/ENV parity, diagnostics, and REPL compiler passed."
  end
end

JsonEnvVerification.run
