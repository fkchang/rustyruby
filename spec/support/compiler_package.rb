# frozen_string_literal: true

require "fileutils"

module CompilerPackage
  # Test the files that ship, including the current guides and bundled skills.
  def self.stage(source, destination)
    files = Dir.chdir(source) { Gem::Specification.load("rustyruby.gemspec").files }
    (files + ["rustyruby.gemspec"]).uniq.each do |name|
      target = File.join(destination, name)
      FileUtils.mkdir_p(File.dirname(target))
      FileUtils.cp(File.join(source, name), target, preserve: true)
    end
  end
end
