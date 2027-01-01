Gem::Specification.new do |s|
  s.name = "rustyruby"
  s.version = ENV.fetch("RUSTYRUBY_RELEASE_VERSION", "0.0.1")
  s.summary = "RustyRuby: compile a statically checked Ruby dialect to Rust"
  s.authors = ["rustyruby contributors"]
  s.license = "MIT"
  s.homepage = "https://github.com/fkchang/rustyruby"
  s.metadata["source_code_uri"] = "https://github.com/fkchang/rustyruby"
  s.email = "fkc_email-ruby@yahoo.com"
  s.required_ruby_version = ">= 3.4"
  s.files = Dir["lib/**/*.rb", "lib/**/*.py"] + ["lib/rustyruby/allocations.rs", "bin/rustyrb", "bin/ruby2rust", "LICENSE", "README.md", "docs/for_llms.md", "docs/differences-from-ruby.md", "docs/runtime-errors-and-recovery.md", "docs/result-model.md", "docs/installed-workflow.md"]
  s.files += %w[docs/getting-started.md docs/extensions.md docs/application-guide.md docs/compiler-guide.md
                docs/preview-install.md docs/nobu.md docs/method-map.md docs/agent-development.md docs/developer-tools.md]
  s.files += Dir["docs/field-guides/*.{org,rb,md,svg}", ".agents/skills/rustyruby*/SKILL.md"]
  s.executables = ["rustyrb", "ruby2rust"]
  s.files += Dir["lib/rustyruby/features/**/*"].select { |path| File.file?(path) }
  s.add_runtime_dependency "reline", ">= 0.6", "< 1.0"
  s.post_install_message = "Next: rustyrb setup\nChecks native build tools and offers Rust installation if needed.\nUse rustyrb doctor for diagnostics without installing tools."
end
