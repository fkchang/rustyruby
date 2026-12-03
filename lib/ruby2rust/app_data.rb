module Ruby2Rust
  # Lowering for the small, typed collection and input subset used by scripts.
  # The host handles local bindings, records, arithmetic, and control flow.
  module AppData
    def data_expr(node, env)
      if node.is_a?(Prism::ConstantReadNode) && node.name == :ARGV
        return [[:vec, :string], 'std::env::args().skip(1).collect::<Vec<String>>()']
      end
      return nil unless node.is_a?(Prism::CallNode)

      receiver = node.receiver
      values = args(node)
      case node.name
      when :chomp
        return nil unless receiver && values.empty? && !node.block
        type, code = borrowing(receiver, env)
        reject(node, 'chomp requires a String') unless type == :string
        [:string, "{ let r2r_s = #{code}; r2r_s.strip_suffix(\"\\r\\n\").or_else(|| r2r_s.strip_suffix('\\n')).or_else(|| r2r_s.strip_suffix('\\r')).unwrap_or(r2r_s).to_owned() }"]
      when :split
        return nil unless receiver && !node.block
        reject(node, 'split requires "," and limit -1') unless
          values.length == 2 && values[0].is_a?(Prism::StringNode) &&
          values[0].unescaped == ',' && values[1].is_a?(Prism::IntegerNode) && values[1].value == -1
        type, code = borrowing(receiver, env)
        reject(node, 'split requires a String') unless type == :string
        separator = rust_string(values[0].unescaped)
        [[:vec, :string], "{ let r2r_text = #{code}; if r2r_text.is_empty() { Vec::new() } else { r2r_text.split(#{separator}).map(str::to_owned).collect::<Vec<String>>() } }"]
      when :[], :fetch
        return nil unless receiver && !node.block
        if node.name == :fetch && values.length == 2
          index, fallback = values
          reject(index, 'expected a nonnegative integer index') unless index.is_a?(Prism::IntegerNode) && (0..2**31-1).cover?(index.value)
          type, code = borrowing(receiver, env)
          other_type, other = owned(fallback, env)
          reject(node, 'fetch default must match array element type') unless type == [:vec, other_type]
          return [other_type, "(#{code}).get(#{index.value}).cloned().unwrap_or(#{other})"]
        end
        reject(node, 'array index must be a nonnegative integer literal') unless
          values.length == 1 && values[0].is_a?(Prism::IntegerNode) && values[0].value >= 0
        type, code = borrowing(receiver, env)
        reject(node, 'indexing requires an Array') unless type.is_a?(Array) && type[0] == :vec
        if node.name == :[]
          reject(node, 'array [] may return nil; use fetch after a length guard')
        end
        [[:ref, type[1]], "(#{code}).get(#{values[0].value}).expect(\"array index outside checked bounds\")"]
      when :length
        return nil unless receiver && values.empty? && !node.block
        type, code = borrowing(receiver, env)
        reject(node, 'length requires an Array or String') unless type == :string || (type.is_a?(Array) && type[0] == :vec)
        count = type == :string ? "(#{code}).chars().count()" : "(#{code}).len()"
        [:int, "i64::try_from(#{count}).expect(\"length outside i64 range\")"]
      when :empty?
        return nil unless receiver && values.empty? && !node.block
        type, code = borrowing(receiver, env)
        reject(node, 'empty? requires an Array or String') unless type == :string || (type.is_a?(Array) && type[0] == :vec)
        [:bool, "(#{code}).is_empty()"]
      when :nil?
        return nil unless receiver && values.empty? && !node.block
        type, code = borrowing(receiver, env)
        reject(node, 'nil? requires an optional value') unless type.is_a?(Array) && type[0] == :option
        [:bool, "(#{code}).is_none()"]
      when :Integer
        return nil unless receiver.nil? && !node.block
        data_integer(node, values, env)
      when :select, :sort_by
        return nil unless receiver && values.empty? && node.block
        names, body = block_parts(node, 1)
        reject(node, 'expected one expression in collection block') unless body.length == 1
        type, code = node.name == :select ? borrowing(receiver, env) : owned(receiver, env)
        reject(node, "#{node.name} requires an Array") unless type.is_a?(Array) && type[0] == :vec
        item = type[1]
        local = var(names[0])
        block_env = env.merge(names[0] => [:ref, item])
        key_type, key_code = node.name == :sort_by ? owned(body[0], block_env) : expr(body[0], block_env)
        if node.name == :select
          reject(body[0], 'select block must return bool') unless key_type == :bool
          [type, "(#{code}).iter().filter(|#{local}| #{key_code}).cloned().collect::<Vec<_>>()"]
        else
          reject(body[0], 'sort_by key must be an integer or String') unless [:int, :string].include?(key_type)
          [type, "{ let mut r2r_sorted = #{code}; r2r_sorted.sort_by_cached_key(|#{local}| #{key_code}); r2r_sorted }"]
        end
      else
        nil
      end
    end

    def data_statement(node, env)
      return nil unless node.is_a?(Prism::CallNode) && node.block
      if node.name == :with_index && node.receiver.is_a?(Prism::CallNode) &&
          node.receiver.name == :each_line && node.receiver.receiver.is_a?(Prism::ConstantReadNode) &&
          node.receiver.receiver.name == :STDIN && args(node.receiver).empty? &&
          args(node).length == 1 && args(node)[0].is_a?(Prism::IntegerNode)
        names, body = block_parts(node, 2)
        first, second = names.map { |name| var(name) }
        offset = args(node)[0].value
        reject(node, 'with_index offset must fit i64') unless (-(2**63)...2**63).cover?(offset)
        inner = env.merge(names[0] => :string, names[1] => :int)
        source = body.map { |part| statement(part, inner) }.join("\n")
        return <<~RUST.strip
          {
          use std::io::BufRead as _;
          let mut r2r_input = std::io::stdin().lock();
          let mut r2r_line = String::new();
          let mut r2r_number = #{offset}_i64;
          loop {
          r2r_line.clear();
          if r2r_input.read_line(&mut r2r_line).expect("stdin read failed") == 0 { break; }
          let #{first} = std::mem::take(&mut r2r_line);
          let #{second} = r2r_number;
          r2r_number = r2r_number.checked_add(1).expect("line number outside i64 range");
          #{source}
          }
          }
        RUST
      end
      return nil unless node.name == :each && args(node).empty?
      names, body = block_parts(node, 1)
      type, code = borrowing(node.receiver, env)
      reject(node, 'each requires an Array') unless type.is_a?(Array) && type[0] == :vec
      local = var(names[0])
      inner = env.merge(names[0] => [:ref, type[1]])
      "for #{local} in (#{code}).iter() {\n#{body.map { |part| statement(part, inner) }.join("\n")}\n}"
    end

    private

    def data_integer(node, values, env)
      reject(node, 'Integer requires text, base 10, and exception: false') unless
        values.length == 3 && values[1].is_a?(Prism::IntegerNode) && values[1].value == 10 &&
        values[2].is_a?(Prism::KeywordHashNode) && values[2].elements.length == 1 &&
        values[2].elements[0].is_a?(Prism::AssocNode) && values[2].elements[0].key.is_a?(Prism::SymbolNode) &&
        values[2].elements[0].key.unescaped == 'exception' &&
        values[2].elements[0].value.is_a?(Prism::FalseNode)
      type, code = borrowing(values[0], env)
      reject(values[0], 'Integer requires a String') unless type == :string
      # Ruby Integer(base 10) accepts ASCII whitespace and underscores between
      # digits. Overflow is outside our i64 subset and yields None.
      @runtime[:decimal] = <<~RUST
        fn r2r_decimal(text: &str) -> Option<i64> {
            let text = text.trim_matches(|c: char| matches!(c, ' ' | '\\t' | '\\n' | '\\r' | '\\x0b' | '\\x0c'));
            let unsigned = text.strip_prefix(['+', '-']).unwrap_or(text);
            let digits = unsigned.strip_prefix("0d").or_else(|| unsigned.strip_prefix("0D")).unwrap_or(unsigned);
            if digits.is_empty() || digits.starts_with('_') || digits.ends_with('_') ||
                digits.as_bytes().windows(2).any(|pair| pair == b"__") ||
                !digits.bytes().all(|byte| byte.is_ascii_digit() || byte == b'_') {
                None
            } else {
                let digits = digits.replace('_', "");
                if text.starts_with('-') { format!("-{}", digits).parse().ok() } else { digits.parse().ok() }
            }
        }
      RUST
      [[:option, :int], "r2r_decimal(#{code})"]
    end
  end
end
