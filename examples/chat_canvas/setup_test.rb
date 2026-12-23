require 'minitest/autorun'
require_relative 'setup'

class CanvasSetupTest < Minitest::Test
  def test_doctor_never_installs
    audit = CanvasSetup.new(source:true, install:false, yes:true)
    capture_io { audit.send(:check,'test',-> { false }) { flunk 'doctor attempted an install' } }
  end

  def test_install_checks_again_and_skips_existing_tools
    installer = CanvasSetup.new(source:false,install:true,yes:true)
    count = 0
    checks = 0
    available = -> { checks += 1; count.positive? }
    capture_io { 2.times { installer.send(:check,'test',available) { count += 1 } } }
    assert_equal 1,count
    assert_equal 3,checks
  end
end
