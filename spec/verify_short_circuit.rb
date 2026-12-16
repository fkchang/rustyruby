require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

module ShortCircuitChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
  SOURCE = <<~'APP'
    def announce(label)
      puts label
      label
    end
    def table(values)
      puts "receiver"
      values
    end
    def key
      puts "key"
      :role
    end
    def normalize(value)
      value && value.strip
    end
    def label_for(value)
      value ||= "Unassigned"
      value.strip.upcase
    end
    role ||= announce("Engineer")
    role ||= announce("skip")
    role &&= role.upcase
    p role
    label = nil
    label ||= "Grace"
    p label
    flags = {active: false, hired: true}
    ready = false
    p (ready &&= true)
    p (ready ||= true)
    p (ready &&= false)
    p ready && "on" || "off"
    p (false && announce("skipped")) || "off"
    p (true && announce("on")) || "off"
    p flags[:active] && true
    p flags[:missing] && false
    p flags[:hired] && true
    p flags[:missing] || flags[:active]
    p flags[:active] ||= true
    p flags[:hired] &&= false
    p flags[:unknown] &&= true
    p flags.key?(:unknown)
    p flags.values
    crew = {name: " Grace ", empty: ""}
    p table(crew)[key] ||= announce("Captain")
    p table(crew)[key] ||= announce("skipped")
    p table(crew)[key] &&= announce("Pilot")
    p crew.values
    p crew[:empty] ||= announce("skipped")
    p crew[:missing] &&= announce("skipped")
    p crew.key?(:missing)
    p normalize(crew[:name])
    p normalize(crew[:missing])
    p label_for(crew[:name])
    p label_for(crew[:missing])
    p crew[:name]
    p crew[:missing]
    name = crew[:name]
    name &&= name.strip
    p name && name.length
    puts "ready" if name && name.length > 1
    puts name.upcase if name && name.length > 1
    p name != nil && name.length > 1
    p name.nil? || name.empty?
    puts name.downcase unless name.nil? || name.empty?
    name && puts(name.upcase)
    absent = crew[:missing]
    absent && puts("skipped")
    absent || puts("absent")
    absent ||= announce("nobody")
    puts absent.upcase
    p 0 || announce("skipped")
    p "" && announce("empty present")
    p false || announce("literal")
    p nil && announce("skipped")
    unset &&= announce("skipped")
    p unset
    tags ||= ["a"]
    other = tags
    tags ||= ["b"]
    other << "c"
    p tags
    totals = {}
    totals[:hours] ||= 0
    totals[:hours] += 3
    p totals[:hours]
    scores = Hash.new(0)
    scores[:a] = 4
    p scores[:missing] ||= 9
    p scores.key?(:missing)
    p scores[:missing] &&= 6
    p scores[:missing]
    values = {one: 1, unset: nil, zero: 0}
    p values[:one] &&= 3
    p values[:unset] ||= 4
    p values[:zero] ||= 5
    p values.values
    attempts = 0
    enabled = true
    enabled && (attempts += 1)
    enabled || (attempts += 2)
    p attempts
  APP

  def self.verify
    Dir.mktmpdir("logical-") do |dir|
      path = File.join(dir, "main.rb")
      File.write(path, SOURCE)
      expected, errors, status = Open3.capture3(RbConfig.ruby, path)
      raise errors unless status.success?
      actual, errors, status = Open3.capture3(*CLI, "run", path)
      raise errors unless status.success?
      raise "expected #{expected.inspect}, got #{actual.inspect}" unless actual == expected
      compiler = RustyRuby::ReplCompiler.new(File.join(dir, "repl.rb"))
      ['crew = {name: "Ada"}', 'title = crew[:role]', 'title ||= "Captain"', 'title &&= title.upcase',
       'crew[:role] ||= title', 'crew[:role] &&= "Pilot"', 'badge ||= "Crew"'].each do |source|
        compiler.commit(compiler.prepare(source))
      end
      raise "missing completion" unless compiler.completion.candidates("badge.up") == ["badge.upcase"]
      ['crew[:name] ||= 1', 'crew[1] &&= "Joe"', 'title &&= 2', '_ ||= 2'].each do |source|
        begin
          compiler.prepare(source)
          raise "accepted #{source}"
        rescue RustyRuby::Unsupported
        end
      end
    end
    puts "Short-circuit operators matched CRuby for lazy evaluation, optional values, locals and hash updates. REPL checks passed."
  end
end

ShortCircuitChecks.verify
