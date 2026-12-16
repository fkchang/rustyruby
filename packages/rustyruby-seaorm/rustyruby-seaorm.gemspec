Gem::Specification.new do |spec|
  spec.name = "rustyruby-seaorm"
  spec.version = ENV.fetch("RUSTYRUBY_RELEASE_VERSION", "0.1.0")
  spec.summary = "Static SeaORM schema adapter for rustyruby"
  spec.authors = ["rustyruby contributors"]
  spec.license = "MIT"
  spec.homepage = "https://github.com/fkchang/rustyruby"
  spec.metadata["source_code_uri"] = "https://github.com/fkchang/rustyruby"
  spec.email = "fkc_email-ruby@yahoo.com"
  spec.required_ruby_version = ">= 3.4"
  spec.files = Dir["LICENSE", "lib/**/*", "rustyruby/**/*", "README.md"].select { |path| File.file?(path) }
  spec.metadata["rustyruby.features"] = "rustyruby/features.json"
  spec.add_dependency "rustyruby", "= #{ENV.fetch('RUSTYRUBY_RELEASE_VERSION', '0.0.1')}"
end
