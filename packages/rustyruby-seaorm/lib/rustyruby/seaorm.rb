require "json"
require_relative "seaorm/schema"
require_relative "seaorm/runtime"
require_relative "seaorm/binding"

module RustyRuby
  module SeaORM
    def self.register(registry, schema_path)
      schema = Schema.new(JSON.parse(File.read(schema_path)))
      Binding.new(registry, schema).register
    end
  end
end
