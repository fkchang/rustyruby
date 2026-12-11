Gem::Specification.new do |spec|
  spec.name = "rustyruby-seaorm"
  spec.version = "0.1.0"
  spec.summary = "Static SeaORM schema adapter for rustyruby"
  spec.authors = ["rustyruby contributors"]
  spec.required_ruby_version = ">= 3.4"
  spec.files = Dir["lib/**/*", "rustyruby/**/*", "README.md"].select { |path| File.file?(path) }
  spec.metadata["rustyruby.features"] = "rustyruby/features.json"
  spec.add_dependency "rustyruby", "= 0.0.1"
end
