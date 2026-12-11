require "rustyruby/seaorm"
require "rustyruby/seaorm/ruby_schema"
schema = RustyRuby::SeaORM::RubySchema.load(File.join(application_root, "schema.rb"))
RustyRuby::SeaORM::Binding.new(self, schema).register
