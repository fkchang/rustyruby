module RustyRuby
  module Topcoat
    ROOT = File.expand_path("../..", __dir__)

    def self.compile(source)
      Compiler.new.compile(source)
    end
  end
end

require_relative "topcoat/compiler"
