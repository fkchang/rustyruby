module RustyRuby::Topcoat::FormLayout
  # Keep the field names on each section. Draft signals and procedure arguments
  # always follow the write declaration, regardless of visual order.
  Layout = Data.define(:labels, :sections) do
    def controls(inputs)
      sections.map do |title, keys|
        controls = keys.map { |key| inputs.fetch(key) }.join("\n")
        title ? "<fieldset><legend>#{title}</legend>#{controls}</fieldset>" : controls
      end.join("\n")
    end
  end

  private

  def form_layout(node, keys)
    parts = body(node).dup
    submit = parts.pop
    unless call?(submit) && submit.name == :submit && !submit.block && args(submit).one? &&
        args(submit).first.is_a?(Prism::StringNode)
      fail_at(node, "expected submit with a label at the end of the form")
    end
    labels = {}
    sections = parts.map do |part|
      title, fields = form_section(part)
      names = fields.map do |field|
        unless call?(field) && field.name == :text_field && !field.block &&
            args(field).size == 2 && args(field).last.is_a?(Prism::StringNode)
          fail_at(field, "expected text_field :field, label")
        end
        key = identifier(args(field).first)
        fail_at(field, "unexpected or repeated field #{key}") unless keys.include?(key) && !labels.key?(key)
        labels[key] = literal(args(field).last)
        key
      end
      [title, names]
    end
    missing = keys - labels.keys
    fail_at(node, "missing form fields: #{missing.join(', ')}") unless missing.empty?
    [Layout.new(labels, sections), literal(args(submit).first)]
  end

  def form_section(node)
    return [nil, [node]] unless call?(node) && node.name == :fieldset
    title = args(node).first
    fields = body(node)
    unless args(node).one? && title.is_a?(Prism::StringNode) && !title.unescaped.strip.empty? && fields.any?
      fail_at(node, "expected a fieldset title and fields")
    end
    [literal(title), fields]
  end
end
