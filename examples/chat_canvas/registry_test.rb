require 'minitest/autorun'
require 'webrick'
require_relative 'dependencies'

class RegistryTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir
    @server = WEBrick::HTTPServer.new(BindAddress: '127.0.0.1', Port: 0, AccessLog: [],
      Logger: WEBrick::Log.new(File::NULL))
    @registry = Registry.new("http://127.0.0.1:#{@server.config[:Port]}")
    @thread = Thread.new { @server.start }
  end

  def teardown
    @server.shutdown
    @thread.join
    FileUtils.remove_entry(@dir)
  end

  def test_only_a_missing_version_can_trigger_git
    assert_nil @registry.fetch('stream_weaver', @dir)
    @server.mount_proc('/') { |_, response| response.status = 503 }
    assert_raises(Net::HTTPFatalError) { @registry.fetch('stream_weaver', @dir) }
    assert_empty Dir.children(@dir)
  end

  def test_an_unverified_package_is_never_installed
    @server.mount_proc('/') do |request, response|
      response.body = if request.path.end_with?('.json')
                        JSON.generate(name:'stream_weaver',version:'0.4.0',sha:SourceGems::CHECKSUMS.fetch('stream_weaver'))
                      else
                        'unexpected contents'
                      end
    end
    error = assert_raises(RuntimeError) { @registry.fetch('stream_weaver', @dir) }
    assert_match(/Checksum mismatch/,error.message)
    assert_empty Dir.children(@dir)
  end

  def test_rejects_a_different_release_with_the_same_name
    @server.mount_proc('/') do |_, response|
      response.body = JSON.generate(name:'slim_graph_r',version:'0.30.0',sha:'unrecognized')
    end
    assert_raises(RuntimeError) { @registry.fetch('slim_graph_r', @dir) }
    assert_empty Dir.children(@dir)
  end
end
