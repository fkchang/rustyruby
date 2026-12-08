Gem::Specification.new do |spec|
  spec.name = "ruby2rust-process-stream"
  spec.version = "0.1.0"
  spec.summary = "POSIX streaming subprocess bindings for ruby2rust applications"
  spec.authors = ["ruby2rust contributors"]
  spec.required_ruby_version = ">= 3.4"
  spec.files = Dir["lib/**/*.rb", "ruby2rust/**/*", "README.md"]
  spec.metadata["ruby2rust.features"] = "ruby2rust/features.json"
end
