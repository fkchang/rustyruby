Gem::Specification.new do |spec|
  spec.name = "rustyruby-seaorm-ledger"
  spec.version = "0.1.0"
  spec.summary = "Independent ledger schema for the SeaORM adapter experiment"
  spec.authors = ["rustyruby contributors"]
  spec.required_ruby_version = ">= 3.4"
  spec.files = Dir["rustyruby/**/*"]
  spec.metadata["rustyruby.features"] = "rustyruby/features.json"
  spec.add_dependency "rustyruby-seaorm", "= 0.1.0"
end
