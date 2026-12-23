# Real Pi + the desktop's hooks/MCP, with a synthetic loopback model.
# No API account or project files are used.
require_relative 'server'
Dir.mktmpdir('rc-pi','/tmp') do |home|
  ENV['RUSTYCANVAS_HOME'] = home
  stub = WEBrick::HTTPServer.new(BindAddress:'127.0.0.1',Port:0,AccessLog:[],Logger:WEBrick::Log.new($stderr,WEBrick::Log::WARN))
  provider = {baseUrl:"http://127.0.0.1:#{stub.config[:Port]}/v1",api:'openai-completions',apiKey:'local-fixture',models:[{id:'fixture'}]}
  File.write(File.join(home,'models.json'),JSON.generate(providers:{local:provider}))
  env = {'PATH'=>ENV.fetch('PATH'),'HOME'=>home,'PI_CODING_AGENT_DIR'=>home,'LANG'=>'en_US.UTF-8','PI_SKIP_VERSION_CHECK'=>'1'}
  host = HostedTerminal.new(home,cwd:home,terminal:{'address'=>'test','labels'=>{'adapter'=>'pi-v1','conversation'=>SecureRandom.uuid}})
  checks = []
  stub.mount_proc('/v1/chat/completions') do |req,res|
    data = JSON.parse(req.body)
    tools = data.fetch('tools',[]).map { |tool| tool.dig('function','name') }
    guide = data['messages'].map { |msg| msg['content'].to_s }.join
    checks << [tools.include?('mcp__rustycanvas__publish'),guide.include?('Session tabs'),guide.include?('Working canvas')]
    layout = Fixture.new.call(chat:[]).except('reply','resolved')
    tool = {index:0,id:'call_demo',type:'function',function:{name:'mcp__rustycanvas__publish',arguments:JSON.generate(layout)}}
    first = checks.size==1
    delta = first ? {role:'assistant',tool_calls:[tool]} : {role:'assistant',content:'Pick a diagram.'}
    res['Content-Type']='text/event-stream'
    res.body = [delta,{}].map.with_index do |part,i|
      chunk = {id:'test',object:'chat.completion.chunk',created:1,model:'fixture',choices:[{index:0,delta:part,finish_reason:i==1 ? (first ? 'tool_calls' : 'stop') : nil}]}
      "data: #{JSON.generate(chunk)}\n\n"
    end.join + "data: [DONE]\n\n"
  end
  thread = Thread.new { stub.start }
  begin
    out,status = Open3.capture2e(env,*host.arguments,'--no-builtin-tools','--provider','local','--model','fixture','-p','Draw two diagrams and ask which one to expand.',chdir:home,unsetenv_others:true)
    puts out[0,650]
    p checks
    abort 'Missing tools or guidance' unless status.success? && checks.size==2 && checks.flatten.all?
    view = HostedWorkspace.new(host,monitor:false)
    Timeout.timeout(10) do
      loop do
        state = JSON.parse(view.state)
        break if state['questions'].size==1 && state['artifacts'].size==1 && state['brief']['now']=='Flow'
        sleep 0.1
      end
    end
    puts 'Pi smoke passed: session brief, question and rendered canvas'
  ensure
    view&.close
    stub.shutdown
    thread.join
  end
end
