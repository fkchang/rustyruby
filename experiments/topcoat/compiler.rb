require_relative "../../packages/rustyruby-topcoat/lib/rustyruby/topcoat"

TopcoatCompiler = RustyRuby::Topcoat::Compiler
puts TopcoatCompiler.new.compile(File.read(ARGV.fetch(0))) if $PROGRAM_NAME == __FILE__
