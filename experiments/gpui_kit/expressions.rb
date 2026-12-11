require_relative "syntax"

module GpuiSpike
  class Expressions
    include Syntax

    def initialize(compiler, states, receiver: 'self')
      @compiler, @states = compiler, states
      @receiver = receiver
    end

    def read(node)
      case node
      when Prism::StringNode then [:string, "#{quote(node.unescaped)}.to_string()"]
      when Prism::TrueNode then [:bool, 'true']
      when Prism::FalseNode then [:bool, 'false']
      when Prism::InstanceVariableReadNode
        name = node.name.to_s.delete_prefix('@')
        fail_at(node, "unknown state #{name}") unless @states.key?(name)
        type = @states.fetch(name).first
        [type, "#{@receiver}.s_#{name}#{'.clone()' if type == :string}"]
      when Prism::InterpolatedStringNode then interpolation(node)
      when Prism::AndNode, Prism::OrNode
        left, right = boolean(node.left), boolean(node.right)
        [:bool, "(#{left} #{node.is_a?(Prism::AndNode) ? '&&' : '||'} #{right})"]
      when Prism::CallNode then call(node)
      else fail_at(node, "unsupported state expression #{node.type}")
      end
    end

    def boolean(node)
      type, code = read(node)
      fail_at(node, 'expected a boolean condition') unless type == :bool
      code
    end

    def predicate(node)
      return 'true' unless node
      fail_at(node, 'enabled: expects a parameterless lambda') unless node.is_a?(Prism::LambdaNode) && !node.parameters
      statements = node.body
      fail_at(node, 'enabled: expects one expression') unless statements.is_a?(Prism::StatementsNode) && statements.body.one?
      boolean(statements.body.first)
    end

    def assignment(node)
      fail_at(node, 'action expects @state = expression') unless node.is_a?(Prism::InstanceVariableWriteNode)
      name = node.name.to_s.delete_prefix('@')
      fail_at(node, "unknown state #{name}") unless @states.key?(name)
      type, code = read(node.value)
      fail_at(node, "assignment changes #{name}'s type") unless type == @states.fetch(name).first
      "self.s_#{name} = #{code};"
    end

    private

    def call(node)
      fail_at(node, 'unsupported state expression') if !node.receiver || node.block || node.safe_navigation?
      type, left = read(node.receiver)
      if node.name == :! && args(node).empty?
        fail_at(node, '! expects boolean') unless type == :bool
        return [:bool, "!(#{left})"]
      end
      if node.name == :empty? && args(node).empty? && type == :string
        return [:bool, "(#{left}).is_empty()"]
      end
      if %i[== !=].include?(node.name) && args(node).one?
        right_type, right = read(args(node).first)
        fail_at(node, 'comparison types differ') unless type == right_type
        return [:bool, "(#{left} #{node.name} #{right})"]
      end
      fail_at(node, "unsupported state operation #{node.name}")
    end

    def interpolation(node)
      parts = node.parts.map do |part|
        next quote(part.unescaped) + '.to_string()' if part.is_a?(Prism::StringNode)
        fail_at(part, 'interpolation expects one expression') unless part.is_a?(Prism::EmbeddedStatementsNode) && part.statements.body.one?
        "(#{read(part.statements.body.first).last}).to_string()"
      end
      [:string, "vec![#{parts.join(', ')}].join(\"\")"]
    end
  end
end
