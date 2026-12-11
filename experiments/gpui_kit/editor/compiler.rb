# Development compatibility entry; the installed gem owns the implementation.
root = File.expand_path('../../..', __dir__)
%w[lib packages/rustyruby-seaorm/lib packages/rustyruby-gpui/lib].each do |path|
  $LOAD_PATH.unshift(File.join(root, path))
end
require 'rustyruby/desktop/compiler'
EditorDSL = RustyRuby::Desktop unless defined?(EditorDSL)
