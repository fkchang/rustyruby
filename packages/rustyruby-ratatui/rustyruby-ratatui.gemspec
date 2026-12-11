Gem::Specification.new do |spec|
  spec.name = "rustyruby-ratatui"
  spec.version = "0.1.0"
  spec.summary = "Ratatui bindings for rustyruby applications"
  spec.authors = ["rustyruby contributors"]
  spec.required_ruby_version = ">= 3.4"
  spec.files = Dir["lib/**/*.rb", "rustyruby/**/*", "README.md"]
  spec.metadata["rustyruby.features"] = "rustyruby/features.json"
end
