require 'minitest/autorun'
require 'open3'
require 'rbconfig'
require 'tmpdir'
require_relative 'hosted/report'

class CanvasContextTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir
    Dir.mkdir(File.join(@dir,'sessions'))
    @journal = File.join(@dir,'demo.jsonl')
    @projection = File.join(@dir,'sessions','view-demo.jsonl')
    @context = CanvasContext.new(@journal)
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def hook(event, **data)
    out, status = Open3.capture2(RbConfig.ruby, 'hosted/report.rb', @journal,
      stdin_data: JSON.generate(hook_event_name: event, **data))
    assert status.success?
    result = JSON.parse(out).fetch('hookSpecificOutput')
    assert_equal event, result.fetch('hookEventName')
    result.fetch('additionalContext')
  end

  def mcp(method, **params)
    out, status = Open3.capture2(RbConfig.ruby, '-EUTF-8', 'hosted/tool.rb', @journal,
      stdin_data: JSON.generate(jsonrpc: '2.0', id: 1, method: method, params: params))
    assert status.success?
    JSON.parse(out)
  end

  def test_hook_distinguishes_tabs_and_view_without_quoting_chat
    Report.append(@journal,'prompt',text:'private prior message')
    Report.append(@journal,'published',data:{canvas:nil})
    text = hook('UserPromptSubmit',prompt:'Can you show me the plan?')
    assert_includes text,'mcp__rustycanvas__publish'
    assert_includes text,'no recent canvas publication'
    refute_includes text,'private prior message'
    assert_includes hook('PostToolUse',tool_name:'mcp__rustycanvas__publish',tool_input:{canvas:nil}), 'unchanged'
  end

  def test_invalid_publications_never_reach_replay
    data = {brief:{goal:'Demo',now:'Review',changed:'First draft',next:'Choose'},
            findings:[],questions:[],canvas:nil}
    [{}, data.merge(extra:true), data.merge(brief:{}), data.merge(questions:[{}]),
     data.merge(decisions:[{id:'q',outcome:'guess',evidence:'?'}]),
     data.merge(canvas:{title:'Demo',dsl:'x'*20_001}), data.merge(findings:[42])].each do |invalid|
      assert_equal(-32602,mcp('tools/call',name:'publish',arguments:invalid).dig('error','code'))
    end
    refute File.exist?(@journal)
    assert mcp('tools/call',name:'publish',arguments:data).key?('result')
    assert_empty Decisions.read(@journal).open
    assert_equal 1,File.readlines(@journal).size
  end

  def test_readback_and_matching_render_receipt
    assert_equal %w[publish inspect_canvas preview_browser browser_notes],mcp('tools/list').dig('result','tools').map { |t| t['name'] }
    canvas = {title:'Demo',dsl:'text "Café"'}
    Report.append(@journal,'published',data:{canvas:canvas,questions:[{question:'private question'}]})
    row = JSON.parse(File.read(@journal))
    assert_match(/unconfirmed/, @context.snapshot[:status])
    Report.append(@projection,'host',row:row.merge('html'=>'<p>Private markup</p>'))
    Report.append(@journal,'published',data:{canvas:nil})
    response = hook('PostToolUse',tool_name:'mcp__rustycanvas__publish',tool_input:{canvas:canvas})
    assert_match(/host rendered/,response)
    state = JSON.parse(mcp('tools/call',name:'inspect_canvas',arguments:{}).dig('result','content',0,'text'))
    assert_equal({'dsl'=>canvas[:dsl],'title'=>'Demo','status'=>'rendered by host'},state)
    refute_includes @context.reminder,canvas[:dsl]
    assert mcp('tools/call',name:'inspect_canvas',arguments:{path:'other.jsonl'}).key?('error')
    Report.append(@journal,'published',data:{canvas:{title:'Invalid',dsl:'bad()'}})
    assert_match(/unconfirmed/, @context.snapshot[:status])
    bad = JSON.parse(File.readlines(@journal).last)
    Report.append(@projection,'host',row:bad.merge('failed'=>true))
    assert_equal 'render failed',@context.snapshot[:status]
    assert_match(/previous view remains/,@context.receipt('bad()'))
  end
end
