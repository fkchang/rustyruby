require_relative "app_string_idioms"

module RustyRuby
  module AppStrings
    include AppStringIdioms

    def local_reassigned?(node, name)
      return false unless node
      return true if local_write_to?(node, name)
      node.compact_child_nodes.any? { |child| local_reassigned?(child, name) }
    end

    def collection_changed?(node, name)
      return false unless node
      return true if local_write_to?(node, name)
      if node.is_a?(Prism::CallNode) && (array_mutation_call(node) ||
          %i[compact! merge! update replace store delete_if keep_if].include?(node.name))
        return true if direct_local_reference(node.receiver)&.name == name
      end
      node.compact_child_nodes.any? { |child| collection_changed?(child, name) }
    end

    private def local_write_to?(node, name)
      case node
      when Prism::LocalVariableWriteNode, Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableTargetNode
        node.name == name
      else
        logical_local?(node) && node.name == name
      end
    end

    def mutable_string_parameters(env, names, body)
      names.filter_map do |name|
        next unless body.any? { |node| local_reassigned?(node, name) }
        type = env[name]
        next unless type == :string || type == [:ref, :string]
        env[name] = :string
        value = type == :string ? var(name) : "#{var(name)}.to_string()"
        "let mut #{var(name)} = #{value};"
      end
    end

    # A borrowed block argument cannot be rebound here. A mutable parameter
    # has already been converted to an owned String by mutable_string_parameters.
    def borrowed_string_equality(call, env)
      return unless %i[== !=].include?(call.name)
      indexed = indexed_character_equality(call, env)
      return indexed if indexed
      operands = [call.receiver, args(call).first]
      return unless operands.any? { |node| direct_string_borrow?(node, env) }

      left, right = operands.map do |node|
        next rust_string(node.unescaped) if node.is_a?(Prism::StringNode)
        type, code = borrowing(node, env)
        return unless type == :string
        code
      end
      [:bool, "(#{left} #{call.name} #{right})"]
    end

    def string_transform(call, env)
      return unless call.receiver
      return string_idiom_expr(call, env) if %i[capitalize tr squeeze].include?(call.name)
      return string_literal_replace(call, env) if %i[sub gsub].include?(call.name)
      return string_padding(call, env) if %i[center ljust].include?(call.name)
      return unless %i[upcase downcase strip].include?(call.name)
      unless args(call).empty? && !call.block
        require_relative "catalog"
        hint = call.name == :downcase ? " #{Catalog::ASCII}" : ""
        if %i[upcase downcase].include?(call.name) && !call.block && args(call).one? &&
            args(call).first.is_a?(Prism::SymbolNode) && args(call).first.unescaped == "ascii"
          repair = Repair.ascii(call) if borrowing(call.receiver, env).first == :string
        end
        reject(call, "#{call.name} takes no arguments or block; locale/options are not supported.#{hint} See rustyrb catalog String##{call.name}", repair: repair)
      end
      type, receiver = borrowing(call.receiver, env)
      require_present(call.receiver, type, call.name)
      type_mismatch(call.receiver, :string, type, context: "#{call.name} receiver") unless type == :string
      code = case call.name
      when :upcase then "(#{receiver}).to_uppercase()"
      when :downcase then "(#{receiver}).chars().flat_map(char::to_lowercase).collect::<String>()"
      when :strip then "(#{receiver}).trim_matches(|c: char| matches!(c, '\\0' | '\\t' | '\\n' | '\\x0b' | '\\x0c' | '\\r' | ' ')).to_owned()"
      end
      [:string, code]
    end

    def string_literal_replace(call, env)
      reject(call, "#{call.name} requires a String pattern and String replacement, with no block") unless args(call).size == 2 && !call.block
      type, receiver = owned(call.receiver, env)
      type_mismatch(call.receiver, :string, type, context: "#{call.name} receiver") unless type == :string
      pattern_type, pattern = owned(args(call)[0], env)
      type_mismatch(args(call)[0], :string, pattern_type, context: "#{call.name} pattern") unless pattern_type == :string
      replacement_type, replacement = owned(args(call)[1], env)
      type_mismatch(args(call)[1], :string, replacement_type, context: "#{call.name} replacement") unless replacement_type == :string
      @runtime[:expand_replacement] = EXPAND_REPLACEMENT_RUNTIME
      @runtime[:literal_replace] = LITERAL_REPLACE_RUNTIME
      all = call.name == :gsub ? 'true' : 'false'
      [:string, "{ let r2r_text = #{receiver}; let r2r_pattern = #{pattern}; let r2r_replacement = #{replacement}; r2r_literal_replace(&r2r_text, &r2r_pattern, &r2r_replacement, #{all}, #{runtime_site(call)}) }"]
    end

    def string_padding(call, env)
      reject(call, "#{call.name} requires width and optional nonempty String padding, with no block") unless (1..2).cover?(args(call).size) && !call.block
      type, receiver = owned(call.receiver, env)
      type_mismatch(call.receiver, :string, type, context: "#{call.name} receiver") unless type == :string
      width_type, width = owned(args(call)[0], env)
      type_mismatch(args(call)[0], :int, width_type, context: "#{call.name} width") unless width_type == :int
      padding = rust_string(' ')
      if args(call).size == 2
        pad_type, padding = owned(args(call)[1], env)
        type_mismatch(args(call)[1], :string, pad_type, context: "#{call.name} padding") unless pad_type == :string
        reject(args(call)[1], 'zero width padding') if args(call)[1].is_a?(Prism::StringNode) && args(call)[1].unescaped.empty?
      end
      @runtime[:string_padding] = STRING_PADDING_RUNTIME
      center = call.name == :center ? 'true' : 'false'
      [:string, "{ let r2r_text = #{receiver}; let r2r_width = #{width}; let r2r_pad = #{padding}; r2r_string_pad(&r2r_text, r2r_width, &r2r_pad, #{center}, #{runtime_site(call)}) }"]
    end

    EXPAND_REPLACEMENT_RUNTIME = <<~'RUST'
      fn r2r_expand_replacement<'a>(
          replacement: &str,
          text: &str,
          matched: std::ops::Range<usize>,
          group: impl Fn(Option<usize>) -> Option<&'a str>,
          named_capture_error: &str,
          site: &str,
      ) -> String {
          let mut result = String::new();
          let mut chars = replacement.chars().peekable();
          while let Some(ch) = chars.next() {
              if ch != '\\' { result.push(ch); continue; }
              match chars.next() {
                  Some('&' | '0') => result.push_str(&text[matched.clone()]),
                  Some('\\') => result.push('\\'),
                  Some('`') => result.push_str(&text[..matched.start]),
                  Some('\'') => result.push_str(&text[matched.end..]),
                  Some('+') => result.push_str(group(None).unwrap_or_default()),
                  Some(number @ '1'..='9') => result.push_str(group(Some(number as usize - '0' as usize)).unwrap_or_default()),
                  Some('k') if chars.peek() == Some(&'<') => panic!("{site}{named_capture_error}"),
                  Some(other) => { result.push('\\'); result.push(other); },
                  None => result.push('\\'),
              }
          }
          result
      }
    RUST

    LITERAL_REPLACE_RUNTIME = <<~'RUST'
      fn r2r_literal_replace(text: &str, pattern: &str, replacement: &str, all: bool, site: &str) -> String {
          let mut result = String::new();
          let mut offset = 0;
          for (start, _) in text.match_indices(pattern) {
              let end = start + pattern.len();
              result.push_str(&text[offset..start]);
              result.push_str(&r2r_expand_replacement(replacement, text, start..end, |_| None, "named capture replacements require a regexp and are not supported", site));
              offset = end;
              if !all { break; }
          }
          result.push_str(&text[offset..]);
          result
      }
    RUST

    STRING_PADDING_RUNTIME = <<~'RUST'
      const R2R_PADDING_LIMIT: usize = 16 * 1024 * 1024;

      fn r2r_push_padding(result: &mut String, pad: &str, count: usize, site: &str) {
          for ch in pad.chars().cycle().take(count) {
              if result.len().checked_add(ch.len_utf8()).is_none_or(|length| length > R2R_PADDING_LIMIT) {
                  panic!("{}padding output exceeds 16 MiB safety limit", site);
              }
              result.push(ch);
          }
      }

      fn r2r_string_pad(text: &str, width: i64, pad: &str, center: bool, site: &str) -> String {
          if pad.is_empty() { panic!("{}zero width padding", site); }
          let missing = width as i128 - text.chars().count() as i128;
          if missing <= 0 { return text.to_owned(); }
          let extra = usize::try_from(missing).ok().filter(|count| *count <= R2R_PADDING_LIMIT)
              .unwrap_or_else(|| panic!("{}padding output exceeds 16 MiB safety limit", site));
          if text.len() > R2R_PADDING_LIMIT { panic!("{}padding output exceeds 16 MiB safety limit", site); }
          let left = if center { extra / 2 } else { 0 };
          let mut result = String::new();
          r2r_push_padding(&mut result, pad, left, site);
          if result.len().checked_add(text.len()).is_none_or(|length| length > R2R_PADDING_LIMIT) {
              panic!("{}padding output exceeds 16 MiB safety limit", site);
          }
          result.push_str(text);
          r2r_push_padding(&mut result, pad, extra - left, site);
          result
      }
    RUST

    def string_append(node, env, discard: false)
      name = var(node.name)
      type, suffix = owned(node.value, env)
      type_mismatch(node.value, :string, type, context: "String += operand") unless type == :string
      # Snapshot only for a self-reassigning RHS; ordinary += can append in place.
      before = local_reassigned?(node.value, node.name)
      snapshot = before ? "let r2r_before = #{name}.clone();" : ""
      restore = before ? "#{name} = r2r_before;" : ""
      value = discard ? "()" : "#{name}.clone()"
      [:string, mark(node, "{ #{snapshot} let r2r_suffix = #{suffix}; #{restore} #{name}.push_str(&r2r_suffix); #{value} }")]
    end

    def string_array_join(call, env)
      return unless call.receiver && call.name == :join
      reject(call, "Array#join accepts zero or one String separator and no block") unless args(call).size <= 1 && !call.block
      type, receiver = expr(call.receiver, env)
      base = type.is_a?(Array) && type.first == :ref ? type.last : type
      require_present(call.receiver, base, "join")
      infer_join_elements!(base) if base.is_a?(Array) && base.first == :vec
      reject(call.receiver, "join requires an Array of supported scalar, optional, or nested values") unless
        base.is_a?(Array) && base.first == :vec && AppStrings.join_element_supported?(base[1])
      if args(call).empty?
        separator = rust_string("")
      else
        argument = args(call).first
        separator_type, separator = if argument.is_a?(Prism::StringNode)
          [:string, rust_string(argument.unescaped)]
        else
          owned(argument, env)
        end
        type_mismatch(args(call).first, :string, separator_type, context: "join separator") unless separator_type == :string
      end
      reference = direct_local_reference(call.receiver)
      local_type = env[reference.name] if reference
      joined = if base[1] == :string
        "r2r_values.join(&r2r_separator)"
      else
        item = join_item(base[1], "r2r_item")
        "r2r_values.iter().map(|r2r_item| #{item}).collect::<Vec<String>>().join(&r2r_separator)"
      end
      if local_type.is_a?(Array) && local_type.first == :shared
        code = "{ let r2r_list = std::rc::Rc::clone(&#{var(reference.name)}); let r2r_separator = #{separator}; let r2r_borrow = r2r_list.borrow(); let r2r_values: &[#{rust_type(base[1])}] = &*r2r_borrow; #{joined} }"
      elsif reference
        code = "{ let r2r_separator = #{separator}; let r2r_values: &[#{rust_type(base[1])}] = &(#{receiver}); #{joined} }"
      else
        _, receiver = owned(call.receiver, env)
        code = "{ let r2r_list: Vec<#{rust_type(base[1])}> = #{receiver}; let r2r_separator = #{separator}; let r2r_values = &r2r_list; #{joined} }"
      end
      [:string, code]
    end

    def infer_join_elements!(type)
      return unless type.is_a?(Array) && %i[vec option].include?(type.first)
      type[-1] ||= :string
      infer_join_elements!(type.last)
    end

    def self.join_element_supported?(type)
      return true if type.nil? || %i[string int bool float symbol nil].include?(type)
      type.is_a?(Array) && %i[vec option].include?(type.first) && join_element_supported?(type.last)
    end

    def join_item(type, code)
      if type.is_a?(Array) && type.first == :vec
        nested = join_item(type.last, "r2r_nested_item")
        return "(#{code}).iter().map(|r2r_nested_item| #{nested}).collect::<Vec<String>>().join(&r2r_separator)"
      end
      if type.is_a?(Array) && type.first == :option
        present = join_item(type.last, "r2r_some")
        return "match (#{code}).as_ref() { Some(r2r_some) => #{present}, None => String::new() }"
      end
      interpolation_value(type, code)
    end
  end
end
