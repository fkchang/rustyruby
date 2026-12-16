Gem::Specification.new do |spec|
  spec.name = "crew_roster_store"
  spec.version = "0.1.0"
  spec.summary = "SQLite storage for the Ratcn Crew Roster example"
  spec.authors = ["rustyruby contributors"]
  spec.required_ruby_version = ">= 3.4"
  spec.files = Dir["rustyruby/**/*"]
  spec.metadata["rustyruby.features"] = "rustyruby/features.json"
  spec.add_dependency "rustyruby-seaorm", "= 0.1.0"
  spec.add_dependency "csv", "= 3.3.5"
end
