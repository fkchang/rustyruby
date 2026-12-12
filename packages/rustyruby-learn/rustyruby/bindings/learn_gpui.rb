native_source = File.expand_path('../../ui/gpui', __dir__)

program_entry :learn_browser, dependencies: {'gpui-kit' => '=0.13.0'} do |nodes, compiler|
  node = nodes.first
  arguments = node.arguments&.arguments || []
  title = arguments.first
  unless nodes.one? && node.block.nil? && arguments.one? && title.is_a?(Prism::StringNode) && !title.unescaped.strip.empty?
    compiler.declaration_error(node, 'expected one learn_browser declaration with a nonempty literal title')
  end

  rust_title = title.unescaped.codepoints.map { |value| "\\u{#{value.to_s(16)}}" }.join
  items = "const APP_TITLE: &str = \"#{rust_title}\";\n"
  %w[protocol process browser].each do |name|
    items += "mod #{name} {\n#{File.read(File.join(native_source, "#{name}.rs"))}\n}\n"
  end
  items += File.read(File.join(native_source, 'window.rs'))
  [items, "launch_browser();"]
end
