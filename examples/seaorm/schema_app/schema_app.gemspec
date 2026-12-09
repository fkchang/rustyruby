Gem::Specification.new do |spec|
  spec.name = "ruby2rust-seaorm-example"
  spec.version = "0.1.0"
  spec.summary = "Example typed SQLite schema for ruby2rust SeaORM"
  spec.authors = ["ruby2rust contributors"]
  spec.required_ruby_version = ">= 3.4"
  spec.files = Dir["ruby2rust/**/*", "lib/**/*.rb"]
  spec.metadata["ruby2rust.features"] = "ruby2rust/features.json"
  spec.add_dependency "ruby2rust-seaorm", "= 0.1.0"
end
