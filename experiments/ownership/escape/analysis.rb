# frozen_string_literal: true

require "set"

module EscapeStudy
  # Analyze the original Prism nodes so a lowering decision is specific to
  # one definition. Treat all branches as reachable and reject shadowing.
  class Analysis
    READS = %i[length empty? start_with? end_with? include? == != chars split chomp].freeze
    INLINE = %i[each each_line with_index each_with_index times].freeze
    WRITES = [Prism::LocalVariableWriteNode, Prism::LocalVariableTargetNode,
              Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableOrWriteNode,
              Prism::LocalVariableAndWriteNode, Prism::RequiredParameterNode].freeze

    def initialize(methods, interprocedural: true)
      @methods = methods
      @interprocedural = interprocedural
      @scopes = {}
      @summaries = {}
    end

    def scope(method)
      return unless @methods[method.name].equal?(method) && method.body.is_a?(Prism::StatementsNode)
      params = method.parameters
      return if params && params.requireds != params.compact_child_nodes
      @scopes[method] ||= Scope.new(method, self)
    end

    def reads_argument?(call, position)
      return false if call.block || call.safe_navigation?
      return %i[include? == != start_with? end_with?].include?(call.name) if call.receiver
      method = @methods[call.name] if @interprocedural
      return false unless method && method.parameters
      params = method.parameters.requireds
      return false unless params == method.parameters.compact_child_nodes && params[position]
      key = [method, position]
      return @summaries[key] if @summaries.key?(key)
      @summaries[key] = false # recursive edge
      @summaries[key] = scope(method)&.read_only?(params[position].name) || false
    end

    class Scope
      def initialize(method, analysis)
        @analysis = analysis
        @parents = {}.compare_by_identity
        @definitions = Hash.new { |h, key| h[key] = [] }
        @reads = Hash.new { |h, key| h[key] = [] }
        @captured = Set.new
        visit(method, nil, false)
      end

      def visit(node, parent, captured)
        @parents[node] = parent
        captured ||= node.is_a?(Prism::BlockNode) && !(parent.is_a?(Prism::CallNode) && INLINE.include?(parent.name))
        if node.is_a?(Prism::LocalVariableReadNode)
          @reads[node.name] << node
          @captured.add(node.name) if captured
        elsif WRITES.any? { |kind| node.is_a?(kind) }
          @definitions[node.name] << node
        end
        node.compact_child_nodes.each { |child| visit(child, node, captured) }
      end

      def stable?(name)
        @definitions[name].one? && !@captured.include?(name)
      end

      def read_only?(name)
        stable?(name) && @reads[name].all? { |use| observed?(use) }
      end

      def observed?(use)
        parent = @parents[use]
        if parent.is_a?(Prism::ArgumentsNode)
          call = @parents[parent]
          return false unless call.is_a?(Prism::CallNode)
          return @analysis.reads_argument?(call, parent.arguments.index(use))
        end
        receiver?(parent, use) && READS.include?(parent.name) && !parent.block
      end

      def borrowed_source?(node)
        node.is_a?(Prism::LocalVariableReadNode) && stable?(node.name)
      end

      def borrow_alias?(write)
        discarded?(write) && borrowed_source?(write.value) && read_only?(write.name)
      end

      def unique_array?(write)
        local_consumers?(write) do |_, reader|
          next false if reader.block
          next true if %i[length empty? include? join].include?(reader.name)
          %i[<< push].include?(reader.name) && discarded?(reader)
        end
      end

      def move_at_return?(node)
        borrowed_source?(node) && @definitions[node.name].first.is_a?(Prism::LocalVariableWriteNode)
      end

      def split_borrowed?(call)
        parent = @parents[call]
        return each_loop?(parent, call) if parent.is_a?(Prism::CallNode)
        local_consumers?(parent) { |use, reader| split_reader?(use, reader) }
      end

      private

      def discarded?(node)
        statements = @parents[node]
        return false unless statements.is_a?(Prism::StatementsNode)
        return true unless statements.body.last.equal?(node)
        branch = @parents[statements]
        return discarded?(branch) if branch.is_a?(Prism::IfNode) || branch.is_a?(Prism::UnlessNode)
        branch.is_a?(Prism::BlockNode) && @parents[branch].name == :each
      end

      def local_consumers?(write)
        return false unless write.is_a?(Prism::LocalVariableWriteNode) && stable?(write.name) && discarded?(write)
        @reads[write.name].any? && @reads[write.name].all? do |use|
          reader = @parents[use]
          receiver?(reader, use) && yield(use, reader)
        end
      end

      def receiver?(call, use)
        call.is_a?(Prism::CallNode) && call.receiver.equal?(use) && !call.safe_navigation?
      end

      def each_loop?(call, use)
        receiver?(call, use) && call.name == :each && call.block.is_a?(Prism::BlockNode) &&
          !call.arguments && discarded?(call)
      end

      def fetch?(call)
        call.name == :fetch && !call.block && call.arguments&.arguments&.one?
      end

      def split_reader?(use, call)
        return true if each_loop?(call, use)
        return observed?(call) if fetch?(call)
        return false unless call.name == :tally && !call.arguments && !call.block
        local_consumers?(@parents[call]) { |_, lookup| fetch?(lookup) }
      end
    end
  end
end
