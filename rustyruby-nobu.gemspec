Gem::Specification.new do |spec|
  spec.name = "rustyruby-nobu"
  spec.version = ENV.fetch("RUSTYRUBY_RELEASE_VERSION", "0.1.0")
  spec.summary = "The RustyRuby collection for learning, terminal, desktop and web development"
  spec.authors = ["RustyRuby contributors"]
  spec.email = "fkc_email-ruby@yahoo.com"
  spec.license = "MIT"
  spec.homepage = "https://github.com/fkchang/rustyruby"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.required_ruby_version = ">= 3.4"
  spec.files = %w[LICENSE docs/nobu.md]
  spec.add_dependency "rustyruby", "= #{ENV.fetch('RUSTYRUBY_RELEASE_VERSION', '0.0.1')}"
  %w[process-stream ratatui learn ratcn seaorm gpui topcoat resources].each do |part|
    spec.add_dependency "rustyruby-#{part}", "= #{spec.version}"
  end
end
