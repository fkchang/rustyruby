# frozen_string_literal: true

require "stream_weaver"
require "slim_graph_r"
require "stream_weaver/org/writer"
require "stream_weaver/org/reader"
require "stream_weaver/canvas/reader"

module FieldGuides
  ROOT = File.expand_path("../docs/field-guides", __dir__)
  module_function

  def run(write:)
    Dir.glob("*.rb", base: ROOT).each do |name|
      source = File.read(File.join(ROOT, name), encoding: "UTF-8")
      org = StreamWeaver::Org::Writer.from_dsl(source)
      destination = File.join(ROOT, name.sub(/\.rb\z/, ".org"))
      abort "Incomplete Org export for #{name}" if org.match?(/streamweaver-raw|STREAMWEAVER_OMITTED|unrecognized component/i)
      if name == "one-rule.rb"
        output(File.join(ROOT, "one-rule.svg"), overtime_map, write)
        org = embed_map(org)
      end
      rebuilt = StreamWeaver::Org::Reader.to_dsl(org)
      abort "Rendering changed after Org export for #{name}" unless render(source) == render(rebuilt)
      output(destination, org, write)
    end
  end

  def output(destination, content, write)
    if write
      File.binwrite(destination, content)
    elsif !File.file?(destination) || File.binread(destination) != content.b
      abort "Outdated #{destination}. Run rake docs:export."
    end
    puts "#{write ? 'Exported' : 'Checked'} #{File.basename(destination)}"
  end

  # Org readers display the saved SVG. StreamWeaver skips the result image
  # and renders the original Mermaid block with zoom and pan controls.
  def embed_map(org)
    header = "#+begin_src mermaid :zoom t"
    abort "Expected one zoomable map" unless org.lines.count { |line| line.chomp == header } == 1
    before, _, rest = org.partition(header)
    body, close, after = rest.partition("#+end_src")
    abort "Missing end of map" if close.empty?
    "#{before}#{header} :file one-rule.svg :exports results#{body}#{close}\n\n#+RESULTS:\n[[file:one-rule.svg]]#{after}"
  end

  def overtime_map
    SlimGraphR.diagram(:architecture, title: "One rule. Three interfaces.", style: :ruby, direction: :right) do
      node :rule, "resource.rb", detail: "Overtime after 35 h", emphasis: true
      node :generation, "Build the apps", detail: "Compile the rule"
      store :db, "SQLite", detail: "Grace worked 36 h"
      node :terminal, "Terminal", detail: "Ratcn"
      node :desktop, "Mac desktop", detail: "GPUI Kit"
      node :web, "Web", detail: "Topcoat"
      flow :rule, :generation
      [:terminal, :desktop, :web].each do |app|
        edge :generation, app
        edge :db, app, dashed: true
      end
    end.to_svg(id: "overtime") + "\n"
  end

  def render(source)
    html = StreamWeaver::Canvas::Reader.render_dsl(source)
    abort "StreamWeaver could not render the guide" if html.include?("DSL error")
    # The renderer assigns a new diagram ID on each pass.
    html.gsub(/sw-mermaid-\d+/, "sw-mermaid-ID")
  end
end
