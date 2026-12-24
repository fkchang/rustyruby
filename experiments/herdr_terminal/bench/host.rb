# Launched by compare.py. Only the disposable fixture is allowed as a child.
canvas = File.realpath(ENV.fetch('CANVAS'))
Dir.chdir(canvas)
require ENV['BENCH_ACTIVATE'] if ENV['BENCH_ACTIVATE']
require './server'
require 'fileutils'
root=ENV.fetch('SCALE_DIR')
abort unless File.basename(root).start_with?('rr-scale-') && !CanvasConfig.cultiv?
ENV['RUSTYCANVAS_HOME']=root
name="rr-compare-#{SecureRandom.hex(5)}"
env={'HC_SESSION'=>name,'HC_SOCKET'=>nil,'HC_TERMINAL_ID'=>nil,'SHELL'=>'/bin/sh',
     'XDG_STATE_HOME'=>root,'XDG_RUNTIME_DIR'=>root,'XDG_CONFIG_HOME'=>root,'HOME'=>root}
core=HerdrCore.new(session:name,env:env)
n=Integer(ARGV[0])
abort unless (3..80).cover?(n)
native=ARGV[1]=='gpui'
def mark(root, row)
  File.open("#{root}/samples",'a'){|io| io.puts JSON.generate(row)}
end
begin
  pids=[]
  ids=[]
  core.connect do |client|
    n.times do
      id=SecureRandom.uuid
      labels={conversation:id,workspace:root,project:root,adapter:HostedTerminal::PROFILE}
      addr=client.start(File.realpath(ENV.fetch('FEED')),cwd:root,labels:labels)
      ids << addr
      pids << client.get(addr).fetch('pid')
    end
    info=client.call('server.status')
    pids.concat([info.fetch('pid'), *info.fetch('holders').map{|h|h.fetch('pid')}])
  end
  if native
    viewer=Process.spawn(env.merge('LAB_DIR'=>root), ENV.fetch('SCALE_VIEWER'), name, *ids)
  else
    server=WEBrick::HTTPServer.new(BindAddress:'127.0.0.1',Port:0,AccessLog:[])
    origin="http://127.0.0.1:#{server.config[:Port]}"
    token=SecureRandom.hex(32)
    desk=Desk.new(root,origin,core:core,jump:Jump.new(root:nil,census:nil,guidance:Guidance.new(nil)))
    page=CanvasPage.new(desk,token,origin,hosted:true)
    script = ARGV[1]=='reclaim' ? 'reclaim.js' : 'web.js'
    probe=File.read(File.join(__dir__,script)).sub('EXPECT_GPU', (ARGV[1]=='webgl').to_s)
    server.mount_proc('/') do |req,res|
      if req.path=='/sample' && req['x-workspace']==token
        mark(root,JSON.parse(req.body))
        res.body='{}'
      else
        page.serve(req,res)
        if req.path=='/desk.js'
          res.body += "\n;" + probe
        elsif req.path=='/terminal.js'
          res.body=res.body.gsub('fit.fit()', 'term.resize(80,32)').sub('  read().catch') do
            "  window.probe={term,sendText,accelerated:()=>typeof webgl!=='undefined' && !!webgl,attached:()=>attached};\n  read().catch"
          end
        end
      end
    end
    thread=Thread.new{server.start}
    viewer=Process.spawn({'CANVAS_PORT'=>server.config[:Port].to_s,'CANVAS_TOKEN'=>token,
      'CANVAS_SMOKE'=>nil,'RUSTYCANVAS_DESK'=>'1'},[ENV.fetch('SCALE_VIEWER'),'Terminal comparison'])
  end
  mark(root,{phase:'started',viewer:viewer,runtime:pids})
  2400.times do
    break if File.exist?("#{root}/stop")
    sleep 0.1
  end
ensure
  if viewer
    Process.kill('TERM',viewer) rescue nil
    Process.wait(viewer) rescue nil
  end
  server&.shutdown
  thread&.join
  desk&.close
  system(env,'hc','server','stop',out:File::NULL)
end
