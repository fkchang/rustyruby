Gem::Specification.new do |spec|
  spec.name = "rustyruby-learn"
  spec.version = ENV.fetch("RUSTYRUBY_RELEASE_VERSION", "0.1.0")
  spec.summary = "Editable native RustyRuby examples for terminal and desktop"
  spec.authors = ["rustyruby contributors"]
  spec.license = "MIT"
  spec.homepage = "https://github.com/fkchang/rustyruby"
  spec.metadata["source_code_uri"] = "https://github.com/fkchang/rustyruby"
  spec.email = "fkc_email-ruby@yahoo.com"
  spec.required_ruby_version = ">= 3.4"
  spec.files = Dir["core.rb", "CONTRACT.md", "LICENSE", "README.md", "rustyruby-learn.gemspec", "examples/**/*.rb",
    "rustyruby/**/*", "ui/**/*"].select { |path| File.file?(path) }
  spec.add_dependency "rustyruby", "= #{ENV.fetch('RUSTYRUBY_RELEASE_VERSION', '0.0.1')}"
  spec.add_dependency "rustyruby-process-stream", "= #{ENV.fetch('RUSTYRUBY_RELEASE_VERSION', '0.1.0')}"
  spec.add_dependency "rustyruby-ratatui", "= #{ENV.fetch('RUSTYRUBY_RELEASE_VERSION', '0.1.0')}"
  spec.add_dependency "rustyruby-gpui", "= #{ENV.fetch('RUSTYRUBY_RELEASE_VERSION', '0.1.0')}"
end
