require "prism"
require "open3"
require "tmpdir"
require_relative "contract"

# A deliberately small translator for the discount experiment.
class Proof
  HARNESS = <<~'RUST'
    fn inputs() -> (i64, i64) {
        let cents: i64 = kani::any();
        let percent: i64 = kani::any();
        let p_cents = i128::from(cents);
        let p_percent = i128::from(percent);
        %{requirements}
        (cents, percent)
    }

    #[kani::proof]
    fn tie_reachable() {
        let (cents, percent) = inputs();
        kani::cover!(cents == 1 && percent == 50, "one-cent tie");
    }

    #[kani::proof]
    fn verify_discount() {
        let (cents, percent) = inputs();
        let p_cents = i128::from(cents);
        let p_percent = i128::from(percent);
        let p_result = i128::from(rule_discount(cents, percent));
        %{guarantees}
    }
  RUST

  def initialize(source, policy = "policy.rb")
    @source = source
    @policy = policy
    @contract = Contract.new(source, policy)
    unless @contract.name == :discount && @contract.parameters == [:cents, :percent]
      raise ArgumentError, "expected discount(cents, percent)"
    end
  end

  def generate
    proof = harness
    Dir.mktmpdir do |dir|
      input = File.join(dir, "example.rb")
      # A call forces specialization of the otherwise unused Ruby method.
      File.write(input, File.read(@source) + "\nputs discount(1, 50)\n")
      compiler = File.expand_path("../../bin/rustyrb", __dir__)
      rust, errors, status = Open3.capture3(RbConfig.ruby, compiler, "emit", input)
      raise errors unless status.success?
      rust + "\n" + proof
    end
  end

  def harness
    requires = []
    ensures = []
    clauses.each do |node|
      if declaration?(node, :requires, Prism::StringNode)
        requires << "kani::assume(#{predicate(node)});"
      elsif declaration?(node, :ensures, Prism::StringNode)
        label = "#{File.basename(@policy)}:#{node.location.start_line} #{node.arguments.arguments.first.unescaped}"
        ensures << "assert!(#{predicate(node)}, \"{}\", #{label.dump});"
      else
        unsupported(node)
      end
    end
    format(HARNESS, requirements: requires.join("\n    "), guarantees: ensures.join("\n    "))
  end

  private

  def clauses
    tree = Prism.parse_file(@policy)
    raise ArgumentError, tree.errors.map(&:message).join("\n") unless tree.success?
    statements = tree.value.statements.body
    root = statements.first
    unsupported(root) unless statements.one? && declaration?(root, :contract, Prism::SymbolNode) &&
      root.block.parameters.nil?
    root.block.body.body
  end

  def declaration?(node, name, type)
    node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == name &&
      node.arguments&.arguments&.size == 1 && node.arguments.arguments.first.is_a?(type) &&
      node.block.is_a?(Prism::BlockNode) && node.block.body.is_a?(Prism::StatementsNode)
  end

  def parameter_names(node)
    params = node.block.parameters
    unsupported(node) unless params.is_a?(Prism::BlockParametersNode) && params.locals.empty? &&
      params.parameters.compact_child_nodes.all?(Prism::RequiredParameterNode)
    params.parameters.requireds.map(&:name)
  end

  def predicate(node)
    names = parameter_names(node)
    *bindings, value = node.block.body.body
    lines = bindings.map do |binding|
      unsupported(binding) unless binding.is_a?(Prism::LocalVariableWriteNode) && !names.include?(binding.name)
      rhs = expression(binding.value, names)
      names << binding.name
      "let p_#{binding.name} = #{rhs};"
    end
    return expression(value, names) if lines.empty?
    lines << expression(value, names)
    "{ #{lines.join(' ')} }"
  end

  def expression(node, names)
    case node
    when Prism::IntegerNode
      "#{node.value}_i128"
    when Prism::LocalVariableReadNode
      unsupported(node) unless names.include?(node.name)
      "p_#{node.name}"
    when Prism::AndNode
      "(#{expression(node.left, names)} && #{expression(node.right, names)})"
    when Prism::CallNode
      call_expression(node, names)
    else
      unsupported(node)
    end
  end

  def call_expression(node, names)
    unsupported(node) if node.block || node.safe_navigation? || !node.receiver
    left = expression(node.receiver, names)
    args = node.arguments&.arguments || []
    if node.name == :between? && args.size == 2
      "(#{left} >= #{expression(args.first, names)} && #{left} <= #{expression(args.last, names)})"
    elsif %i[* - + > >= < <= ==].include?(node.name) && args.one?
      "(#{left} #{node.name} #{expression(args.first, names)})"
    else
      unsupported(node)
    end
  end

  def unsupported(node)
    raise ArgumentError, "#{@policy}:#{node.location.start_line} unsupported contract syntax: #{node.slice}"
  end
end

if $PROGRAM_NAME == __FILE__
  abort "usage: ruby proof.rb SOURCE.rb [POLICY.rb]" unless (1..2).cover?(ARGV.size)
  print Proof.new(*ARGV).generate
end
