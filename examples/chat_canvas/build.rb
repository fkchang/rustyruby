$LOAD_PATH.unshift File.expand_path('../../lib', __dir__)
require 'rustyruby/commands'

registry = RustyRuby::Conversions.new
registry.program_entry :canvas, dependencies: {'gpui-kit' => '=0.13.0', 'canvas-webkit' => {path: File.expand_path('webkit')}} do |nodes, compiler|
  title, width, height, left, right = nodes.fetch(0).arguments.arguments
  labels = [left, right].map { |label| JSON.generate(label.unescaped) }.join(', ')
  [File.read('window.rs'), "launch(#{JSON.generate(title.unescaped)}, #{width.value}.0, #{height.value}.0, [#{labels}]);"]
end
compiled = RustyRuby::Program.new('app.rb', conversions: registry).compile
RustyRuby::Commands.write_cargo_project(compiled, '.build')
turn = RustyRuby::Program.new('turn.rb').compile
RustyRuby::Commands.write_cargo_project(turn, '.build/turn')
matcher = RustyRuby::Program.new('hosted/match.rb').compile
RustyRuby::Commands.write_cargo_project(matcher, '.build/match')
