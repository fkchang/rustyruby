# Manual demo only. The shell has normal user privileges. The server and
# working directory belong to this demo and go away when its window closes.
require 'securerandom'
require 'tmpdir'
require_relative '../../examples/chat_canvas/hosted/herdr_core'

Dir.mktmpdir('rl', '/tmp') do |root|
  session = "rr-demo-#{SecureRandom.hex(5)}"
  env = {'HC_SOCKET'=>nil, 'HC_TERMINAL_ID'=>nil, 'HC_SESSION'=>session,
         'XDG_RUNTIME_DIR'=>root, 'XDG_STATE_HOME'=>root, 'XDG_CONFIG_HOME'=>root}
  core = HerdrCore.new(session:session, env:env.merge('HOME'=>root, 'ENV'=>nil))
  begin
    pane = core.connect { |client| client.start('/bin/sh', '-i', cwd:root) }
    system(env, ENV.fetch('GP_VIEWER'), session, pane, exception:true)
  ensure
    system(env, 'hc', 'server', 'stop', out:File::NULL)
  end
end
