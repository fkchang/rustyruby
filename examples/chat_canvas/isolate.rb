# macOS only. Load trusted dependencies before dropping privileges. Never
# evaluate generated source in the process which owns the session or Codex.
require 'fiddle/import'
require 'stream_weaver'
require 'stream_weaver/canvas/fragment'
require 'json'
require 'pathname'
require 'kramdown-parser-gfm'
require 'unicode_normalize/normalize'

# StreamWeaver renders a read-only fragment with {} as view state. Only in this
# throwaway process, retain the DSL's defaults and submitted field values.
module FormState
  def initialize(app, _state, *args, **options)
    super(app, app.state.dup, *args, **options)
  end
end
StreamWeaver::Views::AppContentView.prepend(FormState)

module Sandbox
  extend Fiddle::Importer
  dlload '/usr/lib/libsandbox.dylib'
  extern 'int sandbox_init(const char *, unsigned long long, char **)'
end

worker, library = ARGV
renderer = RubyVM::InstructionSequence.compile_file(worker)
libraries = [File.realpath(library), *Gem.loaded_specs.values.flat_map(&:full_require_paths)].select { |p| Dir.exist?(p) }.map { |p| File.realpath(p) }.uniq
parents = libraries.flat_map { |path| Pathname.new(path).ascend.map(&:to_s) }.uniq
policy = <<~POLICY
  (version 1)
  (deny default)
  (allow file-read-metadata (subpath #{Gem.dir.to_json}) (subpath #{RbConfig::CONFIG.fetch("prefix").to_json}) #{parents.map { |path| "(literal #{path.to_json})" }.join(' ')})
  (allow file-read* #{libraries.map { |path| "(subpath #{path.to_json})" }.join(' ')})
POLICY
abort 'Cannot isolate renderer' unless Sandbox.sandbox_init(policy, 0, nil).zero?
renderer.eval
