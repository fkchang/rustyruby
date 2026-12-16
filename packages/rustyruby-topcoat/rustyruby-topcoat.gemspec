Gem::Specification.new do |spec|
  spec.name = "rustyruby-topcoat"
  spec.version = ENV.fetch("RUSTYRUBY_RELEASE_VERSION", "0.1.0")
  spec.summary = "Compile Ruby web applications to Topcoat and Toasty with RustyRuby"
  spec.authors = ["rustyruby contributors"]
  spec.homepage = "https://github.com/fkchang/rustyruby"
  spec.license = "MIT"
  spec.metadata["source_code_uri"] = "https://github.com/fkchang/rustyruby"
  spec.email = "fkc_email-ruby@yahoo.com"
  spec.required_ruby_version = ">= 3.4"
  spec.files = Dir["lib/**/*", "templates/*", "examples/*", "bin/*", "README.md", "LICENSE"].select { |path| File.file?(path) }
  spec.executables = ["rustyrb-topcoat"]
  spec.add_dependency "rustyruby", "= #{ENV.fetch('RUSTYRUBY_RELEASE_VERSION', '0.0.1')}"
  spec.add_dependency "prism", "= 1.9.0"
end
