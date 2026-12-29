# macOS benchmark fixture. Run only through measure.py in a disposable directory.
require_relative '../server'
require 'fileutils'
dir = ENV.fetch('SCALE_DIR')
count = Integer(ARGV.fetch(0))
abort unless (5..80).cover?(count) && File.basename(dir).start_with?('rr-scale-')
ENV['RUSTYCANVAS_HOME'] = dir
name = "bench-#{SecureRandom.hex(5)}"
env = {'HC_SESSION'=>name,'HC_SOCKET'=>nil,'HC_TERMINAL_ID'=>nil,'SHELL'=>'/bin/sh',
       'XDG_STATE_HOME'=>dir,'XDG_RUNTIME_DIR'=>dir,'XDG_CONFIG_HOME'=>dir,'HOME'=>dir}
core = HerdrCore.new(session: name, env: env)
# Never read the user's fleet or start an actual agent in this experiment.
class Gea
  def read = {error: 'Synthetic fleet'}
end
class Simulation < HostedTerminal
  def launch(control) = raise('Unexpected launch')
end

def mark(dir, phase, **data)
  times = Process.times
  File.open("#{dir}/samples",'a') do |f|
    f.puts JSON.generate(data.merge(phase: phase, at: Process.clock_gettime(Process::CLOCK_MONOTONIC),
                                    child_cpu: times.cutime + times.cstime))
  end
end

begin
  server = WEBrick::HTTPServer.new(BindAddress:'127.0.0.1',Port:0,AccessLog:[])
  origin = "http://127.0.0.1:#{server.config[:Port]}"
  token = SecureRandom.hex(32)
  signal = Queue.new
  %w[TERM INT].each { |sig| Signal.trap(sig) { signal << true } }
  dsl = 'header2 "Campaign"; bar_chart data: {"Working"=>4,"Waiting"=>2,"Done"=>6}'
  html = Renderer.new.call(dsl)
  pids = []
  core.connect do |client|
    count.times do |n|
      project = File.join(dir,"team-#{n/5}")
      FileUtils.mkdir_p(project)
      id = SecureRandom.uuid
      labels = {conversation: id, workspace: dir, adapter: HostedTerminal::PROFILE, project: project}
      address = client.start('/bin/cat', cwd: project, labels: labels)
      pids << client.get(address).fetch('pid')
      log = Journal::Session.new("view-#{id}")
      journal = "#{dir}/#{id}.jsonl"
      prompt = "Review campaign #{n+1} outcomes"
      data = Fixture.new.call(chat: []).except('reply','resolved')
      data['canvas'] = {title: "Chart #{n+1}",dsl: dsl}
      data['brief']['goal'] = prompt
      data['questions'] = [] unless n%5 == 1
      rows = [{'type'=>'prompt','text'=>prompt},{'type'=>'published','data'=>data},{'type'=>'stop','text'=>'Report ready'}]
      rows.each do |row|
        row['at'] = Time.now.to_f
        File.open(journal,'a') { |f| f.puts JSON.generate(row) }
        log.append('host', row: row['type']=='published' ? row.merge('html'=>html) : row)
      end
      log.release
    end
    info = client.call('server.status')
    pids.concat([info.fetch('pid'), *info.fetch('holders').map { |h| h.fetch('pid') }])
  end
  desk = Desk.new(dir,origin,core: core,launcher: Simulation,
                  jump: Jump.new(census: "#{dir}/empty", guidance: Guidance.new(nil)))
  page = CanvasPage.new(desk,token,origin,hosted:true)
  workload = if ENV['PREVIEW_WALK']
               urls = JSON.parse(ENV.fetch('PREVIEW_WALK'))
               "const TEST_ORIGINS=#{JSON.generate(urls)};"+ File.read('browser_lab/walk.js')
             else
               File.binread('scale/workload.js')
             end
  server.mount_proc('/') do |req,res|
    if req.path == '/sample' && req['x-workspace'] == token
      sample = JSON.parse(req.body)
      mark(dir,sample.fetch('phase'), data: sample)
      res.body = '{}'
    else
      page.serve(req,res)
      res.body += "\n;" + workload if req.path == '/desk.js'
    end
  end
  thread = Thread.new { server.start }
  viewer = Process.spawn({'CANVAS_PORT'=>server.config[:Port].to_s,'CANVAS_TOKEN'=>token,
    'CANVAS_SMOKE'=>nil,'RUSTYCANVAS_DESK'=>'1'}, ENV.fetch('SCALE_VIEWER'))
  mark(dir,'started',viewer: viewer, runtime: pids)
  1650.times do
    break if !signal.empty? || File.exist?("#{dir}/stop")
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
