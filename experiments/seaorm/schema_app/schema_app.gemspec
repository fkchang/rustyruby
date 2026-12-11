Gem::Specification.new do |spec|
  spec.name = "rustyruby-seaorm-example"
  spec.version = "0.1.0"
  spec.summary = "Example typed SQLite schema for rustyruby SeaORM"
  spec.authors = ["rustyruby contributors"]
  spec.required_ruby_version = ">= 3.4"
  spec.files = Dir["rustyruby/**/*", "lib/**/*.rb"]
  spec.metadata["rustyruby.features"] = "rustyruby/features.json"
  spec.add_dependency "rustyruby-seaorm", "= 0.1.0"
end
