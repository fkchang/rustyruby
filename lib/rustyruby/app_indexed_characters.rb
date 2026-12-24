# frozen_string_literal: true

module RustyRuby
  module AppIndexedCharacters
    def find_top_level_characters(statements)
      # Required files can contribute other bindings to the same Rust main.
      return if statements.body.any? { |node| node.is_a?(Prism::CallNode) && %i[require require_relative].include?(node.name) }
      find_indexed_characters(statements, {})
    end

    # This storage is private to a single binding. Only direct reads can
    # observe it. In particular, passing the entire array to a helper escapes.
    def find_indexed_characters(statements, bindings)
      return unless statements.is_a?(Prism::StatementsNode)
      statements.body[0...-1].each_with_index do |write, index|
        next unless write.is_a?(Prism::LocalVariableWriteNode) && !bindings.key?(write.name)
        chars = write.value
        next unless chars.is_a?(Prism::CallNode) && chars.name == :chars && !chars.safe_navigation?
        source = chars.receiver
        next unless source.is_a?(Prism::StringNode) || source.is_a?(Prism::LocalVariableReadNode)
        next if @shared_candidates[write]&.include?(write.name)
        next unless indexed_reads_only?(statements, write)
        next if source.is_a?(Prism::LocalVariableReadNode) &&
          statements.body.drop(index + 1).any? { |node| local_reassigned?(node, source.name) }
        @indexed_characters ||= Set.new.compare_by_identity
        @indexed_characters.add(chars)
      end
    end

    # Any unrecognized use needs the ordinary Array representation.
    def indexed_reads_only?(node, write)
      return true if node.equal?(write)
      if node.is_a?(Prism::CallNode) && node.receiver.is_a?(Prism::LocalVariableReadNode) &&
          node.receiver.name == write.name
        return false if node.block || node.safe_navigation?
        return false unless %i[length empty? fetch []].include?(node.name)
        return args(node).all? { |arg| indexed_reads_only?(arg, write) }
      end
      return false if !node.is_a?(Prism::CallNode) && node.respond_to?(:name) && node.name == write.name
      node.compact_child_nodes.all? { |child| indexed_reads_only?(child, write) }
    end

    def indexed_characters(receiver, text)
      @runtime[:indexed_characters] = INDEXED_CHARACTERS
      text = rust_string(receiver.unescaped) if receiver.is_a?(Prism::StringNode)
      [:indexed_chars, "R2rIndexedChars::new(#{text})"]
    end

    def indexed_character_receiver?(call, env)
      call.receiver.is_a?(Prism::LocalVariableReadNode) && env[call.receiver.name] == :indexed_chars
    end

    def indexed_character_lookup(source, index)
      position = array_position("r2r_index", "(#{source}).len()")
      lookup = "(#{position}).and_then(|i| (#{source}).get(i)).map(|c| c.to_string())"
      [[:option, :string], "{ let r2r_index = #{index}; #{lookup} }"]
    end

    # Compare one scalar to the entire other string without building a String.
    # Only swap a literal or an immutable borrow across index evaluation.
    def indexed_character_equality(call, env)
      fetch, other = call.receiver, args(call).first
      if other.is_a?(Prism::CallNode) && (fetch.is_a?(Prism::StringNode) || direct_string_borrow?(fetch, env))
        fetch, other = other, fetch
      end
      return unless fetch.is_a?(Prism::CallNode) && fetch.name == :fetch && args(fetch).one? &&
        indexed_character_receiver?(fetch, env) && !fetch.block && !fetch.safe_navigation?
      return unless other.is_a?(Prism::StringNode) || direct_string_borrow?(other, env)
      text = other.is_a?(Prism::StringNode) ? rust_string(other.unescaped) : var(other.name)
      value = checked_array_fetch(fetch, var(fetch.receiver.name), array_read_index(fetch, env))
      negate = call.name == :!= ? "!" : ""
      [:bool, "{ let r2r_ch = #{value}; #{negate}#{text}.chars().eq([r2r_ch]) }"]
    end

    def direct_string_borrow?(node, env)
      node.is_a?(Prism::LocalVariableReadNode) && env[node.name] == [:ref, :string]
    end

    INDEXED_CHARACTERS = <<~'RUST'
      enum R2rIndexedChars<'a> {
          Ascii(&'a [u8]),
          Unicode(Vec<char>),
      }
      #[allow(dead_code)]
      impl<'a> R2rIndexedChars<'a> {
          fn new(text: &'a str) -> Self {
              if text.is_ascii() { return Self::Ascii(text.as_bytes()); }
              let mut chars = Vec::with_capacity(text.chars().count());
              chars.extend(text.chars());
              Self::Unicode(chars)
          }
          fn len(&self) -> usize {
              match self { Self::Ascii(bytes) => bytes.len(), Self::Unicode(chars) => chars.len() }
          }
          fn is_empty(&self) -> bool { self.len() == 0 }
          fn get(&self, index: usize) -> Option<char> {
              match self {
                  Self::Ascii(bytes) => bytes.get(index).copied().map(char::from),
                  Self::Unicode(chars) => chars.get(index).copied(),
              }
          }
      }
    RUST
  end
end
