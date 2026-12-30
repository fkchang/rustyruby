require 'webrick'
require 'securerandom'
require_relative 'session'
require_relative 'preview'
require_relative 'hosted/desk'
require_relative 'hosted/fleet'
require_relative 'hosted/themes'

class CanvasPage
  # Eight base64 JPEGs plus comments and element metadata.
  MAX_FEEDBACK_BYTES = 4_300_000

  def initialize(workspace, token, origin, hosted: workspace.respond_to?(:terminal))
    @workspace, @token, @origin = workspace, token, origin
    @review = workspace.respond_to?(:review?) && workspace.review?
    @assets = {
      '/panels.js'=>File.join(__dir__,'panels.js'),
      '/details.js'=>File.join(__dir__, 'details.js'),
      '/client.js'=>File.join(__dir__, 'client.js'),
      '/canvas-navigation.js'=>File.join(__dir__, 'hosted/canvas-navigation.js'),
      '/view.js'=>File.join(__dir__, 'view.js'),
      '/mermaid.js'=>File.join(__dir__, 'vendor/assets/mermaid.min.js'),
      '/chart.js'=>File.join(__dir__, 'vendor/assets/chart.umd.min.js')
    }
    if hosted || workspace.is_a?(Desk)
      (['flight-pilot'] + Themes::PILOTS.map { |kind| "pilot-#{kind}" }).each do |name|
        @assets["/#{name}.webp"] = File.join(__dir__, "vendor/assets/#{name}.webp")
      end
    end
    if hosted
      @assets['/lifecycle.js'] = File.join(__dir__,'hosted/lifecycle.js')
      @assets['/jump.js'] = File.join(__dir__,'hosted/jump.js')
      @assets['/gea.js'] = File.join(__dir__,'hosted/gea.js')
      @assets['/pane-navigation.js'] = File.join(__dir__,'hosted/pane-navigation.js')
      @assets['/terminal.js'] = File.join(__dir__,'hosted/terminal.js')
      @assets['/xterm.js'] = File.join(__dir__,'vendor/assets/xterm.js')
      @assets['/fit.js'] = File.join(__dir__,'vendor/assets/addon-fit.js')
      @assets['/webgl.js'] = File.join(__dir__,'vendor/assets/addon-webgl.js')
    end
    if workspace.is_a?(Desk)
      @fleet = Fleet.new
      @assets['/flight-worlds.webp'] = File.join(__dir__,'vendor/assets/flight-worlds.webp')
      %w[desk planets fleet browser navigation layout].each { |name| @assets["/#{name}.js"] = File.join(__dir__,"hosted/#{name}.js") }
    end
    @assets.each_value { |path| File.size(path) }
  end

  def fleet_response(req)
    return @fleet.snapshot if req.request_method == 'GET'
    raise WEBrick::HTTPStatus::Forbidden unless req.request_method == 'POST' && req['origin'] == @origin
    raise WEBrick::HTTPStatus::BadRequest if req.body.to_s.bytesize > 512
    {opened: @fleet.reveal(JSON.parse(req.body).fetch('id'))}
  rescue JSON::ParserError, KeyError, TypeError
    raise WEBrick::HTTPStatus::BadRequest
  end

  # The desk passes its theme to the pages it serves, so they open in it.
  def serve(req, res, theme = nil)
    theme ||= @workspace.is_a?(Desk) ? @workspace.theme : 'light'
    raise WEBrick::HTTPStatus::Forbidden unless req['host'] == @origin.delete_prefix('http://')
    res['Cache-Control'] = 'no-store'
    res['X-Content-Type-Options'] = 'nosniff'
    res['Referrer-Policy'] = 'no-referrer'
    res['Content-Type'] = 'text/html; charset=utf-8'
    nonce = SecureRandom.hex(24)
    policy = "default-src 'none'; style-src 'unsafe-inline'; script-src 'nonce-#{nonce}'; base-uri 'none'; form-action 'none';"
    res['Content-Security-Policy'] = policy + " connect-src 'self'; frame-src 'self'; frame-ancestors 'none'"
    if @review
      allowed = req.request_method=='GET' && ["/pane/#{@token}", "/view/#{@token}", '/state'].include?(req.path)
      allowed ||= req.request_method=='POST' && req.path=='/preview'
      raise WEBrick::HTTPStatus::Forbidden unless allowed
    end
    if req.request_method == 'GET' && @assets.key?(req.path)
      res['Content-Type'] = req.path.end_with?('.webp') ? 'image/webp' : 'application/javascript; charset=utf-8'
      # Public dependency files are immutable for this process. Keep all
      # authenticated pages and state responses no-store.
      res['Cache-Control'] = 'private, max-age=3600' if %w[/mermaid.js /chart.js /xterm.js /fit.js /webgl.js /flight-worlds.webp /flight-pilot.webp].include?(req.path)
      res.body = File.binread(@assets.fetch(req.path))
      res.body += ";\n" + File.binread('smoke.js') if ENV['CANVAS_SMOKE'] && req.path == '/view.js'
    elsif req.request_method == 'GET' && req.path == '/canvas' && req['x-workspace'] == @token && @workspace.is_a?(Desk)
      res['Content-Security-Policy'] += "; img-src 'self' data:"
      res.body = themed('hosted/desk.html', theme).sub('APP_TOKEN', @token).gsub('NONCE', nonce)
                 .sub('APP_THEMES') { Themes.app_options }
                 .sub('TERMINAL_THEMES') { Themes.terminal_options }
      res.body = res.body.sub('</style>') { %w[fleet browser navigation].map { |name| File.read(File.join(__dir__, "hosted/#{name}.css")) }.join + '</style>' }
    elsif @fleet && req.path == '/browser-notes' && req['x-workspace'] == @token
      browser_feedback(req, res)
    elsif @fleet && req.path == '/fleet' && req['x-workspace'] == @token
      res['Content-Type'] = 'application/json; charset=utf-8'
      res.body = JSON.generate(fleet_response(req))
    elsif req.path == '/jump' && req['x-workspace'] == @token && @workspace.is_a?(Desk)
      raise WEBrick::HTTPStatus::Forbidden unless req.request_method == 'POST' && req['origin'] == @origin
      raise WEBrick::HTTPStatus::BadRequest if req.body.to_s.bytesize > 2048
      params = JSON.parse(req.body)
      res['Content-Type'] = 'application/json; charset=utf-8'
      res.body = JSON.generate(@workspace.search(params.fetch('q'),params.fetch('scope')))
    elsif req.path == '/desk' && req['x-workspace'] == @token && @workspace.is_a?(Desk)
      res['Content-Type'] = 'application/json; charset=utf-8'
      if req.request_method == 'POST'
        raise WEBrick::HTTPStatus::Forbidden unless req['origin'] == @origin
        raise WEBrick::HTTPStatus::BadRequest if req.body.to_s.bytesize > 8192
        begin
          @workspace.update(JSON.parse(req.body))
        rescue ArgumentError, KeyError, Errno::ENOENT, HerdrCore::Error, Timeout::Error, IOError => e
          res.status = 422
          res.body = JSON.generate(error: e.message)
          return
        end
      elsif req.request_method != 'GET'
        raise WEBrick::HTTPStatus::MethodNotAllowed
      end
      res.body = @workspace.snapshot
    elsif @workspace.is_a?(Desk)
      key = req.path[%r{\A/(?:pane|view)/([a-f0-9]{64})\z},1] || req['x-workspace']
      page = @workspace.page(key)
      raise WEBrick::HTTPStatus::NotFound unless page
      page.serve(req, res, @workspace.theme)
    elsif req.request_method == 'GET' && ((req.path == '/canvas' && req['x-workspace'] == @token) ||
          (@workspace.respond_to?(:terminal) && req.path == "/pane/#{@token}"))
      res['Content-Security-Policy'] = policy + " connect-src 'self'; frame-src 'self'; frame-ancestors 'self'" if req.path.start_with?('/pane/')
      res['Content-Security-Policy'] += "; img-src 'self'" if @workspace.respond_to?(:terminal) && !@review
      res.body = themed('workspace.html', theme).sub('APP_TOKEN', @token).gsub('NONCE', nonce)
      res.body = res.body.sub('/* SYNTAX */') { Themes.syntax_css }
      if @review
        res.body = res.body.sub('<main>', '<main class="archive">')
      elsif @workspace.respond_to?(:terminal)
        css = File.read(File.join(__dir__, 'vendor/assets/xterm.css'))
        names = %w[xterm fit webgl pane-navigation terminal]
        names << 'gea' if CanvasConfig.cultiv? && @workspace.agent_name == 'Claude'
        scripts = %(<script nonce="#{nonce}">const terminalThemes=#{JSON.generate(Themes::TERMINAL)}</script>) +
                  names.map { |name| %(<script nonce="#{nonce}" src="/#{name}.js"></script>) }.join
        res.body = res.body.sub('</style>') { css + File.read(File.join(__dir__,'hosted/terminal.css')) + '</style>' }
                           .sub('<main>','<main class="hosted">')
                           .sub('<div id=intro>', '<div class="terminal-frame"><div id="terminal"></div></div><div id=intro>')
                           .sub('</html>') { scripts + '</html>' }
      end
    elsif req.request_method == 'POST' && req.path == '/preview' && req['x-workspace'] == @token
      raise WEBrick::HTTPStatus::Forbidden unless req['origin'] == @origin
      raise WEBrick::HTTPStatus::BadRequest if req.body.to_s.bytesize > 512_000
      params = JSON.parse(req.body)
      res['Content-Type'] = 'application/json; charset=utf-8'
      res.body = JSON.generate(html: Preview.format(params.fetch('text'),params.fetch('mode')))
    elsif req.request_method == 'GET' && req.path == '/design' && req['x-workspace'] == @token
      res['Content-Type'] = 'application/json; charset=utf-8'
      res.body = JSON.generate(id: 'direction', title: 'When should an agent ask for context?', dsl: design_source)
    elsif req.path == '/gea' && req.request_method == 'GET' && CanvasConfig.cultiv? && @workspace.respond_to?(:gea) && req['x-workspace'] == @token
      res['Content-Type'] = 'application/json; charset=utf-8'
      res.body = JSON.generate(@workspace.gea.read)
    elsif req.path == '/terminal' && @workspace.respond_to?(:terminal) && req['x-workspace'] == @token
      res['Content-Type'] = 'application/json; charset=utf-8'
      if req.request_method == 'POST'
        raise WEBrick::HTTPStatus::Forbidden unless req['origin'] == @origin
        raise WEBrick::HTTPStatus::BadRequest if req.body.to_s.bytesize > 100_000
        body = JSON.parse(req.body)
        body['attach'] ? @workspace.attach(body['attach']) : @workspace.terminal.push(body)
        res.body = '{}'
      elsif req.request_method == 'GET'
        res.body = JSON.generate(@workspace.terminal.pull)
      else
        raise WEBrick::HTTPStatus::MethodNotAllowed
      end
    elsif req.request_method == 'GET' && req.path.start_with?('/view/') && req.path == "/view/#{@token}"
      id = req.query.fetch('id')
      raise WEBrick::HTTPStatus::Forbidden if @review && id == 'direction'
      html = id == 'direction' ? (@design ||= Renderer.new.call(design_source)) : @workspace.artifact(Integer(id))
      raise WEBrick::HTTPStatus::NotFound unless html
      res['Content-Security-Policy'] = policy + " sandbox allow-scripts; frame-ancestors 'self'"
      res.body = themed('view.html', theme).gsub('NONCE', nonce)
      res.body = res.body.sub('/* CANVAS THEMES */') { Themes.canvas_css }
      res.body = res.body.sub('/* DIAGRAMS */') { Renderer.diagram_css } if html.include?('sgr-diagram')
      res.body = res.body.sub('<body>', '<body class="archive">') if @review
      res.body = res.body.sub('WORKING_CANVAS') { html }
    elsif req.path == '/interact' && req['x-workspace'] == @token
      raise WEBrick::HTTPStatus::Forbidden unless req.request_method == 'POST' && req['origin'] == @origin
      raise WEBrick::HTTPStatus::BadRequest if req.body.to_s.bytesize > 64_000
      res['Content-Type'] = 'application/json; charset=utf-8'
      res.body = JSON.generate(html: @workspace.interact(JSON.parse(req.body)))
    elsif req.path == '/state' && req['x-workspace'] == @token
      res['Content-Type'] = 'application/json; charset=utf-8'
      if req.request_method == 'POST'
        raise WEBrick::HTTPStatus::Forbidden unless req['origin'] == @origin
        raise WEBrick::HTTPStatus::BadRequest if req.body.to_s.bytesize > 64_000
        res.status = 409 unless @workspace.submit(JSON.parse(req.body))
      elsif req.request_method != 'GET'
        raise WEBrick::HTTPStatus::MethodNotAllowed
      end
      res.body = @workspace.state(req.query_string)
      res.status = 204 if res.status == 200 && !res.body
    else
      raise WEBrick::HTTPStatus::NotFound
    end
  rescue Renderer::Invalid, ArgumentError, KeyError, TypeError, JSON::ParserError
    raise WEBrick::HTTPStatus::BadRequest
  end
  private

  def browser_feedback(req, res)
    raise WEBrick::HTTPStatus::Forbidden unless req.request_method == 'POST' && req['origin'] == @origin
    raise WEBrick::HTTPStatus::BadRequest if req.body.to_s.bytesize > MAX_FEEDBACK_BYTES
    res['Content-Type'] = 'application/json; charset=utf-8'
    batch = JSON.parse(req.body)
    raise ArgumentError unless batch.is_a?(Hash)
    request = @workspace.send_notes(batch)
    res.status = 409 unless request
    res.body = JSON.generate(request:request)
  rescue ArgumentError, TypeError, KeyError, JSON::ParserError
    res.status = 422
    res.body = JSON.generate(error:'Invalid or oversized browser feedback.')
  end

  def themed(path, theme)
    File.read(File.join(__dir__, path)).sub('/* THEMES */') { Themes.css }
        .sub('<html ') { %(<html data-theme="#{theme}" ) }
  end

  def design_source = File.read(File.join(__dir__, 'direction.rb'), encoding: 'UTF-8')
end

if $PROGRAM_NAME == __FILE__
  abort 'Usage: ./run [--fixture | --claude | --codex | --pi | --shell]' unless ARGV.empty? || (ARGV.size == 1 && %w[--fixture --claude --codex --pi --shell].include?(ARGV.first))
  platform = RedLeaderPlatform.new
  hosted = %w[--claude --codex --pi --shell].include?(ARGV.first)
  File.umask(0o077)
  server = WEBrick::HTTPServer.new(BindAddress: '127.0.0.1', Port: 0, AccessLog: [])
  port = server.config[:Port]
  origin = "http://127.0.0.1:#{port}"
  token = SecureRandom.hex(32)
  Dir.mktmpdir do |scratch|
    ENV['RUSTYCANVAS_HOME'] = if ARGV == ['--fixture'] || ENV['CANVAS_SMOKE']
                         scratch
                       else
                         platform.standalone
                       end
    if hosted
      # Keep the legacy path when present. It also labels live Herdr terminals.
      home = platform.sessions
      FileUtils.mkdir_p(home, mode: 0700)
      ENV['RUSTYCANVAS_HOME'] = home
      kind = ARGV.first.delete_prefix('--')
      workspace = Desk.new(home, origin, project: ENV['RUSTYCANVAS_PROJECT'], kind: kind == 'claude' ? nil : kind)
    else
      agent = ARGV.any? ? Fixture.new : CanvasAgent.new("#{origin}/canvas")
      workspace = Workspace.new(agent)
    end
    page = CanvasPage.new(workspace, token, origin, hosted: hosted)
    server.mount_proc('/') { |req, res| page.serve(req, res) }
    thread = Thread.new { server.start }
    begin
      program = '.build/Red Leader.app/Contents/MacOS/Red Leader'
      env = {'RUSTYCANVAS_DESK'=>hosted ? '1' : nil, 'CANVAS_PORT'=>port.to_s, 'CANVAS_TOKEN'=>token}
      success = system(env, [program, program])
    ensure
      server.shutdown
      thread.join
      workspace.close
    end
    exit !!success
  end
end
