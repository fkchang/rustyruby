native_source = File.expand_path('../../ui/gpui', __dir__)

gpui_root = File.expand_path('../../../rustyruby-gpui', __dir__)
gpui_root = Gem::Specification.find_by_name('rustyruby-gpui').full_gem_path unless File.directory?(gpui_root)
keymap = File.join(gpui_root, 'lib/rustyruby/desktop/text_keymap.rs')
workspace_helper = File.join(__dir__, '_learn_workspace.rs')
dependencies = {
  'gpui-kit' => {version: '=0.13.0', features: %w[tree-sitter-ruby tree-sitter-rust]},
  'base64' => '=0.22.1',
  'sha2' => '=0.10.9',
  'rustix' => {version: '=1.1.6', features: %w[fs process]}
}

program_entry :learn_browser, dependencies: dependencies do |nodes, compiler|
  node = nodes.first
  arguments = node.arguments&.arguments || []
  title = arguments.first
  unless nodes.one? && node.block.nil? && arguments.one? && title.is_a?(Prism::StringNode) && !title.unescaped.strip.empty?
    compiler.declaration_error(node, 'expected one learn_browser declaration with a nonempty literal title')
  end

  rust_title = title.unescaped.codepoints.map { |value| "\\u{#{value.to_s(16)}}" }.join
  items = "const APP_TITLE: &str = \"#{rust_title}\";\n"
  items += "mod text_keymap {\n#{File.read(keymap)}\n}\n"
  items += File.read(workspace_helper) + "\n"
  %w[protocol process browser].each do |name|
    items += "mod #{name} {\n#{File.read(File.join(native_source, "#{name}.rs"))}\n}\n"
  end
  items += File.read(File.join(native_source, 'window.rs'))
  [items, "launch_browser();"]
end
