require "open3"
require "prism"
require "tmpdir"
require_relative "state_contract"

class ArrayProof
  COMPILER = File.expand_path("../../../bin/rustyrb", __dir__)
  POLICY = File.join(__dir__, "policy.rb")

  HARNESS = <<~'RUST'
    #[kani::proof]
    #[kani::unwind(5)]
    fn verify_%{shape}() {
        let seed: i64 = kani::any();
        let other: i64 = %{other};
        let value: i64 = kani::any();
        let shared = %{shared};
        let before_left = (1_i64, seed);
        let before_right = (1_i64, other);
        let out = rule_%{shape}(%{arguments});
        assert!(out.len() == 5 && out[0] == 1 && out[2] == 1, "singleton observations");
        let after_left = (out[0], out[1]);
        let after_right = (out[2], out[3]);
        let result = out[4];
        %{assertions}
    }
  RUST

  def initialize(source, policy = POLICY)
    @contract = StateContract.new(source, policy)
    @policy = policy
    @program = File.read(source) + "\n" + File.read(File.join(__dir__, "calls.rb"))
  end

  def execute(calls, command)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "example.rb")
      File.write(path, "#{@program}\n#{calls}\n")
      out, errors, status = Open3.capture3(RbConfig.ruby, COMPILER, command, path)
      raise errors unless status.success?
      out
    end
  end

  def generate
    rust = execute("puts shared(1, 2), distinct(1, 1, 2)", "emit")
    rust + "\nuse std::convert::TryFrom;\n" + harness("shared") + harness("distinct")
  end

  private

  def harness(shape)
    shared = shape == "shared"
    format(HARNESS, shape: shape, shared: shared, other: shared ? "seed" : "kani::any()",
           arguments: shared ? "seed, value" : "seed, other, value",
           assertions: assertions.join("\n    "))
  end

  def assertions
    statements = Prism.parse_file(@policy).value.statements.body
    root = statements.first
    unsupported(root) unless statements.one? && declaration?(root, :contract, Prism::SymbolNode)
    nodes = root.block.body.body
    unsupported(root) unless nodes.size == @contract.guarantees.size
    nodes.zip(@contract.guarantees).map do |node, rule|
      unsupported(node) unless declaration?(node, :ensures, Prism::StringNode)
      label = "#{File.basename(@policy)}:#{node.location.start_line} #{rule.description}"
      "assert!(#{expression(node.block.body)}, \"{}\", #{label.dump});"
    end
  end

  def declaration?(node, name, type)
    node.is_a?(Prism::CallNode) && node.name == name && !node.receiver &&
      node.arguments&.arguments&.size == 1 && node.arguments.arguments.first.is_a?(type) &&
      node.block.is_a?(Prism::BlockNode) && node.block.body.is_a?(Prism::StatementsNode)
  end

  # A singleton is represented by (length, first). The harness checks the shape.
  def expression(node)
    case node
    when Prism::StatementsNode then return expression(node.body.first) if node.body.one?
    when Prism::ParenthesesNode then return expression(node.body)
    when Prism::IfNode then return conditional(node)
    when Prism::LocalVariableReadNode then return node.name.to_s if %i[value result].include?(node.name)
    when Prism::ArrayNode then return "(1_i64, #{expression(node.elements.first)})" if node.elements.one?
    when Prism::CallNode then return call_expression(node)
    end
    unsupported(node)
  end

  def conditional(node)
    unsupported(node) unless node.subsequent.is_a?(Prism::ElseNode)
    condition = expression(node.predicate)
    positive = expression(node.statements)
    negative = expression(node.subsequent.statements)
    "(if #{condition} { #{positive} } else { #{negative} })"
  end

  def call_expression(node)
    unsupported(node) if node.block || node.safe_navigation? || !node.receiver
    if node.name == :== && node.arguments&.arguments&.one?
      return "#{expression(node.receiver)} == #{expression(node.arguments.arguments.first)}"
    end
    unsupported(node) if node.arguments
    return "#{expression(node.receiver)}.1" if node.name == :first
    unsupported(node) unless node.receiver.is_a?(Prism::LocalVariableReadNode)
    state = node.receiver.name
    return "shared" if state == :before && node.name == :shared?
    return "#{state}_#{node.name}" if %i[before after].include?(state) && %i[left right].include?(node.name)
    unsupported(node)
  end

  def unsupported(node)
    raise ArgumentError, "#{@policy}:#{node.location.start_line} unsupported state expression: #{node.slice}"
  end
end

print ArrayProof.new(ARGV.fetch(0)).generate if $PROGRAM_NAME == __FILE__
