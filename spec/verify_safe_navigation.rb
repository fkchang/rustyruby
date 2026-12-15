require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

module SafeNavigationVerification
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")].freeze

  module_function

  def run
    Dir.mktmpdir("rustyruby-safe-nav-") do |directory|
      path = File.join(directory, "main.rb")
      source = <<~'RUBY'
        def observed(hash, key)
          puts "receiver"
          hash[key]
        end
        def argument
          puts "argument"
          "A"
        end
        names = {present: " Ada ", empty: ""}
        puts observed(names, :present)&.strip&.upcase
        puts observed(names, :missing)&.include?(argument)
        names[:missing]&.include?(argument)
        puts observed(names, :present)&.include?(argument)
        puts names[:missing]&.nil?
        puts names[:empty]&.empty?
        flags = {value: false}
        puts flags[:value]&.to_s
        numbers = {value: 7}
        puts numbers[:value]&.to_s
        puts nil&.upcase
        puts("nil receiver")&.upcase
        puts false&.to_s
        routes = {night: {door: 4}}
        puts routes[:night]&.dig(:door)&.abs || 99
        puts routes.dig(:day, :door)&.abs || 99
        puts routes[:night]&.fetch(:door, 0)
        puts routes[:other]&.fetch(:door, 0)
        class Person
          attr_reader :name
          def initialize(name)
            @name = name
          end
        end
        people = [Person.new("Linus")]
        puts people[0]&.name
        puts people[1]&.name
      RUBY
      File.write(path, source)
      expected, ruby_error, ruby_status = Open3.capture3(RbConfig.ruby, path)
      output, error, status = Open3.capture3(*CLI, "run", path)
      raise "CRuby fixture failed: #{ruby_error}" unless ruby_status.success?
      raise "native safe navigation failed: #{error}" unless status.success?
      raise "safe navigation parity differs: #{expected.inspect} != #{output.inspect}" unless output == expected

      { 'names = {x: "x"}; names[:y]&.upcase { puts "bad" }' => "safe navigation does not support blocks",
        'names = {x: "x"}; names[:y]&.replace = "bad"' => "safe navigation assignment is unsupported",
        'names = {x: "x"}; names[:y]&.unknown' => "unsupported call unknown" }.each do |input, expected_error|
        File.write(path, input + "\n")
        begin
          RustyRuby::Application.new(path).compile
          raise "accepted #{input}"
        rescue RustyRuby::Unsupported => problem
          raise "wrong diagnostic: #{problem.message}" unless problem.message.include?(expected_error)
        end
      end

      compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
      compiler.commit(compiler.prepare("names = {present: \" Ada \"}\n"))
      cell = compiler.prepare("clean = names[:present]&.strip&.upcase\n")
      raise "REPL safe chain type missing" unless cell.local_types[:clean] == [:option, :string]
      compiler.commit(cell)
      cell = compiler.prepare("missing = names[:other]&.strip\n")
      raise "REPL safe missing path absent" unless cell.rust.include?(".map(")
    end
    puts "CRuby safe-navigation parity, lazy arguments, diagnostics, and REPL compilation passed."
  end
end

SafeNavigationVerification.run
