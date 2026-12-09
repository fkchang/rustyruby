Gem::Specification.new do |spec|
  spec.name = "ruby2rust-seaorm-ledger"
  spec.version = "0.1.0"
  spec.summary = "Independent ledger schema for the SeaORM adapter experiment"
  spec.authors = ["ruby2rust contributors"]
  spec.required_ruby_version = ">= 3.4"
  spec.files = Dir["ruby2rust/**/*"]
  spec.metadata["ruby2rust.features"] = "ruby2rust/features.json"
  spec.add_dependency "ruby2rust-seaorm", "= 0.1.0"
end
