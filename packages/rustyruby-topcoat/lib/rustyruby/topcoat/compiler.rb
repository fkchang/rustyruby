require "erb"
require "prism"

require_relative "search"
require_relative "procedures"
require_relative "models"
require_relative "migrations"
require_relative "queries"

class RustyRuby::Topcoat::Compiler
  include RustyRuby::Topcoat::Search
  include RustyRuby::Topcoat::Procedures, RustyRuby::Topcoat::Models, RustyRuby::Topcoat::Migrations, RustyRuby::Topcoat::Queries
  TAGS = %i[main article section div span h1 h2 h3 p strong em ul li].freeze
  UI = %i[button card card_header card_title card_description card_content card_footer].freeze
  EVENTS = %i[click mouse_down mouse_up pointer_down pointer_up pointer_cancel
              pointer_enter pointer_leave key_down key_up focus blur].freeze

  attr_reader :uses_computed

  def compile(source, shared_roster: false)
    @shared_roster = shared_roster
    result = Prism.parse(source)
    fail_at(result.errors.first, result.errors.first.message) unless result.success?
    @uses_computed = false
    @components = {}
    @fragments = {}
    @procedures = {}
    classes, declarations = result.value.statements.body.partition { |node| node.is_a?(Prism::ClassNode) }
    parse_models(classes)
    validate_shared_roster if shared_roster
    root = nil
    declarations.each do |node|
      fail_at(node, "expected component, fragment or page") unless call?(node) && node.block.is_a?(Prism::BlockNode)
      arg = args(node).first
      expected = %i[fragment procedure].include?(node.name) ? 2 : 1
      fail_at(node, "invalid declaration arguments") unless args(node).size == expected
      if node.name == :page && arg.is_a?(Prism::StringNode) && arg.unescaped == "/" && !root
        root = node
      elsif %i[component fragment procedure].include?(node.name) && arg.is_a?(Prism::SymbolNode)
        name = arg.unescaped.to_sym
        fail_at(node, "invalid or duplicate component") unless name.match?(/\A[a-z][a-z_0-9]*\z/) &&
          !(@components.key?(name) || (UI + TAGS + %i[home page signal text_input row form_for computed_value]).include?(name))
        @fragments[name] = fragment_parameter(node) if node.name == :fragment
        register_procedure(name, node) if node.name == :procedure
        @components[name] = node
      else
        fail_at(node, "expected a named component or one root page")
      end
    end
    raise ArgumentError, 'missing page "/"' unless root
    components = @components.map { |name, node| component(name, node) }.join("\n")
    @signals = {}
    page = render(body(root))
    models = @models.values.map { |model| rust_model(model) }.join("\n")
    models << %Q(\nmod computed { include!("computed.rs"); }\n) if @uses_computed
    template = ERB.new(File.read(File.join(__dir__, "main.rs.erb")))
    template.result_with_hash(page:, components:, models:, shared_roster:, migrations: shared_roster ? nil : migrations)
  end

  private

  def fail_at(node, message)
    raise ArgumentError, "line #{node.location.start_line}: #{message}"
  end

  def call?(node)
    node.is_a?(Prism::CallNode) && !node.receiver
  end

  def args(node)
    node.arguments&.arguments || []
  end

  def body(node)
    return [] unless node.block
    fail_at(node, "unexpected block parameters") unless node.block.is_a?(Prism::BlockNode) && !node.block.parameters
    fail_at(node, "expected simple statements") if node.block.body && !node.block.body.is_a?(Prism::StatementsNode)
    node.block.body&.body || []
  end

  def component(name, node)
    @signals = {}
    return procedure(name) if @procedures.key?(name)
    return fragment(name, node) if @fragments.key?(name)
    children = body(node).dup
    declarations = []
    while children.first.is_a?(Prism::LocalVariableWriteNode)
      assignment = children.shift
      value = assignment.value
      unless call?(value) && value.name == :signal && args(value).size == 1 && !value.block
        fail_at(assignment, "expected signal(initial_value)")
      end
      key = assignment.name
      fail_at(assignment, "invalid signal name") if @signals.include?(key) || %i[cx signal forwarded].include?(key)
      initial = args(value).first
      @signals[key] = initial
      expression = literal(initial)
      expression += ".to_owned()" if initial.is_a?(Prism::StringNode)
      declarations << "let #{key} = signal(cx, || #{expression});"
    end
    fail_at(node, "expected one root element") unless children.one? && call?(children.first)
    <<~RUST
      #[component]
      async fn #{name}(cx: &Cx, #[default] forwarded: Attributes) -> Result<impl View> {
          #{declarations.join("\n    ")}
          Ok(view! { #{element(children.first, root: true)} })
      }
    RUST
  end

  def literal(node)
    case node
    when Prism::IntegerNode then "#{node.value}i32"
    when Prism::FloatNode then "#{node.value}f64"
    when Prism::TrueNode, Prism::FalseNode then node.slice
    when Prism::StringNode
      rust_string(node.unescaped)
    else fail_at(node, "expected a literal")
    end
  end

  def rust_string(text)
    '"' + text.gsub(/["\\\x00-\x1f]/) { |c| "\\u{#{c.ord.to_s(16)}}" } + '"'
  end

  def read(node)
    fail_at(node, "expected a declared signal") unless node.is_a?(Prism::LocalVariableReadNode) && @signals.include?(node.name)
    "#{node.name}.get()"
  end

  def render(nodes)
    nodes.map do |node|
      if @parameter && parameter?(node)
        "(&#{@parameter})"
      elsif node.is_a?(Prism::CallNode) && node.name == :each
        record_loop(node)
      elsif @item && node.is_a?(Prism::CallNode) && node.receiver
        record_read(node)
      elsif @item && node.is_a?(Prism::UnlessNode)
        unless_field(node)
      elsif call?(node)
        element(node)
      elsif node.is_a?(Prism::StringNode)
        literal(node)
      else
        "$(#{read(node)})"
      end
    end.join("\n")
  end

  def element(node, root: false)
    name = node.name
    return computed_value(node) if name == :computed_value
    return delete_record(node) if name == :delete_record
    return form_for(node) if name == :form_for
    return delete_record(node) if name == :delete_record
    fail_at(node, "procedure requires an event handler") if @procedures.key?(name)
    if @fragments.key?(name) || name == :text_input
      fail_at(node, "wrap the input or fragment in a root element") if root
      return name == :text_input ? text_input(node) : fragment_call(node)
    end
    custom = @components.key?(name)
    fail_at(node, "unknown element #{name}") unless custom || TAGS.include?(name) || UI.include?(name)
    params = args(node).dup
    attrs = params.last.is_a?(Prism::KeywordHashNode) ? params.pop.elements.map { |pair| attribute(pair) } : []
    fail_at(node, "expected one text label") unless params.empty? || (params.one? && params.first.is_a?(Prism::StringNode))
    handlers, children = body(node).partition { |n| call?(n) && n.name.start_with?("on_") }
    if name == :button && params.any? && children.any?
      fail_at(node, "use explicit handlers without a label for nested content") if handlers.any?
      attrs << handler(:click, children, nil)
      children = []
    end
    fail_at(node, "duplicate event") unless handlers.map(&:name).uniq.size == handlers.size
    attrs.concat(handlers.map { |h| event(h) })
    attrs << "(forwarded)" if root
    if custom
      fail_at(node, "component accepts only attributes and handlers") unless params.empty? && children.empty?
      return "#{name}()" if attrs.empty?
      return "#{name}(forwarded: attributes! { #{attrs.join(' ')} })"
    end
    content = render(params + children)
    if UI.include?(name)
      attrs << 'type="button"' if name == :button
      prefix = attrs.empty? ? "" : "attrs: attributes! { #{attrs.join(' ')} }, "
      "#{name}(#{prefix}#{content})"
    else
      "<#{([name] + attrs).join(' ')}>#{content}</#{name}>"
    end
  end

  def attribute(pair)
    fail_at(pair, "expected keyword") unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
    key = pair.key.unescaped
    value = pair.value
    if %w[id class title aria-live].include?(key) && value.is_a?(Prism::StringNode)
      "#{key}=#{literal(value)}"
    elsif %w[hidden disabled].include?(key)
      negate = value.is_a?(Prism::CallNode) && value.name == :!
      ":#{key}=$(#{'!' if negate}#{read(negate ? value.receiver : value)})"
    else
      fail_at(pair, "unsupported attribute #{key}")
    end
  end

  def event(node)
    name = node.name.to_s.delete_prefix("on_").to_sym
    unless EVENTS.include?(name) && args(node).empty? && node.block.is_a?(Prism::BlockNode)
      fail_at(node, "invalid event #{node.name}")
    end
    params = node.block.parameters
    if params && !params.slice.match?(/\A\|[a-z][a-z_0-9]*\|\z/)
      fail_at(node, "expected one event parameter")
    end
    arg = params&.slice&.delete("|")&.to_sym
    fail_at(node, "event shadows signal") if @signals.include?(arg)
    handler(name, node.block.body&.body || [], arg)
  end

  def handler(name, statements, arg)
    raise ArgumentError, "empty #{name} handler" if statements.empty?
    if statements.one? && call?(statements.first) && @procedures.key?(statements.first.name)
      return procedure_handler(statements.first, name)
    end
    actions = statements.map { |n| action(n, arg) }
    code = actions.one? ? actions.first : "{ #{actions.join('; ')}; }"
    "@#{name.to_s.delete('_')}=$(|#{arg ? "#{arg}: Event" : '_e: Event'}| #{code})"
  end

  def action(node, arg)
    if node.is_a?(Prism::CallNode) && node.name == :toggle! && args(node).empty? && !node.block
      current = read(node.receiver || node)
      return "#{node.receiver.name}.set(!#{current})"
    end
    unless (node.is_a?(Prism::LocalVariableWriteNode) || node.is_a?(Prism::LocalVariableOperatorWriteNode)) &&
        @signals.include?(node.name)
      fail_at(node, "handlers must update declared signals")
    end
    value = node.value
    rhs = if arg && value.is_a?(Prism::CallNode) && value.receiver.is_a?(Prism::LocalVariableReadNode) &&
        value.receiver.name == arg && %i[client_x client_y].include?(value.name) && args(value).empty? && !value.block
      "#{arg}.#{value.name}"
    elsif value.is_a?(Prism::LocalVariableReadNode)
      read(value)
    else
      literal(value)
    end
    if node.is_a?(Prism::LocalVariableOperatorWriteNode)
      fail_at(node, "unsupported operator") unless %i[+ -].include?(node.binary_operator)
      rhs = "#{node.name}.get() #{node.binary_operator} #{rhs}"
    end
    "#{node.name}.set(#{rhs})"
  end
end
