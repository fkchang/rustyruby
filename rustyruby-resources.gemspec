Gem::Specification.new do |s|
  s.name = "rustyruby-resources"
  s.version = ENV.fetch("RUSTYRUBY_RELEASE_VERSION", "0.1.0")
  s.summary = "Generate terminal, macOS and web apps from one RustyRuby resource"
  s.authors = ["RustyRuby contributors"]
  s.email = "fkc_email-ruby@yahoo.com"
  s.license = "MIT"
  s.homepage = "https://github.com/fkchang/rustyruby"
  s.metadata["source_code_uri"] = s.homepage
  s.required_ruby_version = ">= 3.4"
  s.require_paths = ["resources/lib"]
  s.executables = ["rustyrb-resource"]
  s.files = %w[LICENSE resources/README.md bin/rustyrb-resource examples/project_manager/resource.rb] +
    Dir["resources/lib/**/*.rb", "examples/crew_roster/{resource,resource_base,computed_field,actions,report,screen}.rb",
        "examples/gpui_roster/{gpui_generator.rb,ratcn_generator.rb,ratcn_app.rb.erb,rust-toolchain.toml}",
        "examples/ratcn_roster/gems/crew_roster_store/{crew_roster_store.gemspec,rustyruby/{features.json,roster.rb,roster.rs}}",
        "packages/rustyruby-topcoat/script/{roster_contract.rb,roster.rb.erb,roster_test.rs.erb}"]
  s.add_dependency "rustyruby", "= #{ENV.fetch('RUSTYRUBY_RELEASE_VERSION', '0.0.1')}"
  %w[gpui ratcn seaorm topcoat].each { |part| s.add_dependency "rustyruby-#{part}", "= #{s.version}" }
  s.add_dependency "csv", "= 3.3.5"
end
