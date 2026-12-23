require 'minitest/autorun'
require 'open3'
require 'tmpdir'

# The checks are in webkit/terminal_test.m. They need no window or focus, and
# they use a private clipboard.
class TerminalTest < Minitest::Test
  LIBRARY = File.join(__dir__, '.build/ghostty-vt')

  def test_keyboard_input_methods_clipboard_mouse_history_and_many_sessions
    skip 'Run bin/redleader build first' unless File.exist?(File.join(LIBRARY, 'libghostty-vt.a'))
    Dir.mktmpdir do |dir|
      binary = File.join(dir, 'test')
      frameworks = %w[Cocoa WebKit CoreText ImageIO].flat_map { |name| ['-framework', name] }
      output, status = Open3.capture2e('clang', '-fobjc-arc', '-O2', '-I', File.join(LIBRARY, 'include'), '-o', binary,
                                       File.join(__dir__, 'webkit/terminal_test.m'), File.join(LIBRARY, 'libghostty-vt.a'), *frameworks)
      assert status.success?, output
      output, status = Open3.capture2e(binary)
      assert status.success?, output.lines.grep_v(/\Aok/).join
      assert_operator output.lines.grep(/\Aok/).size, :>, 40, output
    end
  end
end
