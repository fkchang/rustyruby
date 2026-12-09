require "open3"
require "rbconfig"

module Koans
  RUBY = RbConfig.ruby
  COMPILER = ENV["RUBY2RUST"] ? [ENV.fetch("RUBY2RUST")] : [RUBY, File.expand_path("../bin/ruby2rust", __dir__)]

  def self.check(*command, directory: __dir__)
    out, err, status = Open3.capture3(*command, chdir: directory)
    abort "#{command.join(' ')} failed\n#{out}#{err}" unless status.success?
    out
  end

  def self.both(path, directory: __dir__, bundled: false)
    ruby = check(RUBY, *(bundled ? ["-rbundler/setup"] : []), path, directory: directory)
    native = check(*COMPILER, "test", "--format", "native", path, directory: directory)
    runs = ruby[/^(\d+) runs?\b/, 1].to_i
    passed = native[/(\d+) passed;/, 1].to_i
    abort "Test counts differ or tests skipped in #{path}\n#{ruby}#{native}" unless
      runs.positive? && runs == passed && ruby.match?(/\b0 skips?\b/)
    puts "#{path}  #{passed} passed on both runtimes"
    passed
  end

  def self.verify
    chapters = Dir.glob("test/*_test.rb", base: __dir__).sort
    abort "Missing koans" if chapters.empty?
    chapters.sum { |path| both(path) }
  end
end

if $PROGRAM_NAME == __FILE__
  total = Koans.verify
  total += Koans.both("test/report_test.rb", directory: File.expand_path("../examples/vote_report", __dir__), bundled: true)
  total += Koans.both("test/team_test.rb", directory: File.expand_path("../examples/team_strength_percentage", __dir__))
  puts "#{total} tests passed on both runtimes"
end
