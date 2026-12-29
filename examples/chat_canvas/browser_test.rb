require 'minitest/autorun'
require 'open3'
require 'tmpdir'
require_relative 'server'

class BrowserTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir('rlweb','/tmp')
    @journal = File.join(@dir, "#{SecureRandom.uuid}.jsonl")
    @host = Struct.new(:id,:journal).new(File.basename(@journal,'.jsonl'),@journal)
    @origin = 'http://127.0.0.1:7777'
    @id = SecureRandom.hex(8)
    @note = {'text'=>"Show\nmore", 'tag'=>'button','selector'=>'#pay','url'=>'http://localhost:8000/item?secret=abc#frag',
             'element_text'=>'Add','breadcrumb'=>'Catalog','value'=>'private','outerHTML'=>'private'}
  end

  def teardown = FileUtils.remove_entry(@dir)

  def mcp(path, tool, **args)
    line = JSON.generate(id:1, method:'tools/call', params:{name:tool,arguments:args})
    out,status = Open3.capture2(RbConfig.ruby,'hosted/tool.rb',path,stdin_data:line)
    assert status.success?
    JSON.parse(out)
  end

  def test_batch_is_scoped_and_does_not_expose_unselected_fields
    image = Base64.strict_encode64("\xff\xd8\xffstub\xff\xd9".b)
    msg = PreviewNotes.new(@host,@origin).message([@note.merge('image'=>image),@note],@id)
    refute_match(/private|abc|frag|\n/,msg)
    items = mcp(@journal,'browser_notes',request:@id).dig('result','content')
    assert_equal %w[text image text],items.map { |i| i['type'] }
    assert_equal image,items[1]['data']
    refute_match(/private|abc|frag/,items.first['text'])
    assert_equal '#pay', JSON.parse(items.first['text']).dig('page','selector')
    assert mcp(File.join(@dir,'other.jsonl'),'browser_notes',request:@id)['error']
    assert mcp(@journal,'browser_notes',request:'../../etc/passwd')['error']
  end

  def test_long_batches_stay_off_the_terminal
    notes = Array.new(8) { @note.merge('text'=>'島'*800) }
    msg = PreviewNotes.new(@host,@origin).message(notes,@id)
    assert_operator msg.bytesize,:<,900
    assert msg.valid_encoding?
    assert_equal 8,BrowserPacket.read(@journal,@id).length
    assert_equal 0600,File.stat(BrowserPacket.path(@journal,@id)).mode & 0777
  end

  def test_reject_remote_or_internal_page_and_invalid_images
    [@origin,'file:///tmp/file','https://example.org/','http://user@localhost:3000/'].each do |url|
      assert_raises(ArgumentError){ PreviewNotes.new(@host,@origin).message([@note.merge('url'=>url)],@id) }
    end
    assert_raises(ArgumentError){ PreviewNotes.new(@host,@origin).message([@note.merge('image'=>'bad')],@id) }
    refute BrowserPacket.read(@journal,@id)
  end

  def test_browser_request_is_a_suggestion_for_its_own_session
    assert mcp(@journal,'preview_browser',url:'http://localhost:3000/app')['result']
    %w[https://example.com http://localhost:3000.evil.com http://localhost:9000/?token=x].each do |url|
      assert mcp(@journal,'preview_browser',url:url)['error']
    end
    row = JSON.parse(File.read(@journal))
    assert_equal 'preview_request',row['type']
    assert_equal 'http://localhost:3000/app',row['url']
  end
end
