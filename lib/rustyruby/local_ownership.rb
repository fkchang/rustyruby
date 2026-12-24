# frozen_string_literal: true

require "set"

module RustyRuby
  # A plan is keyed by Prism node identity, never just by the spelling of a
  # variable. Consider all branches reachable and give up on shadowed names.
  class LocalOwnership
    WRITES = [Prism::LocalVariableWriteNode, Prism::LocalVariableTargetNode,
              Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableOrWriteNode,
              Prism::LocalVariableAndWriteNode, Prism::RequiredParameterNode].freeze
    STRING_READS = %i[length empty? start_with? end_with? include? == != chars split chomp].freeze

    def initialize(root, conversions)
      @root = root
      @conversions = conversions
      @parents = {}.compare_by_identity
      @definitions = Hash.new { |h, k| h[k] = [] }
      @reads = Hash.new { |h, k| h[k] = [] }
      @captured = Set.new
      @splits = Set.new.compare_by_identity
    end

    def plan
      visit(@root, nil, false)
      return {} if @rewrite
      choices = {}.compare_by_identity
      @definitions.each_value do |writes|
        write = writes.first
        next unless writes.one? && write.is_a?(Prism::LocalVariableWriteNode) && discarded?(write)
        choices[write] = :borrow if borrow_alias?(write)
        choices[write] = :unique if private_array?(write)
      end
      @splits.each { |call| choices[call] = :fields if borrow_fields?(call) }
      tail = @root.body.body.last if @root.is_a?(Prism::DefNode)
      choices[tail] = :move if stable_local?(tail) && @definitions[tail.name].first.is_a?(Prism::LocalVariableWriteNode)
      choices
    end

    private

    def visit(node, parent, captured)
      return if node.is_a?(Prism::DefNode) && !node.equal?(@root)
      @parents[node] = parent
      captured ||= node.is_a?(Prism::BlockNode) && !inline_loop?(parent)
      if node.is_a?(Prism::LocalVariableReadNode)
        @reads[node.name] << node
        @captured.add(node.name) if captured
      elsif WRITES.any? { |kind| node.is_a?(kind) }
        @definitions[node.name] << node
      elsif node.is_a?(Prism::CallNode)
        @rewrite ||= @conversions.statement_rewrite?(node)
        @splits << node if node.name == :split && node.receiver && !node.block && !node.safe_navigation?
      end
      node.compact_child_nodes.each { |child| visit(child, node, captured) }
    end

    def inline_loop?(call)
      return false unless call.is_a?(Prism::CallNode) && call.receiver && !call.safe_navigation?
      return false unless discarded?(call)
      return call.receiver.is_a?(Prism::IntegerNode) if call.name == :times
      call.name == :each && !call.arguments
    end

    def stable_local?(node)
      node.is_a?(Prism::LocalVariableReadNode) && @definitions[node.name].one? && !@captured.include?(node.name)
    end

    def discarded?(node)
      statements = @parents[node]
      return false unless statements.is_a?(Prism::StatementsNode)
      return true if statements.equal?(@root) || !statements.body.last.equal?(node)
      branch = @parents[statements]
      return discarded?(branch) if branch.is_a?(Prism::IfNode) || branch.is_a?(Prism::UnlessNode)
      branch.is_a?(Prism::BlockNode) && inline_loop?(@parents[branch])
    end

    def receiver_call(use)
      parent = @parents[use]
      parent if parent.is_a?(Prism::CallNode) && parent.receiver.equal?(use) && !parent.safe_navigation?
    end

    def consumers?(write)
      return false if @captured.include?(write.name)
      reads = @reads[write.name]
      reads.any? && reads.all? do |use|
        call = receiver_call(use)
        call && yield(call)
      end
    end

    def borrow_alias?(write)
      stable_local?(write.value) && consumers?(write) { |call| string_read?(call) }
    end

    def string_read?(call)
      call && !call.block && STRING_READS.include?(call.name)
    end

    def private_array?(write)
      value = write.value
      return false unless value.is_a?(Prism::ArrayNode) || @splits.include?(value)
      consumers?(write) do |call|
        next false if call.block
        next true if %i[length empty? include? join].include?(call.name)
        %i[<< push].include?(call.name) && discarded?(call)
      end
    end

    def borrow_fields?(split)
      text = split.receiver
      if text.is_a?(Prism::CallNode) && text.name == :chomp && !text.block && !text.arguments && !text.safe_navigation?
        text = text.receiver
      end
      return false unless stable_local?(text)
      return true if each_statement?(receiver_call(split))
      local_result?(split) do |call|
        each_statement?(call) || (fetch?(call) && string_read?(receiver_call(call))) || private_tally?(call)
      end
    end

    def each_statement?(call)
      call && call.name == :each && call.block.is_a?(Prism::BlockNode) && !call.arguments && discarded?(call)
    end

    def local_result?(call, &check)
      write = @parents[call]
      write.is_a?(Prism::LocalVariableWriteNode) && discarded?(write) &&
        @definitions[write.name].one? && consumers?(write, &check)
    end

    def fetch?(call)
      call.name == :fetch && !call.block && call.arguments&.arguments&.one?
    end

    def private_tally?(call)
      call.name == :tally && !call.block && !call.arguments && local_result?(call) { |lookup| fetch?(lookup) }
    end
  end
end
