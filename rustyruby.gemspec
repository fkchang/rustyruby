Gem::Specification.new do |s|
  s.name = "rustyruby"
  s.version = "0.0.1"
  s.summary = "RustyRuby: compile a statically checked Ruby dialect to Rust"
  s.authors = ["rustyruby contributors"]
  s.required_ruby_version = ">= 3.4"
  s.files = Dir["lib/**/*.rb", "lib/**/*.py"] + ["bin/rustyrb", "bin/ruby2rust", "README.md", "docs/for_llms.md", "docs/installed-workflow.md"]
  s.files += Dir["lib/rustyruby/features/**/*"].select { |path| File.file?(path) }
  s.executables = ["rustyrb", "ruby2rust"]
  s.post_install_message = "Next: rustyrb setup\nChecks native build tools and offers Rust installation if needed.\nUse rustyrb doctor for diagnostics without installing tools."
end
