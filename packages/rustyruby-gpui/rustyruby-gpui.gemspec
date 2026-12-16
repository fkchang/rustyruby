Gem::Specification.new do |spec|
  spec.name = 'rustyruby-gpui'
  spec.version = ENV.fetch("RUSTYRUBY_RELEASE_VERSION", "0.1.0")
  spec.summary = 'Native desktop editor DSL for rustyruby and GPUI Kit'
  spec.authors = ['rustyruby contributors']
  spec.license = "MIT"
  spec.homepage = "https://github.com/fkchang/rustyruby"
  spec.metadata["source_code_uri"] = "https://github.com/fkchang/rustyruby"
  spec.email = "fkc_email-ruby@yahoo.com"
  spec.required_ruby_version = '>= 3.4'
  spec.files = Dir["LICENSE", 'lib/**/*', 'rustyruby/**/*', 'bin/*', 'docs/**/*', 'README.md'].select { |path| File.file?(path) }
  spec.executables = ['rustyrb-desktop']
  spec.metadata['rustyruby.features'] = 'rustyruby/features.json'
  spec.add_dependency 'rustyruby', "= #{ENV.fetch('RUSTYRUBY_RELEASE_VERSION', '0.0.1')}"
  spec.add_dependency 'rustyruby-seaorm', "= #{ENV.fetch('RUSTYRUBY_RELEASE_VERSION', '0.1.0')}"
  spec.add_dependency 'prism', '= 1.9.0'
end
