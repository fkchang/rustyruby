Gem::Specification.new do |s|
  s.name = "ruby2rust"
  s.version = "0.0.1"
  s.summary = "Translate a supported Ruby subset to Rust"
  s.authors = ["ruby2rust contributors"]
  s.required_ruby_version = ">= 3.4"
  s.files = Dir["lib/**/*.rb", "lib/**/*.py"] + ["bin/ruby2rust", "README.md", "docs/for_llms.md", "docs/installed-workflow.md"]
  s.executables = ["ruby2rust"]
  s.post_install_message = "Next: ruby2rust setup\nChecks native build tools and offers Rust installation if needed.\nUse ruby2rust doctor for diagnostics without installing tools."
end
