Gem::Specification.new do |spec|
  spec.name = "rustyruby-ratcn"
  spec.version = "0.1.0"
  spec.summary = "Ratcn terminal panel bindings for RustyRuby"
  spec.authors = ["rustyruby contributors"]
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.4"
  spec.files = Dir["lib/**/*.rb", "rustyruby/**/*", "README.md"]
  spec.metadata["rustyruby.features"] = "rustyruby/features.json"
  spec.add_dependency "rustyruby", "= 0.0.1"
  spec.add_dependency "prism", "= 1.9.0"
end
