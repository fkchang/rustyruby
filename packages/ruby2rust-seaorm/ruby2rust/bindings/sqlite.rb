require "ruby2rust/seaorm"
require "ruby2rust/seaorm/ruby_schema"
schema = Ruby2Rust::SeaORM::RubySchema.load(File.join(application_root, "schema.rb"))
Ruby2Rust::SeaORM::Binding.new(self, schema).register
