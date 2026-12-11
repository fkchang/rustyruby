require 'rustyruby/desktop/compiler'

schema = RustyRuby::SeaORM::RubySchema.load(File.join(application_root, 'schema.rb'))
component_root = application_root
program_entry :desktop, dependencies: RustyRuby::Desktop::DEPENDENCIES do |nodes, compiler|
  parsed = RustyRuby::Desktop::Parser.new(compiler, schema, component_root: component_root).parse(nodes)
  RustyRuby::Desktop::Generator.new(parsed, schema, 'desktop.sqlite').emit
end
