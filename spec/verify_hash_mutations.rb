require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

module HashMutationChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)].freeze

  SOURCE = <<~'RUBY'
    def show(value)
      p value
      value
    end

    counts = {a: 1, b: 2}
    alias_counts = counts
    returned = counts.merge!({b: show(3), c: 4}, {a: show(8), d: 5}) do |key, old, incoming|
      p key
      old + incoming
    end
    p returned.store(:b, 13)
    p alias_counts.keys
    p alias_counts.values
    p counts.update(a: 12, e: 6).values
    p counts.merge!.keys
    p returned.delete(:a)
    p counts.delete(:missing)
    counts.merge!(counts) { |key, old, incoming| counts.delete(key); old + incoming }
    p alias_counts.keys

    readings = {old: false, unknown: nil}
    p readings.store(:new, nil)
    p readings.update(old: nil, unknown: true).values
    p readings.delete(:old) { |key| p key; true }
    p readings.delete(:missing) { |key| p key; false }
    p readings.fetch(:new) { |key| p key; true }
    p readings.fetch(:lost) { |key| p key; nil }
    p readings.fetch(:lost) { readings.store(:found, true) }
    p readings.fetch(:found, readings.store(:found, false))
    p readings.fetch(:missing, nil)
    p readings.keys
    p readings.values
    p readings.replace(found: true).values
    p readings.replace(found: nil).values

    defaults = Hash.new(19)
    defaults.store(:a, 7)
    p defaults.delete(:not_here)
    p defaults.fetch(:not_here) { 12 }
    p defaults.clear[:missing]
    other = Hash.new(31)
    other.store(:b, 4)
    p defaults.replace(other).keys
    p defaults[:missing]
    other.clear
    p defaults.values
    p defaults.replace(defaults).keys

    crew = {driver: {hours: 5}}
    new_driver = {hours: 8}
    merged = crew.merge!(driver: new_driver)
    merged.fetch(:driver).store(:hours, 9)
    p new_driver.values
    from_delete = merged.delete(:driver) { new_driver }
    from_delete.store(:hours, 10)
    p new_driver.values
    cleared = crew.clear
    replaced = cleared.replace(driver: new_driver)
    replaced.fetch(:driver).store(:hours, 11)
    p crew.fetch(:driver).values

    current = {a: 1, b: 2, c: 3, d: 4}
    alias_current = current
    current.each do |key, value|
      p key
      p value
      alias_current.delete(:a)
      alias_current.delete(:c)
      alias_current.update(d: 9)
    end
    current.store(:a, 8)
    p current.keys
    p current.values
    kept = current.delete_if { |key, value| p key; value.even? }
    kept.store(:g, 15)
    p(current.keep_if { |key, value| value > 10 }.keys)
    p(current.keep_if { |key| key == :g }.keys)
    p(current.keep_if { 0 }.values)
    p(current.delete_if { nil }.keys)
    p current.values
    current.each do |key, value|
      p key
      p value
      alias_current.clear
    end
    p current.empty?
    p current.store(:z, 25)
    p current.keys
    p current.values
  RUBY

  def self.verify
    Dir.mktmpdir("hash-mutations-") do |directory|
      path = File.join(directory, "main.rb")
      File.write(path, SOURCE)
      expected, ruby_error, ruby_status = Open3.capture3(RbConfig.ruby, path)
      raise ruby_error unless ruby_status.success?
      actual, native_error, native_status = Open3.capture3(*CLI, "run", path)
      raise native_error unless native_status.success?
      raise "CRuby #{expected.inspect} vs native #{actual.inspect}" unless actual == expected

      {
        "hash.each { |key, value| hash.merge!(b: 2) }" => ["can't add a new key", "cannot add a new key"],
        "hash.each { |key, value| hash.replace(b: 2) }" => ["can't replace hash", "cannot replace hash"]
      }.each do |body, (ruby_message, native_message)|
        File.write(path, "hash = {a: 1}\n#{body}\n")
        _, ruby_error, ruby_status = Open3.capture3(RbConfig.ruby, path)
        _, native_error, native_status = Open3.capture3(*CLI, "run", path)
        raise "CRuby accepted #{body}: #{ruby_error}" if ruby_status.success? || !ruby_error.include?(ruby_message)
        raise "native accepted #{body}: #{native_error}" if native_status.success? || !native_error.include?(native_message)
      end

      compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
      compiler.commit(compiler.prepare("counts = {shifts: 4}"))
      compiler.commit(compiler.prepare("updated = counts.update(shifts: 5)"))
      cell = compiler.prepare("updated.clear.store(:shifts, 7)")
      raise "wrong store result type" unless cell.local_types[cell.result_name] == :int
      cell = compiler.prepare("counts.delete(:shifts)")
      raise "wrong delete result type" unless cell.local_types[cell.result_name] == [:option, :int]
      compiler.commit(compiler.prepare("crew = {driver: {hours: 5}}"))
      cell = compiler.prepare("crew.merge!(driver: {hours: 10}).fetch(:driver).store(:hours, 11)")
      raise "wrong nested store result type" unless cell.local_types[cell.result_name] == :int
      {
        'counts.merge!(shifts: "wrong")' => "merge value",
        'counts.store(:shifts, "wrong")' => "hash value",
        'counts.delete("shifts")' => "hash key",
        'counts.replace(1)' => "expects a Hash",
        'counts.replace({"shifts" => 1})' => "replacement Hash",
        'counts.replace(Hash.new(42))' => "matching Hash default types",
        'counts.delete_if' => "requires a block"
      }.each do |input, message|
        begin
          compiler.prepare(input)
          raise "accepted #{input}"
        rescue RustyRuby::Unsupported => error
          raise unless error.message.include?(message)
        end
      end
    end
    puts "Hash mutation parity, iteration guards, and REPL compiler checks passed."
  end

  def self.verify_repl(engine)
    input = <<~'RUBY'
      counts = {shifts: 4}
      updated = counts.update(shifts: 5)
      updated.clear.store(:shifts, 7)
      counts
      crew = {driver: {hours: 5}}
      nested = crew.merge!(driver: {hours: 10})
      nested.fetch(:driver).store(:hours, 11)
      crew
      counts.delete(:missing) { |key| 12 }
      counts
      \quit
    RUBY
    expected = <<~OUTPUT
      => {:shifts => 4}
      => {:shifts => 5}
      => 7
      => {:shifts => 7}
      => {:driver => {:hours => 5}}
      => {:driver => {:hours => 10}}
      => 11
      => {:driver => {:hours => 11}}
      => 12
      => {:shifts => 7}
    OUTPUT
    output, errors, status = Open3.capture3(*CLI, "repl", "--evcxr", engine, stdin_data: input)
    unexpected = errors.lines.reject { |line| line.start_with?("Starting Ruby/Evcxr.") }
    raise "live Hash mutations failed:\n#{output}\n#{errors}" unless status.success? && output == expected && unexpected.empty?
    puts "Live REPL verified returned Hash aliases, nested writes, and delete fallback."
  end
end

HashMutationChecks.verify
HashMutationChecks.verify_repl(ENV["RUSTYRUBY_EVCXR"]) if ENV["RUSTYRUBY_EVCXR"]
