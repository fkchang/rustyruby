require 'cgi'
require 'nokogiri'
require 'rouge'
require 'org-ruby'
require 'kramdown'
require 'kramdown-parser-gfm'

# Modal content is rendered in the trusted workspace, unlike the opaque
# canvas frame. Rebuild inert markup and retain no supplied attributes.
module Preview
  TAGS = %w[h1 h2 h3 h4 h5 h6 p b strong em i u s del sup sub pre code
            span kbd ul ol li blockquote dl dt dd table thead tbody tr th td].freeze
  module_function

  def format(text, mode)
    raise ArgumentError unless text.is_a?(String) && text.bytesize <= 256_000
    return ruby(text) if mode == 'ruby'
    html = case mode
           when 'markdown'
             Kramdown::Document.new(text, input: 'GFM', syntax_highlighter: nil).to_html
           when 'org'
             Orgmode::Parser.new(text, allow_include_files: false, skip_syntax_highlight: true).to_html
           else raise ArgumentError
           end
    doc = Nokogiri::HTML5.fragment(html)
    doc.css('style,script,iframe,template,svg,math').remove
    doc.children.map { |node| safe(node) }.join
  end

  def ruby(text)
    code = Rouge::Formatters::HTML.new.format(Rouge::Lexers::Ruby.lex(text))
    %(<pre class="highlight"><code>#{code}</code></pre>)
  end

  def safe(node)
    return CGI.escapeHTML(node.text) if node.text?
    return '' unless node.element?
    return "<#{node.name}>" if %w[hr br].include?(node.name)
    if node.name == 'pre' && (node['lang'] == 'ruby' || node.at_css('code.language-ruby,code.language-rb'))
      return ruby(node.text)
    end
    content = node.children.map { |child| safe(child) }.join
    TAGS.include?(node.name) ? "<#{node.name}>#{content}</#{node.name}>" : content
  end
end
