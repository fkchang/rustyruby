# frozen_string_literal: true

require "set"

module RustyRuby
  # A closed subset. Unrecognized operations are never evidence of purity.
  class Effects
    STRUCTURE = %i[statements_node arguments_node integer_node float_node string_node symbol_node
      true_node false_node nil_node local_variable_read_node local_variable_write_node
      if_node unless_node else_node and_node or_node return_node parentheses_node
      block_node block_parameters_node parameters_node required_parameter_node local_variable_operator_write_node
      array_node hash_node assoc_node interpolated_string_node embedded_statements_node].freeze
    VALUE_CALLS = %i[+ - * / % ** -@ +@ > >= < <= == != ! zero? positive? negative? even? odd?
      length size empty? nil? abs round to_i to_f to_s strip downcase upcase start_with? end_with?
      include? fetch [] sum first last min max chars split join chomp tr delete_prefix].freeze
    OUTPUT = %i[puts print warn p].freeze
    CONSTANTS = {File: :filesystem, Dir: :filesystem, ENV: :environment, ARGV: :arguments,
      STDIN: :input, STDOUT: :output, STDERR: :output, Time: :clock, Date: :clock,
      Process: :process, Random: :random, Parallel: :parallel}.freeze

    attr_reader :methods, :examples, :helpers

    def initialize
      @resolved = {}.compare_by_identity
      @assertions = {}.compare_by_identity
      @methods = {}
      @examples = []
    end

    def resolve(call, key, method)
      @resolved[call] = [key, method]
    end

    def describe(key, node)
      @methods[key] = simple_parameters?(node) && node.body ? analyze([node.body]).first : [:unknown]
    end

    def assertion(*nodes)
      nodes.each { |node| @assertions[node] = true }
    end

    def example(statements)
      @examples << analyze(statements)
    end

    # Generated definitions begin with test functions. Only split off helpers
    # when all remaining definitions are the runtime and ordinary functions.
    def layout(functions, runtime_count, simple)
      @helpers = functions if simple && functions.all?(Symbol)
      @runtime_count = runtime_count
    end

    def simple?(compiled)
      @helpers && compiled.dependencies.empty? &&
        compiled.definitions.size == @examples.size + @runtime_count + @helpers.size
    end

    private

    def analyze(nodes)
      effects = Set.new
      calls = Set.new
      pending = nodes.dup
      until pending.empty?
        node = pending.pop
        pending.concat(node.compact_child_nodes)
        case node
        when Prism::CallNode
          next if @assertions[node]
          if (binding = @resolved[node])
            key, method = binding
            if calls.add?(key)
              pending << method.body if method.body
              effects << :unknown unless simple_parameters?(method)
            end
          else
            effect = builtin(node)
            effects << effect if effect
          end
        when Prism::ConstantReadNode
          effects << CONSTANTS.fetch(node.name, :unknown)
        else
          effects << :unknown unless STRUCTURE.include?(node.type)
        end
      end
      [effects.to_a.sort, calls.to_a]
    end

    def simple_parameters?(method)
      params = method.parameters
      !params || params.compact_child_nodes.all? { |p| p.is_a?(Prism::RequiredParameterNode) }
    end

    def builtin(call)
      if call.receiver
        return CONSTANTS.fetch(call.receiver.name, :unknown) if call.receiver.is_a?(Prism::ConstantReadNode)
        return if call.name == :each && call.block.is_a?(Prism::BlockNode)
        return if VALUE_CALLS.include?(call.name) && !call.block
      else
        return :output if OUTPUT.include?(call.name)
        return :random if %i[rand srand].include?(call.name)
        return :input if %i[gets readline].include?(call.name)
      end
      :unknown
    end
  end
end
