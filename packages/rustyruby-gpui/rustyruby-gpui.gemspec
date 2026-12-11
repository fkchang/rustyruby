Gem::Specification.new do |spec|
  spec.name = 'rustyruby-gpui'
  spec.version = '0.1.0'
  spec.summary = 'Native desktop editor DSL for rustyruby and GPUI Kit'
  spec.authors = ['rustyruby contributors']
  spec.required_ruby_version = '>= 3.4'
  spec.files = Dir['lib/**/*', 'rustyruby/**/*', 'bin/*', 'docs/**/*', 'README.md'].select { |path| File.file?(path) }
  spec.executables = ['rustyrb-desktop']
  spec.metadata['rustyruby.features'] = 'rustyruby/features.json'
  spec.add_dependency 'rustyruby', '= 0.0.1'
  spec.add_dependency 'rustyruby-seaorm', '= 0.1.0'
  spec.add_dependency 'prism', '= 1.9.0'
end
