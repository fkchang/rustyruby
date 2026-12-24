require 'minitest/autorun'
require 'tmpdir'
require_relative 'hosted/jump'

class JumpTest < Minitest::Test
  def setup
    @groups = {'a'=>'Client work', 'b'=>'Studio'}
    @tabs = 80.times.map do |n|
      {id: "s#{n}", 'name'=>"Report #{n}", 'group'=> n.even? ? 'a' : 'b',
       'address'=>"t#{n}", 'path'=>'/tmp/test', touched: Time.now.to_f-n,
       goal: 'Conduct research', brief:{'next'=>"Verify #{n}",'now'=>'Running'},
       artifacts:["Sample #{n}"],status:'Ready', reason:nil}
    end
    @tabs[6][:reason]='Pick a color'
    @tabs[5][:reason]='Permission'
    @tabs[5][:blocked]=true
    @jump = Jump.new(root:nil, guidance:Guidance.new(nil))
  end

  def test_native_ruby_parity
    input="rpt\treport\nchart\tchart\nzzz\tchart\n\t\n人工\t人工知能\nfr ch\tfirst chart\n"
    interpreted, status = Open3.capture2(RbConfig.ruby,'-EUTF-8',File.join(__dir__,'hosted/match.rb'),stdin_data:input)
    assert status.success?
    native, status = Open3.capture2(Jump::MATCHER,stdin_data:input)
    assert status.success?
    assert_equal interpreted,native
    assert_equal [1003,0,-1,0,0,1001], native.lines.map(&:to_i)
  end

  def test_matcher_preserves_topic_priority_first_seen_order_and_four_tag_limit
    input = "\tzulu bravo café bravo alpha café delta echo\n\t\nabsent rpt\treport\n"
    output, status = Open3.capture2(Jump::MATCHER, stdin_data: input)
    assert status.success?
    assert_equal "bravo café zulu alpha\n\n-1\n", output
  end

  def test_keyboard_search
    rows = @jump.search(@groups,@tabs,'','default')
    assert_equal 80,rows.size
    assert_equal 's2',@jump.search(@groups,@tabs,'Report 2','default').first[:id]
    assert_equal %w[s5 s6], rows.first(2).map { |r| r[:id] }
    assert_equal 's17',@jump.search(@groups,@tabs,"rpt\t 17\nStudio",'default').first[:id]
    assert_empty @jump.search(@groups,@tabs,'research','default')
    assert_equal 80,@jump.search(@groups,@tabs,'research','all').size
    assert_equal 40,@jump.search(@groups,@tabs,'studio','effort').size
    assert_equal 's79',@jump.search(@groups,@tabs,'sample 79','default').first[:id]
  end

  def test_guidance_is_separate_and_expiring
    Dir.mktmpdir do |dir|
      path=File.join(dir,'policy.json')
      policy={version:1,source:'local test',expires_at:(Time.now+900).iso8601,
              sessions:{s23:{importance:'high',urgency:'low',expected_return:'unblocks design',reason:'pending approval',status:'done'}}}
      File.write(path,JSON.generate(policy))
      jump=Jump.new(root:nil,guidance:Guidance.new(path))
      row=jump.search(@groups,@tabs,'unblocks','all').first
      assert_equal 'Ready',row[:status]
      assert_equal 'high',row[:advice]['importance']
      refute row[:advice].key?('status')
      assert_empty Guidance.new(path).read(Time.now+1000)
      File.write(path,'{')
      assert_empty Guidance.new(path).read(Time.now)
    end
  end

  def test_cultiv_jump_when_installed
    skip unless Jump::ROOT && File.file?(File.join(Jump::ROOT,'lib/cultiv_fleet/jump.rb'))
    result=Jump.new(census:'/missing',guidance:Guidance.new(nil)).search(@groups,@tabs,'','default')
    assert_equal 80,result.length
    assert_equal 's5',result.first[:id]
    assert_includes result.first[:preview],'Your move:'
    assert_equal '-',result.first[:effort]
    refute_includes result.first[:preview],"\e"
  end
end
