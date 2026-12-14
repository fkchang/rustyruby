require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

module MethodArgumentVerification
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")].freeze

  module_function

  def parity(path, source)
    File.write(path, source)
    ruby_out, ruby_err, ruby_status = Open3.capture3(RbConfig.ruby, path)
    native_out, native_err, native_status = Open3.capture3(*CLI, "run", path)
    raise "CRuby fixture failed: #{ruby_err}" unless ruby_status.success?
    raise "native argument binding failed: #{native_err}" unless native_status.success?
    raise "argument order or result differs: #{ruby_out.inspect} != #{native_out.inspect}" unless ruby_out == native_out
  end

  def rejects(path, source, expected)
    File.write(path, source)
    RustyRuby::Application.new(path).compile
    raise "accepted unsupported arguments: #{source}"
  rescue RustyRuby::Unsupported => error
    raise "wrong diagnostic: #{error.message}" unless error.message.include?(expected) && error.message.include?("#{path}:")
  end

  def run
    Dir.mktmpdir("rustyruby-parameters-") do |directory|
      path = File.join(directory, "arguments.rb")
      parity(path, <<~'RUBY')
        def name_value
          puts "name"
          "Ada"
        end
        def active_value
          puts "active"
          false
        end
        def vault_value
          puts "vault"
          9
        end
        def badge(name, role = "Crew", vault:, active: true)
          "#{name} / #{role} / #{vault} / #{active}"
        end
        def greet(name = "Rusty")
          "Hello, #{name}"
        end
        puts badge(name_value, active: active_value, vault: vault_value)
        puts badge("Linus", "Scout", vault: 7)
        puts greet
        puts greet("Danny")
        names = ["Linus"]
        aliases = names
        puts greet(aliases.fetch(0))
        puts badge(names.fetch(0), active: false, vault: 5)
        class Person
          def initialize(name, role = "Crew", active: true)
            @name = name
            @role = role
            @active = active
          end
          def label(prefix = "Member", active: true)
            "#{prefix}: #{@name} / #{@role} / #{@active} / #{active}"
          end
        end
        guest = Person.new(aliases.fetch(0), active: false)
        puts guest.label(names.fetch(0))
        person = Person.new("Ada")
        puts person.label
        puts person.label("Scout", active: false)
      RUBY

      rejects(path, "def f(vault:)\n  vault\nend\nf\n", "missing required keyword vault")
      rejects(path, "def f(vault:)\n  vault\nend\nf(vault: 1, extra: 2)\n", "unknown keyword extra")
      rejects(path, "def f(vault:)\n  vault\nend\nf(vault: 1, vault: 2)\n", "duplicate keyword vault")
      rejects(path, "def f(name, role = \"Crew\")\n  name\nend\nf\n", "wrong number of positional arguments")
      rejects(path, "def f(name = expensive())\n  name\nend\nf\n", "default values must be scalar literals")
      rejects(path, "def f(vault:)\n  vault\nend\nopts = {vault: 1}\nf(**opts)\n", "keyword splats")
      rejects(path, "def f(name = \"Crew\")\n  name\nend\nf(1)\nf\n", "Expected Integer for argument name")

      repl = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
      definition = repl.prepare("def greet(name = \"Rusty\", excited: false)\n  excited ? name + \"!\" : name\nend\n")
      repl.commit(definition)
      cell = repl.prepare("greet(excited: true)\n")
      raise "REPL did not bind optional and keyword arguments" unless cell.rust.include?("rule_greet") && cell.rust.include?("r2r_argument")
    end
    puts "CRuby parity, argument diagnostics, and REPL compilation passed."
  end
end

MethodArgumentVerification.run
