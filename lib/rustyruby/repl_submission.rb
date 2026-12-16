require_relative "repl_source"

module RustyRuby
  # Private, versioned result locals let _ change type without rewriting past work.
  class ReplSubmission
    PREFIX = "__r2r_repl_result_"

    attr_reader :mapped_source

    def initialize(history, previous, sequence, origins: [])
      @history, @previous = history, previous&.to_s
      @result = "#{PREFIX}#{sequence}"
      @origins, @number = origins, sequence
    end

    def prepare(input)
      @mapped_source = ReplSource.new(@history, @origins, input, @number)
      source = @mapped_source.text
      parsed = parse(source)
      fresh = parsed.value.statements.body.select { |node| node.location.start_offset >= @history.bytesize }
      return [@history, nil, @origins] if fresh.empty?
      replacements = []
      walk(parsed.value) do |node, depth|
        next if node.location.start_offset < @history.bytesize
        if node.respond_to?(:name) && node.name.to_s.start_with?(PREFIX)
          raise Unsupported, "names beginning #{PREFIX} are reserved for REPL results"
        end
        if (node.is_a?(Prism::LocalVariableWriteNode) || node.is_a?(Prism::LocalVariableOperatorWriteNode) || node.is_a?(Prism::LocalVariableOrWriteNode) || node.is_a?(Prism::LocalVariableAndWriteNode) || node.is_a?(Prism::DefNode)) && node.name == :_
          raise Unsupported, "_ is reserved for the last successful REPL result"
        end
        # A previous wildcard pattern makes Prism parse _ as a local.
        # Keep block parameters named _ and method locals independent.
        if (node.is_a?(Prism::LocalVariableReadNode) && node.name == :_ && node.depth == depth) ||
            (node.is_a?(Prism::CallNode) && !node.receiver && node.name == :_ && !node.arguments && !node.block)
          replacements << [node.location.start_offset, node.location.length, @previous || "nil"]
        end
      end
      replacements.sort_by(&:first).reverse_each do |offset, length, value|
        @mapped_source.replace(offset, length, value)
      end
      source = @mapped_source.text
      last = parse(source).value.statements.body.last
      case last
      when Prism::LocalVariableWriteNode, Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode
        @mapped_source.append("#{@result} = #{last.name}\n", at: last.location.start_offset)
      when Prism::DefNode
        @mapped_source.append("#{@result} = #{last.name.inspect}\n", at: last.location.start_offset)
      when Prism::ConstantWriteNode
        @mapped_source.append("#{@result} = #{last.name.inspect}\n", at: last.location.start_offset)
      when Prism::ClassNode
        member = last.body&.body&.last
        value = if member.is_a?(Prism::DefNode)
          member.name.inspect
        elsif member.is_a?(Prism::CallNode) && %i[attr_reader attr_writer attr_accessor].include?(member.name)
          names = (member.arguments&.arguments || []).flat_map do |arg|
            next [] unless arg.is_a?(Prism::SymbolNode)
            reader = arg.unescaped.to_sym.inspect
            writer = "#{arg.unescaped}=".to_sym.inspect
            case member.name
            when :attr_reader then [reader]
            when :attr_writer then [writer]
            else [reader, writer]
            end
          end
          "[#{names.join(', ')}]"
        else
          "nil"
        end
        @mapped_source.append("#{@result} = #{value}\n", at: last.location.start_offset)
      when Prism::WhileNode, Prism::UntilNode, Prism::MultiWriteNode
        @mapped_source.append("#{@result} = nil\n", at: last.location.start_offset)
      else
        if last.is_a?(Prism::CallNode) && (last.name == :<< || (last.name == :each && last.block))
          raise Unsupported, "collection operation requires a receiver" unless last.receiver
          capture_receiver(last)
        else
          offset, length = last.location.start_offset, last.location.length
          prefix = "#{@result} = ("
          origins = Array.new(prefix.bytesize, @mapped_source.origins[offset]) +
            @mapped_source.origins[offset, length] + [@mapped_source.origins[offset + length - 1]]
          @mapped_source.replace(offset, length, "#{prefix}#{last.slice})", origins: origins)
        end
      end
      [@mapped_source.text, @result.to_sym, @mapped_source.origins]
    end

    private

    def capture_receiver(last)
      receiver = "#{@result}_receiver"
      start, length = last.location.start_offset, last.location.length
      receiver_start = last.receiver.location.start_offset
      receiver_length = last.receiver.location.length
      origin = @mapped_source.origins[receiver_start]
      call = last.slice.b
      call_origins = @mapped_source.origins[start, length].dup
      offset = receiver_start - start
      call[offset, receiver_length] = receiver.b
      call_origins[offset, receiver_length] = Array.new(receiver.bytesize, origin)
      prefix = "#{receiver} = "
      middle, suffix = if last.name == :each
        ["\n#{@result} = (", ")"]
      else
        ["\n", "\n#{@result} = #{receiver}"]
      end
      origins = Array.new(prefix.bytesize, origin) +
        @mapped_source.origins[receiver_start, receiver_length] + Array.new(middle.bytesize, origin) +
        call_origins + Array.new(suffix.bytesize, @mapped_source.origins[start + length - 1])
      replacement = "#{prefix}#{last.receiver.slice}#{middle}#{call.force_encoding(Encoding::UTF_8)}#{suffix}"
      @mapped_source.replace(start, length, replacement, origins: origins)
    end

    def parse(source)
      parsed = Prism.parse(source)
      unless parsed.errors.empty?
        error = parsed.errors.first
        raise Unsupported.new(error.message, path: "session", line: error.location.start_line, offset: error.location.start_offset, kind: :syntax)
      end
      parsed
    end

    def walk(node, depth = 0, &block)
      yield node, depth
      depth = nil if node.is_a?(Prism::DefNode) || node.is_a?(Prism::ClassNode)
      depth += 1 if depth && node.is_a?(Prism::BlockNode)
      node.compact_child_nodes.each { |child| walk(child, depth, &block) }
    end
  end
end
