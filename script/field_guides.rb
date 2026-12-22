# frozen_string_literal: true

require "stream_weaver"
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
      rebuilt = StreamWeaver::Org::Reader.to_dsl(org)
      abort "Rendering changed after Org export for #{name}" unless render(source) == render(rebuilt)
      if write
        File.write(destination, org)
      elsif !File.file?(destination) || File.binread(destination) != org.b
        abort "Outdated #{destination}. Run rake docs:export."
      end
      puts "#{write ? 'Exported' : 'Checked'} #{File.basename(destination)}"
    end
  end

  def render(source)
    html = StreamWeaver::Canvas::Reader.render_dsl(source)
    abort "StreamWeaver could not render the guide" if html.include?("DSL error")
    # The renderer assigns a new diagram ID on each pass.
    html.gsub(/sw-mermaid-\d+/, "sw-mermaid-ID")
  end
end
