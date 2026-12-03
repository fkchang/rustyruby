# Both published plugin names load the same dispatcher, so either supports
# static screens and interactive views, including both in one Ruby program.
use_plugin './tutorial_ui.rb'

static_rewrite = instance_eval(File.read(File.join(__dir__, '_stream_weaver_static.rb'), encoding: 'UTF-8'),
                               File.join(__dir__, '_stream_weaver_static.rb'), 1)
interactive_rewrite = instance_eval(File.read(File.join(__dir__, '_stream_weaver_interactive.rb'), encoding: 'UTF-8'),
                                    File.join(__dir__, '_stream_weaver_interactive.rb'), 1)

rewrite_statement(:run!, receiver_call: :tui) do |call, emit|
  app = call.receiver
  next false unless app.is_a?(Prism::CallNode) && app.receiver.nil? && app.name == :tui
  declarations = app.block&.body&.body || []
  interactive = declarations.any? do |node|
    node.is_a?(Prism::CallNode) && node.receiver.nil? && %i[view on_key].include?(node.name)
  end
  (interactive ? interactive_rewrite : static_rewrite).call(call, emit)
end
