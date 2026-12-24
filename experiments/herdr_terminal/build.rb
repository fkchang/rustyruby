# RustyRuby application entry. Only the declared UI settings become Rust literals.
$LOAD_PATH.unshift File.expand_path('../../lib', __dir__)
require 'rustyruby/commands'
Dir.chdir(__dir__)
registry = RustyRuby::Conversions.new
registry.program_entry :terminal_window, dependencies: {} do |nodes, _compiler|
  title, font, points, columns, rows = nodes.fetch(0).arguments.arguments
  dimensions = [points, columns, rows].map(&:value)
  raise 'Invalid terminal dimensions' unless dimensions.all? { |v| v.is_a?(Integer) && v.between?(2, 800) }
  strings = [title, font].map { |v| JSON.generate(v.unescaped) }
  ["mod window;", "window::launch(#{(strings + dimensions).join(', ')});"]
end
File.write('src/main.rs', RustyRuby::Program.new('app.rb', conversions: registry).compile.source)
