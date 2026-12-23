require 'json'
require_relative 'config'
require 'nokogiri'
require 'slim_graph_r'
require 'open3'
require 'tmpdir'
require 'timeout'

class Renderer
  SW = CanvasConfig.stream_weaver
  WORKER = File.join(__dir__, 'render_ui.rb')
  LIMIT = 512 * 1024
  class Invalid < StandardError; end

  # Pull the theme from a fixed reference figure in the installed gem.
  # Never trust a stylesheet returned by the isolated rendering process.
  def self.diagram_css
    @diagram_css ||= begin
      svg = SlimGraphR.diagram(:architecture, title: 'Reference') { node :a, 'Example' }.to_svg
      doc = Nokogiri::HTML5.fragment(svg)
      doc.at_css('svg style').text.gsub("##{doc.at_css('svg')['id']}", 'svg.sgr-diagram')
    end
  end

  def call(dsl, fields = {})
    raise Invalid unless dsl.is_a?(String) && dsl.size.between?(1, 20_000)
    Dir.mktmpdir('working-canvas') do |dir|
      env = {'HOME'=>dir, 'GEM_HOME'=>Gem.dir, 'GEM_PATH'=>Gem.path.join(':'), 'LANG'=>'en_US.UTF-8'}
      cmd = [RbConfig.ruby, '-EUTF-8', "-I#{SW}/lib", File.join(__dir__, 'isolate.rb'), WORKER, "#{SW}/lib"]
      Open3.popen2(env, *cmd, chdir: dir, unsetenv_others: true, close_others: true,
                   rlimit_cpu: [6, 6], rlimit_core: 0, err: File::NULL) do |input, output, child|
        begin
          raw = Timeout.timeout(10) do
            # String#dump quotes interpolation as well as quotes and backslashes.
            input.write("state.merge!(JSON.parse(#{JSON.generate(fields).dump}, symbolize_names: true))\n")
            input.write(dsl)
            input.close
            output.read(LIMIT + 1)
          end
          raise Invalid if raw.nil? || raw.bytesize > LIMIT
          result = JSON.parse(raw)
          raise Invalid unless result['html'].is_a?(String)
          clean(result['html'])
        ensure
          begin
            Process.kill('KILL', child.pid) unless child.join(0.05)
          rescue Errno::ESRCH
            # The process exited between join and kill.
          end
        end
      end
    end
  rescue Timeout::Error, JSON::ParserError, Errno::EPIPE
    raise Invalid
  end

  # Keep layout and data. Never forward script, Alpine expressions, handlers,
  # links, embedded documents, or the worker's CSS/JS as executable content.
  def clean(html)
    fragment = Nokogiri::HTML5.fragment(html)
    state = JSON.parse(fragment.at_css('script#sw-state-data')&.text || '{}')
    fragment.css('script,style,iframe,object,embed,form,link,meta,base,template,.sw-mermaid__controls').remove
    fragment.css('input[type=hidden]').remove
    fragment.css('*').each do |node|
      if node.name == 'canvas'
        config = node['x-init'].to_s[/new Chart\(document\.getElementById\('[^']+'\), (\{.*\})\);/m, 1]
        node['data-chart'] = JSON.generate(JSON.parse(config)) if config
      end
      if node['name'] && state.is_a?(Hash) && state.key?(node['name'])
        value = state[node['name']]
        node['data-initial'] = value.to_s if value.is_a?(String) || [true,false].include?(value)
      end
      node['data-open'] = 'yes' if node['x-data'].to_s.include?('open: true')
      if %w[input select textarea].include?(node.name)
        node['data-key'] = node['name'] if node['name']&.match?(/\A[a-zA-Z_]\w{0,63}\z/)
        node['type'] = 'text' if node.name == 'input' && !%w[text number date checkbox radio range].include?(node['type'])
      end
      node.remove_attribute('title') if node['title'] == 'Interactive on live canvas only'
      node.attribute_nodes.each do |attr|
        if node.namespace&.href == 'http://www.w3.org/2000/svg'
          next if attr.name == 'id' && attr.value.match?(/\Asgr-[a-z0-9-]+\z/i)
          next if %w[marker-start marker-mid marker-end].include?(attr.name) && attr.value.match?(/\Aurl\(#sgr-[a-z0-9-]+\)\z/i)
          next if %w[refX refY markerWidth markerHeight markerUnits orient stroke-dasharray stroke-linecap
                     stroke-linejoin opacity fill-opacity stroke-opacity dx dy font-size font-weight].include?(attr.name)
        end
        next if node.name == 'a' && attr.name == 'data-sw-toc-target' && attr.value.match?(/\A[\w-]+\z/)
        next if node.classes.include?('sw-doc-section-header') && attr.name == 'id' && attr.value.match?(/\A[\w-]+\z/)
        next if %w[input textarea select option].include?(node.name) && %w[type value placeholder rows selected checked data-key data-initial min max step].include?(attr.name)
        next if %w[class style title colspan rowspan data-chart data-open data-sw-mermaid-code].include?(attr.name)
        next if %w[viewBox width height d fill stroke stroke-width x y x1 y1 x2 y2 cx cy r rx ry points transform text-anchor].include?(attr.name)
        attr.remove
      end
      next if node.namespace&.href == 'http://www.w3.org/2000/svg' && %w[defs title desc marker].include?(node.name)
      node.remove unless %w[div section article aside main header footer nav figure figcaption h1 h2 h3 h4 h5 h6 p a span
        strong em b i u s small sub sup mark del ins code pre kbd br hr blockquote ul ol li dl dt dd button
        label input textarea select option details summary table thead tbody tfoot tr th td caption canvas progress svg g path rect circle line text
        tspan ellipse polygon polyline].include?(node.name)
    end
    result = fragment.to_html
    raise Invalid if result.strip.empty?
    result
  end
end
