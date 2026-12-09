Gem::Specification.new do |spec|
  spec.name = "ruby2rust-seaorm"
  spec.version = "0.1.0"
  spec.summary = "Static SeaORM schema adapter for ruby2rust"
  spec.authors = ["ruby2rust contributors"]
  spec.required_ruby_version = ">= 3.4"
  spec.files = Dir["lib/**/*", "ruby2rust/**/*", "README.md"].select { |path| File.file?(path) }
  spec.metadata["ruby2rust.features"] = "ruby2rust/features.json"
  spec.add_dependency "ruby2rust", "= 0.0.1"
end
