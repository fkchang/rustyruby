# frozen_string_literal: true

require_relative "local_ownership"

module RustyRuby
  module AppLocalOwnership
    def plan_local_storage(root)
      return if @persistent_locals || @tests || @conversions.entry_point || !@conversions.native_types.empty?
      if root.is_a?(Prism::DefNode)
        return unless root.body.is_a?(Prism::StatementsNode)
        return if root.parameters && root.parameters.requireds != root.parameters.compact_child_nodes
      elsif root.body.any? { |node| node.is_a?(Prism::CallNode) && %i[require require_relative].include?(node.name) }
        return
      end
      @local_storage.merge!(LocalOwnership.new(root, @conversions).plan)
    end

    def borrowed_alias(node, env)
      return unless @local_storage[node] == :borrow && !env.key?(node.name)
      type, source = borrowing(node.value, env)
      return unless type == :string
      env[node.name] = [:ref, :string]
      "let #{var(node.name)}: &str = #{source};"
    end

    def private_array?(write, env)
      return false unless @local_storage[write] == :unique && !env.key?(write.name)
      value = write.value
      value.is_a?(Prism::ArrayNode) || borrowing(value.receiver, env).first == :string
    end

    def borrowed_split(call, env)
      return unless @local_storage[call] == :fields
      separator, limit = args(call)
      iterator = if !separator || (separator.is_a?(Prism::StringNode) && separator.unescaped == " " && !limit)
        %q{text.split(|c: char| matches!(c, '\x09'..='\x0d' | ' ')).filter(|word| !word.is_empty())}
      elsif separator.is_a?(Prism::StringNode) && !["", " "].include?(separator.unescaped) &&
          limit.is_a?(Prism::IntegerNode) && limit.value == -1
        "text.split(#{rust_string(separator.unescaped)})"
      end
      return unless iterator
      text = split_source(call.receiver, env)
      return unless text
      [:borrowed_fields, "{ let text: &str = #{text}; if text.is_empty() { Vec::new() } else { #{iterator}.collect::<Vec<&str>>() } }"]
    end

    def split_source(node, env)
      chomp = node.is_a?(Prism::CallNode)
      type, code = borrowing(chomp ? node.receiver : node, env)
      return unless type == :string
      chomp ? chomp_expression(code, owned: false) : code
    end

    def chomp_expression(code, owned:)
      %Q{{ let s: &str = #{code}; s.strip_suffix("\\r\\n").or_else(|| s.strip_suffix('\\n')).or_else(|| s.strip_suffix('\\r')).unwrap_or(s)#{".to_owned()" if owned} }}
    end

    def local_tally(call, source)
      increment = checked_runtime_value(call, "count.checked_add(1)", "tally count outside i64 range")
      [:local_counts, <<~RUST.strip]
        {
          let mut counts = std::collections::HashMap::new();
          for &word in (#{source}).iter() {
              let count = counts.entry(word).or_insert(0_i64);
              *count = #{increment};
          }
          counts
        }
      RUST
    end

    def local_count_fetch(call, env, source)
      key = args(call).first
      type, code = borrowing(key, env)
      type_mismatch(key, :string, type, context: "hash key") unless type == :string
      lookup = checked_runtime_value(call, "(#{source}).get(r2r_key).copied()", "key not found")
      [:int, "{ let r2r_key: &str = #{code}; #{lookup} }"]
    end
  end
end
