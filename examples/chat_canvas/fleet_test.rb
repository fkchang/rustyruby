require 'minitest/autorun'
require 'tmpdir'
require 'fileutils'
require_relative 'hosted/fleet'

class FleetTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir
    Dir.mkdir(File.join(@dir, 'census'))
    @opened = []
    @panes = [{session_id:'pane'}]
    bridge = Struct.new(:iterm_topology, :iterm_raise)
    api = bridge.new(-> { @panes }, ->(id) { @opened << id; [true, nil] })
    @fleet = Fleet.new(root:@dir, bridge:api, pane_owner: ->(pane,pid) { @owner == [pane,pid] })
    @row = {session_id:'one', pid:11, alive:true, cwd:'/tmp/garden', status:'waiting',
            name:'Orchard', command:'private', recap:'private'}
    write_inventory
  end

  def teardown = FileUtils.remove_entry(@dir)

  def write_inventory(pid:11, time:Time.now, rows:[@row])
    stamp = time.iso8601
    census = rows.to_h { |row| [row[:session_id], {pid:pid, where:{iterm_session_id:'tab:pane'}}] }
    File.write(File.join(@dir,'pulse.json'), JSON.generate(generated_at:stamp, sessions:rows))
    File.write(File.join(@dir,'census/latest.json'), JSON.generate(generated_at:stamp, sessions:census))
  end

  def test_hosted_only_without_plugin
    assert_empty Fleet.new(root:nil).snapshot[:rows]
    refute Fleet.new(root:nil).reveal('one')
  end

  def test_reveal_looks_up_exact_pane_and_does_not_expose_terminal_data
    assert_equal [{id:'one',name:'Orchard',path:'/tmp/garden',state:'waiting',external:true}], @fleet.snapshot[:rows]
    refute @fleet.reveal('pane')
    assert @fleet.reveal('one')
    @panes.clear
    refute @fleet.reveal('one')
    assert_equal ['pane'], @opened
  end

  def test_old_pane_map_requires_a_live_process_to_pane_match
    path = File.join(@dir, 'census/latest.json')
    census = JSON.parse(File.read(path))
    census['generated_at'] = (Time.now - Fleet::MAX_CENSUS_AGE - 1).iso8601
    File.write(path, JSON.generate(census))
    result = @fleet.snapshot
    assert_equal census['generated_at'], result[:pane_snapshot]
    assert_equal ['one'], result[:rows].map { |row| row[:id] }
    assert result[:rows].first[:unverified_pane]
    refute @fleet.reveal('one')
    assert_empty @opened
    @owner = ["pane",11]
    assert @fleet.reveal("one")
    assert_equal ["pane"], @opened
    write_inventory
    refute @fleet.snapshot[:rows].first[:unverified_pane]
    assert @fleet.reveal('one')
  end

  def test_future_dates_never_authorize_reveal
    write_inventory(time: Time.now + 60)
    assert_empty @fleet.snapshot[:rows]
    refute @fleet.reveal('one')
    assert_empty @opened
  end

  def test_rejects_reused_processes_stale_snapshots_and_ambiguous_panes
    write_inventory(pid:12)
    assert_empty @fleet.snapshot[:rows]
    refute @fleet.reveal('one')
    write_inventory(time:Time.now - Fleet::MAX_PULSE_AGE - 1)
    assert @fleet.snapshot[:error]
    refute @fleet.reveal('one')
    write_inventory(rows:[@row,@row.merge(session_id:'two')])
    assert_empty @fleet.snapshot[:rows]
    refute @fleet.reveal('one')
    assert_empty @opened
  end
end
