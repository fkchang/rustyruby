require 'minitest/autorun'
require_relative 'server'
require_relative 'hosted/canvas_context'

class PanelTest < Minitest::Test
  def test_design_note_uses_the_real_worker
    html = Renderer.new.call(File.read(File.join(__dir__,'direction.rb')))
    doc = Nokogiri::HTML5.fragment(html)
    assert_equal 3, doc.css('svg.sgr-diagram').size
    assert_equal 4, doc.css('[data-sw-toc-target]').size
    doc.css('[data-sw-toc-target]').each { |a| assert doc.at_css("##{a['data-sw-toc-target']}") }
    assert_includes doc.css('svg').last.text, 'Later activity'
    assert_includes doc.css('svg').last.text, 'Review for closure'
    assert_empty doc.css('script,style')
    assert_includes Renderer.diagram_css, 'svg.sgr-diagram'
    assert_includes Renderer.diagram_css, '--sgr-paper'
    doc.css('svg').first(2).each do |svg|
      arrows = svg.css('[marker-end]')
      refute_empty arrows
      arrows.each do |line|
        id = line['marker-end'][/url\(#(.*)\)/,1]
        assert svg.at_css("marker##{id} path"), "missing #{id}"
      end
    end
  end

  def test_only_local_sgr_arrows_survive
    fragment = Renderer.new.clean(<<~HTML)
      <svg><defs><marker id="external" onload="bad()"></marker></defs>
      <line marker-end="url(https://example.org/arrow)" onmouseover="bad()"/>
      <line marker-end="url(#sgr-abc-arrow)"/><script>alert()</script></svg>
    HTML
    assert_includes fragment, 'url(#sgr-abc-arrow)'
    refute_match(/example.org|external|bad\(|script/,fragment)
  end

  def test_preview_markup_is_read_only
    assert_includes Preview.format("puts '<script>'", 'ruby'), 'class="highlight"'
    assert_includes Preview.format("# Hello\n**World**",'markdown'), '<strong>World</strong>'
    assert_includes Preview.format("* Hello\n*World*",'org'), '<b>World</b>'
    ['markdown','org'].each do |mode|
      html = Preview.format(%(<img src="https://example.org/" onerror="bad()">\n<script>alert()</script>),mode)
      refute_match(/<script|<img|<iframe/,html)
    end
    refute_includes Preview.format(%(#+INCLUDE: "#{__FILE__}"),'org'),'class PanelTest'
    assert_includes Preview.format("#+begin_src ruby\nputs 123\n#+end_src",'org'),'class="highlight"'
    assert_includes Preview.format("```ruby\nputs 123\n```",'markdown'),'class="highlight"'
  end

  def test_diagram_instructions_are_selective
    context = CanvasContext.new('/missing/empty.jsonl')
    refute_includes context.reminder('Hello'), 'participant :app'
    assert_includes context.reminder('Draw a system diagram'), 'participant :app'
  end
end
