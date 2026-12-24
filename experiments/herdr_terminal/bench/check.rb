require 'tmpdir'
require 'securerandom'
require_relative '../../../examples/chat_canvas/hosted/herdr_core'

handler = <<~'PROGRAM'
  require 'io/console'
  $stdout.sync = true
  $stdin.each_line.with_index(1) do |line, n|
    rows, cols = $stdin.winsize
    puts "reply#{n}:#{cols}x#{rows}:#{line.chomp.unpack1('H*')}"
  end
PROGRAM
Dir.mktmpdir('rl', '/tmp') do |dir|
  name = "rr-detach-#{SecureRandom.hex(6)}"
  env = {'HC_SOCKET'=>nil, 'HC_TERMINAL_ID'=>nil, 'HC_SESSION'=>name, 'XDG_STATE_HOME'=>dir,
         'XDG_RUNTIME_DIR'=>dir,'XDG_CONFIG_HOME'=>dir}
  core = HerdrCore.new(session:name,env:env)
  begin
    core.connect do |client|
      pane = client.start(RbConfig.ruby, '-e', handler, cwd:dir)
      pid = client.get(pane).fetch('pid')
      system(env.merge('TEST_HERDR'=>name,'TEST_PANE'=>pane),
             'cargo','test','--locked','--test','attach','--','--ignored',exception:true)
      abort 'PTY changed' unless client.get(pane).values_at('state','pid') == ['live',pid]
      puts 'Same live PTY after two detaches.'
    end
  ensure
    system(env,'hc','server','stop',out:File::NULL)
  end
end
