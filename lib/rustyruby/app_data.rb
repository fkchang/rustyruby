require_relative "app_block_chains"
require_relative "app_character_iteration"
require_relative "app_indexed_characters"
require_relative "app_array_mutations"
require_relative "app_string_split"

module RustyRuby
  # Lowering for the small, typed collection and input subset used by scripts.
  # The host handles local bindings, records, arithmetic, and control flow.
  module AppData
    include AppBlockChains
    include AppCharacterIteration
    include AppIndexedCharacters
    include AppArrayMutations
    include AppStringSplit

    def data_expr(node, env)
      if node.is_a?(Prism::ConstantReadNode) && node.name == :ARGV
        return [[:vec, :string], 'std::env::args().skip(1).collect::<Vec<String>>()']
      end
      return nil unless node.is_a?(Prism::CallNode)

      receiver = node.receiver
      values = args(node)
      # The REPL binds the receiver once before evaluating a final each.
      # An Enumerator has its own return semantics and is lowered earlier.
      if @persistent_locals && node.name == :each && node.block && values.empty? && direct_local_reference(receiver)
        type, value = block_chain_handle(receiver, env) || owned(receiver, env)
        body = data_statement(node, env)
        return [type, "{ let r2r_each_result = #{value}; #{body} r2r_each_result }"]
      end
      chain = block_chain_expr(node, env)
      return chain if chain
      mutation = array_mutation_expr(node, env)
      return mutation if mutation
      regex_operation = regex_expr(node, env)
      return regex_operation if regex_operation
      text_operation = random_expr(node, env) || numeric_expr(node, env) || range_expr(node, env) || aggregation_expr(node, env) || accumulator_expr(node, env) || array_shape_expr(node, env) || array_idiom_expr(node, env) || string_transform(node, env) || string_array_join(node, env) || iteration_expr(node, env, discard: node.equal?(@discarded_expression))
      return text_operation if text_operation
      case node.name
      when :format
        return unless receiver.nil? && values.length == 2 && !node.block &&
          values.first.is_a?(Prism::StringNode) && values.first.unescaped == '%.2f'
        type, number = owned(values.last, env)
        reject(node, 'format("%.2f", value) requires a Float') unless type == :float
        [:string, %Q{format!("{:.2}", #{number})}]
      when :to_f
        return unless receiver && values.empty? && !node.block
        type, code = owned(receiver, env)
        return [:float, "(#{code}) as f64"] if [:int, :float].include?(type)
        reject(node, "to_f expects a String or number") unless type == :string
        # String#to_f consumes a decimal prefix, including an optional exponent.
        @runtime[:to_f] = <<~'RUST'
          fn r2r_to_f(text: &str) -> f64 {
              let mut chars = text.trim_start_matches(|c: char| c.is_ascii_whitespace()).chars().peekable();
              let mut number = String::new();
              if matches!(chars.peek(), Some('+' | '-')) { number.push(chars.next().unwrap()); }
              let mut digits = false;
              let mut dot = false;
              let mut exponent = None;
              while let Some(c) = chars.next() {
                  match c {
                      '0'..='9' => { digits = true; number.push(c); }
                      '_' if number.ends_with(|c: char| c.is_ascii_digit()) && chars.peek().is_some_and(char::is_ascii_digit) => {}
                      '.' if !dot && exponent.is_none() && chars.peek().is_some_and(char::is_ascii_digit) => {
                          dot = true;
                          number.push(c);
                      }
                      'e' | 'E' if digits && exponent.is_none() => {
                          exponent = Some(number.len());
                          digits = false;
                          number.push(c);
                          if matches!(chars.peek(), Some('+' | '-')) { number.push(chars.next().unwrap()); }
                      }
                      _ => break,
                  }
              }
              if !digits { number.truncate(exponent.unwrap_or(0)); }
              number.parse().unwrap_or(0.0)
          }
        RUST
        [:float, "r2r_to_f(&(#{code}))"]
      when :to_i
        return unless receiver && !node.block
        reject(node, "String#to_i accepts zero or one literal base") if values.length > 1
        base = values.empty? ? 10 : values.first.value if values.empty? || values.first.is_a?(Prism::IntegerNode)
        reject(node, "String#to_i base must be a literal 0 or 2..36") unless base && (base == 0 || (2..36).cover?(base))
        type, text = borrowing(receiver, env)
        reject(receiver, "to_i requires a String") unless type == :string
        @runtime[:to_i] = to_i_runtime
        [:int, checked_runtime_value(node, "r2r_to_i(#{text}, #{base}_u32)", "integer outside i64 range in String#to_i")]
      when :round
        return unless receiver && values.one? && !node.block
        type, code = owned(receiver, env)
        places = values.first
        reject(node, "expected Float#round with 1..15 decimal places") unless
          type == :float && places.is_a?(Prism::IntegerNode) && (1..15).cover?(places.value)
        scale = "1e#{places.value}_f64"
        # Scaling can put a decimal halfway value just below the tie (1.005).
        @runtime[:round] = <<~RUST
          fn r2r_round(n: f64, scale: f64) -> f64 {
              let scaled = n.abs() * scale;
              if scaled >= 4503599627370496.0 { return n; }
              let mut rounded = scaled.round();
              if rounded < scaled && (rounded + 0.5) / scale <= n.abs() {
                  rounded += 1.0;
              }
              (rounded / scale).copysign(n)
          }
        RUST
        [:float, "r2r_round(#{code}, #{scale})"]
      when :rjust
        return unless receiver && values.one? && !node.block
        type, code = owned(receiver, env)
        wt, width = owned(values.first, env)
        reject(node, "expected String#rjust(Integer)") unless type == :string && wt == :int
        [:string, %Q{format!("{:>width$}", #{code}, width = (#{width}).max(0) as usize)}]
      when :start_with?, :end_with?, :delete_prefix, :delete_suffix
        return unless receiver && values.one? && !node.block
        type, code = borrowing(receiver, env)
        reject(node, "#{node.name} requires a String") unless type == :string
        if values.first.is_a?(Prism::StringNode)
          pattern = rust_string(values.first.unescaped)
          operation = { start_with?: "starts_with", end_with?: "ends_with",
                        delete_prefix: "strip_prefix", delete_suffix: "strip_suffix" }.fetch(node.name)
          return [:bool, "(#{code}).#{operation}(#{pattern})"] if %i[start_with? end_with?].include?(node.name)
          return [:string, "{ let text = #{code}; text.#{operation}(#{pattern}).unwrap_or(text).to_owned() }"]
        end
        fragment = string_value(values.first, env)
        case node.name
        when :start_with? then [:bool, "(#{code}).starts_with(&#{fragment})"]
        when :end_with? then [:bool, "(#{code}).ends_with(&#{fragment})"]
        when :delete_prefix then [:string, "{ let text = #{code}; let part = #{fragment}; text.strip_prefix(part.as_str()).unwrap_or(text).to_owned() }"]
        when :delete_suffix then [:string, "{ let text = #{code}; let part = #{fragment}; text.strip_suffix(part.as_str()).unwrap_or(text).to_owned() }"]
        end
      when :success?
        return unless receiver && values.empty? && !node.block && receiver.is_a?(Prism::LocalVariableReadNode) && env[receiver.name] == :process_status
        [:bool, "#{var(receiver.name)}.success()"]
      when :include?
        return unless receiver && values.one? && !node.block
        type, list = borrowing(receiver, env)
        item_type, item = borrowing(values.first, env)
        if type == :string
          type_mismatch(values.first, :string, item_type, context: "String#include? argument") unless item_type == :string
          reference = direct_local_reference(receiver)
          if reference && local_reassigned?(values.first, reference.name)
            _, text = owned(receiver, env)
            return [:bool, "{ let r2r_text = #{text}; let r2r_needle: &str = #{item}; r2r_text.contains(r2r_needle) }"]
          end
          return [:bool, "{ let r2r_text = #{list}; let r2r_needle: &str = #{item}; r2r_text.contains(r2r_needle) }"]
        end
        if type == [:vec, nil] && %i[string int bool u64].include?(item_type)
          type[1] = item_type
          annotation = ": &[#{rust_type(item_type)}]"
        end
        unless type == [:vec, item_type] && %i[string int bool u64].include?(item_type)
          reject(node, "include? expects an Array and matching element. Received #{type_name(type)} and #{type_name(item_type)}. See rustyrb catalog Array#include?")
        end
        [:bool, "{ let list#{annotation} = #{list}; let needle = #{item}; list.iter().any(|item| item == needle) }"]
      when :lines
        return unless receiver && values.empty? && !node.block
        type, text = borrowing(receiver, env)
        reject(node, "lines expects a String") unless type == :string
        [[:vec, :string], "(#{text}).split_inclusive('\\n').map(str::to_owned).collect::<Vec<_>>()"]
      when :chars
        return unless receiver && values.empty? && !node.block
        type, text = borrowing(receiver, env)
        reject(node, "chars expects a String") unless type == :string
        return indexed_characters(receiver, text) if @indexed_characters&.include?(node)
        [[:vec, :string], "(#{text}).chars().map(|character| character.to_string()).collect::<Vec<_>>()"]
      when :to_s
        return unless receiver && values.empty? && !node.block
        type, text = borrowing(receiver, env)
        return [:string, "(#{text}).0.to_owned()"] if type == :symbol
        return [:string, "(#{text}).to_string()"] if %i[int string bool].include?(type)
        return [:string, inspect_value(:float, text)] if type == :float
        return [:string, interpolation_value(type, text)] if type == :nil
        return unless optional_value?(type) && %i[string int u64 bool float symbol].include?(type.last)
        [:string, interpolation_value(type, text)]
      when :gets
        return unless receiver.nil? || (receiver.is_a?(Prism::ConstantReadNode) && receiver.name == :STDIN)
        reject(node, 'gets accepts no arguments or block; bare gets reads STDIN only, not ARGF files') unless values.empty? && !node.block
        [[:option, :string], '{ use std::io::Write as _; std::io::stdout().flush().expect("stdout flush failed"); let mut line = String::new(); (std::io::stdin().read_line(&mut line).expect("stdin read failed") > 0).then_some(line) }']
      when :compact, :compact!
        return array_compact(node, env) if receiver
      when :map, :collect, :filter_map
        return unless receiver && values.empty? && node.block
        return array_symbol_map(node, env) if symbol_block?(node)
        names, body = block_parts(node, 1)
        reject(node, "expected one expression in #{node.name} block") unless body.one?
        type, list = borrowing(receiver, env)
        reject(node, "#{node.name} expects a typed Array") unless type.is_a?(Array) && type.first == :vec && type.last
        inner = env.merge(names.first => [:ref, type.last])
        result, code = result_iteration(node, env, inner, callback: true) do
          node.name == :filter_map ? filter_map_block(body.first, inner) : owned(body.first, inner)
        end
        reject(node, "Results and native errors cannot be collected into arrays yet") if affine_type?(result)
        array_map_result(node, list, var(names.first), result, code)
      when :chomp
        return nil unless receiver && values.empty? && !node.block
        type, code = borrowing(receiver, env)
        reject(node, 'chomp requires a String') unless type == :string
        [:string, chomp_expression(code, owned: true)]
      when :split
        string_split(node, env) if receiver
      when :[], :fetch
        return nil unless receiver && !node.block
        if node.name == :fetch && values.length == 2
          index, fallback = values
          reject(index, 'expected a nonnegative integer index') unless index.is_a?(Prism::IntegerNode) && (0..2**31-1).cover?(index.value)
          type, code = borrowing(receiver, env)
          other_type, other = owned(fallback, env)
          if type == :indexed_chars && other_type == :string
            return [:string, "(#{code}).get(#{index.value}).map(|c| c.to_string()).unwrap_or(#{other})"]
          end
          reject(node, 'fetch default must match array element type') unless type == [:vec, other_type]
          if (handle = block_chain_handle(receiver, env))
            return [other_type, "{ let r2r_source = #{handle.last}; let r2r_default = #{other}; let r2r_values = r2r_source.borrow(); r2r_values.get(#{index.value}).cloned().unwrap_or(r2r_default) }"]
          end
          return [other_type, "(#{code}).get(#{index.value}).cloned().unwrap_or(#{other})"]
        end
        unless values.one?
          if node.name == :[] && borrowing(receiver, env).first == :string
            require_relative "catalog"
            reject(node, "String slicing is unsupported. #{Catalog::PREFIX} See rustyrb catalog String#[]")
          end
          reject(node, "array index requires one Integer. See rustyrb catalog Array#[]")
        end
        type, code = borrowing(receiver, env)
        if type == :borrowed_fields && node.name == :fetch
          field = checked_array_fetch(node, code, array_read_index(node, env))
          return [[:ref, :string], "*(#{field})"]
        end
        reject(node, 'indexing requires an Array') unless type == :indexed_chars || array_type?(type)
        index = array_read_index(node, env)
        if node.name == :[]
          return indexed_character_lookup(code, index) if type == :indexed_chars
          return array_index_lookup(receiver, env, type.last, code, index)
        end
        fetched = checked_array_fetch(node, code, index)
        return [:string, "(#{fetched}).to_string()"] if type == :indexed_chars
        [[:ref, type[1]], fetched]
      when :length
        return nil unless receiver && values.empty? && !node.block
        type, code = borrowing(receiver, env)
        require_present(node.receiver, type, "length")
        reject(node, 'length requires an Array or String') unless type == :string || type == :indexed_chars || array_type?(type)
        count = type == :string ? "(#{code}).chars().count()" : "(#{code}).len()"
        [:int, "i64::try_from(#{count}).expect(\"length outside i64 range\")"]
      when :empty?
        return nil unless receiver && values.empty? && !node.block
        type, code = borrowing(receiver, env)
        require_present(node.receiver, type, "empty?")
        reject(node, 'empty? requires an Array or String') unless type == :string || type == :indexed_chars || array_type?(type)
        [:bool, "(#{code}).is_empty()"]
      when :nil?
        return nil unless receiver && values.empty? && !node.block
        type, code = borrowing(receiver, env)
        return [:bool, "(#{code}).is_null()"] if type == :json
        return [:bool, "{ let _ = #{code}; true }"] if type == :nil
        reject(node, 'nil? requires an optional value') unless type.is_a?(Array) && type[0] == :option
        [:bool, "(#{code}).is_none()"]
      when :Integer
        return nil unless receiver.nil? && !node.block
        data_integer(node, values, env)
      when :find, :detect
        return unless receiver && node.block && values.empty?
        type, source = borrowing(receiver, env)
        reject(node, "#{node.name} requires a typed Array") unless type.is_a?(Array) && type.first == :vec && type.last
        names, body = block_parts(node, 1)
        reject(node, "expected one block expression") unless body.one?
        item = var(names.first)
        inner = env.merge(names.first => [:ref, type.last])
        result, code = result_iteration(node, env, inner, callback: true) { owned(body.first, inner) }
        reject(node, "Results and native errors cannot be collected into arrays yet") if affine_type?(result)
        reject(node, "find expects a boolean predicate") unless result == :bool
        collection_lookup(type.last, "(#{source}).iter().find(|&#{item}| #{code}).cloned()")
      when :select, :filter, :reject, :sort_by
        return nil unless receiver && values.empty? && node.block
        names, body = block_parts(node, 1)
        reject(node, 'expected one expression in collection block') unless body.length == 1
        type, code = node.name == :sort_by ? owned(receiver, env) : borrowing(receiver, env)
        reject(node, "#{node.name} requires an Array") unless type.is_a?(Array) && type[0] == :vec
        item = type[1]
        local = var(names[0])
        block_env = env.merge(names[0] => [:ref, item])
        key_type, key_code = result_iteration(node, env, block_env, callback: true) do
          node.name == :sort_by ? owned(body[0], block_env) : expr(body[0], block_env)
        end
        unless node.name == :sort_by
          reject(body[0], "#{node.name} block must return bool") unless key_type == :bool
          key_code = "!(#{key_code})" if node.name == :reject
          [type, "(#{code}).iter().filter(|&#{local}| #{key_code}).cloned().collect::<Vec<_>>()"]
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
        source = result_iteration(node, env, inner) { body.map { |part| statement(part, inner) }.join("\n") }
        return <<~RUST.strip
          {
          let r2r_input = std::io::stdin();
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
      loop_code = character_loop(node, env)
      return loop_code if loop_code
      return nil unless node.name == :each && args(node).empty?
      type, code = borrowing(node.receiver, env)
      require_present(node.receiver, type, "each")
      return "#{discarded_expr(node, env)};" if type.is_a?(Array) && type.first == :enumerator
      if type.is_a?(Array) && (type.first == :hash || (type.first == :vec && type.last.is_a?(Array) && type.last.first == :pair))
        names, body = block_parts(node, 2)
        pair = type.first == :hash ? type : type.last
        items = "(#{code})"
        member_types = type.first == :hash ? pair[1,2] : [[:ref,pair[1]], [:ref,pair[2]]]
        inner = env.merge(names[0] => member_types[0], names[1] => member_types[1])
        return "for (#{names.map { |name| var(name) }.join(', ')}) in #{items}.iter() {\n#{result_iteration(node, env, inner) { body.map { |part| statement(part, inner) }.join("\n") }}\n}"
      end
      if type.is_a?(Array) && type.first == :range
        names, body = block_parts(node, 1)
        inner = env.merge(names.first => :int)
        return "for #{var(names.first)} in (*(#{code})).clone() {\n#{result_iteration(node, env, inner) { body.map { |part| statement(part, inner) }.join("\n") }}\n}"
      end
      reject(node, 'each requires an Array') unless type == :borrowed_fields || array_type?(type)
      require_array_item(node, type) if array_type?(type)
      reference = direct_local_reference(node.receiver)
      if reference && env[reference.name].is_a?(Array) && env[reference.name].first == :shared
        return array_iteration(node, env, discard: true).last
      end
      names, body = block_parts(node, 1)
      local = type == :borrowed_fields ? "&#{var(names[0])}" : var(names[0])
      item = type == :borrowed_fields ? :string : type[1]
      inner = env.merge(names[0] => [:ref, item])
      "for #{local} in (#{code}).iter() {\n#{result_iteration(node, env, inner) { body.map { |part| statement(part, inner) }.join("\n") }}\n}"
    end

    private

    def array_read_index(node, env)
      type, index = owned(args(node).first, env)
      reject(node, 'array index requires an Integer') unless type == :int
      index
    end

    def checked_array_fetch(node, code, index)
      position = checked_runtime_value(node, "usize::try_from(#{index}).ok()", "negative array index")
      checked_runtime_value(node, "(#{code}).get(#{position})", "array index outside checked bounds")
    end

    def array_index_lookup(receiver, env, item, source, index)
      bindings = if (handle = block_chain_handle(receiver, env))
        "let r2r_source = #{handle.last}; let r2r_index = #{index}; let r2r_values = r2r_source.borrow();"
      else
        "let r2r_values = #{source}; let r2r_index = #{index};"
      end
      position = array_position('r2r_index', 'r2r_values.len()')
      collection_lookup(item, "{ #{bindings} (#{position}).and_then(|n| r2r_values.get(n)).cloned() }")
    end

    def array_shape_expr(call, env)
      return unless call.receiver && %i[flatten zip].include?(call.name)
      type, source = owned(call.receiver, env)
      require_present(call.receiver, type, call.name)
      reject(call.receiver, "#{call.name} requires a fully typed Array") unless fully_typed_array?(type)
      return array_flatten(call, type, source) if call.name == :flatten
      array_zip(call, env, type, source)
    end

    def array_flatten(call, type, source)
      reject(call, 'flatten accepts zero or one literal Integer depth and no block') if call.block || args(call).size > 1
      depth = args(call).first
      reject(depth, 'flatten depth must be a literal Integer') if depth && !depth.is_a?(Prism::IntegerNode)
      leaf = type
      layers = 0
      while leaf.is_a?(Array) && leaf.first == :vec
        leaf = leaf.last
        layers += 1
      end
      reject(call.receiver, 'flatten requires a fully typed Array') unless leaf
      steps = depth && depth.value >= 0 ? [depth.value, layers - 1].min : layers - 1
      if leaf.is_a?(Array) && leaf.first == :pair && (!depth || depth.value < 0 || depth.value > layers - 1)
        reject(call, 'flatten cannot descend into heterogeneous pairs from zip or hash sorting')
      end
      current = type
      code = "let r2r_flatten_0 = #{source};"
      steps.times do |index|
        code += " let r2r_flatten_#{index + 1} = r2r_flatten_#{index}.into_iter().flatten().collect::<Vec<_>>();"
        current = current.last
      end
      [current, "{ #{code} r2r_flatten_#{steps} }"]
    end

    def array_zip(call, env, type, source)
      reject(call, 'zip requires exactly one typed Array argument and no block') unless args(call).one? && !call.block
      other_type, other = owned(args(call).first, env)
      reject(args(call).first, 'zip argument must be a fully typed Array') unless fully_typed_array?(other_type)
      result = [:vec, [:pair, type.last, [:option, other_type.last]]]
      code = "{ let r2r_left = #{source}; let r2r_right = #{other}; let mut r2r_pairs = Vec::with_capacity(r2r_left.len()); for (r2r_index, r2r_item) in r2r_left.into_iter().enumerate() { r2r_pairs.push((r2r_item, r2r_right.get(r2r_index).cloned())); } r2r_pairs }"
      [result, code]
    end

    def fully_typed_array?(type)
      return false unless type.is_a?(Array) && type.first == :vec && type.last
      return fully_typed_array?(type.last) if type.last.is_a?(Array) && type.last.first == :vec
      true
    end

    def array_idiom_expr(call, env)
      return unless call.receiver && %i[select filter reject find detect sort_by uniq reverse sort take first last min max].include?(call.name)
      values = args(call)
      shorthand = symbol_block?(call)
      return unless shorthand || !%i[select filter reject find detect sort_by].include?(call.name)
      reject(call, "#{call.name} does not accept &:predicate") if shorthand && !%i[select filter reject find detect sort_by].include?(call.name)
      reject(call, "#{call.name} does not accept a block") if call.block && !shorthand
      reject(call, "take requires one Integer count") if call.name == :take && values.size != 1
      reject(call, "#{call.name} takes no arguments") unless call.name == :take || values.empty?
      type, source = borrowing(call.receiver, env)
      require_present(call.receiver, type, call.name)
      require_array_item(call, type)
      item = type.last
      return array_symbol_operation(call, env, type, source) if shorthand
      case call.name
      when :uniq then array_uniq_expr(call, env, type)
      when :reverse
        [type, "(#{source}).iter().rev().cloned().collect::<Vec<_>>()"]
      when :sort
        reject(call.receiver, "sort supports Array<Integer> or Array<String>") unless %i[int string].include?(item)
        [type, "{ let mut r2r_sorted = (#{source}).to_vec(); r2r_sorted.sort(); r2r_sorted }"]
      when :take then array_take_expr(call, env, type, source)
      when :first, :last
        collection_lookup(type.last, "(#{source}).#{call.name}().cloned()")
      when :min, :max
        reject(call.receiver, "#{call.name} supports Array<Integer> or Array<String>") unless %i[int string].include?(item)
        [[:option, item], "(#{source}).iter().#{call.name}().cloned()"]
      end
    end

    def array_uniq_expr(call, env, type)
      reject(call.receiver, "uniq supports Array<Integer>, Array<String>, Array<Boolean>, or Array<UnsignedInteger>") unless %i[int string bool u64].include?(type.last) || hashable_record?(type.last)
      _, source = owned(call.receiver, env)
      [type, "{ let r2r_values = #{source}; let mut r2r_seen = std::collections::HashSet::new(); let mut r2r_unique = Vec::new(); for r2r_item in r2r_values.iter() { if r2r_seen.insert(r2r_item) { r2r_unique.push(r2r_item.clone()); } } r2r_unique }"]
    end

    def array_take_expr(call, env, type, source)
      count_type, count = owned(args(call).first, env)
      type_mismatch(args(call).first, :int, count_type, context: 'take count') unless count_type == :int
      limit = checked_runtime_value(call, 'usize::try_from(r2r_count).ok()', 'negative array take count')
      [type, "{ let r2r_values = #{source}; let r2r_count = #{count}; let r2r_limit = #{limit}; r2r_values.iter().take(r2r_limit).cloned().collect::<Vec<_>>() }"]
    end

    def symbol_block?(call)
      call.block.is_a?(Prism::BlockArgumentNode)
    end

    def symbol_block_value(call, env, item_type, binding_type: [:ref, item_type])
      symbol = call.block.expression
      method = symbol.unescaped.to_sym if symbol.is_a?(Prism::SymbolNode)
      allowed = case item_type
      when :string then %i[upcase downcase capitalize strip chomp chars lines split squeeze length empty? to_f to_i to_s]
      when :int then %i[to_f to_s even? odd? zero? positive? abs floor ceil]
      when :symbol then %i[to_s]
      when :float then %i[to_f to_s abs floor ceil]
      when :bool then %i[to_s]
      else
        if (record = @records[item_type])
          record[:fields]
        elsif item_type.is_a?(Array) && item_type.first == :object
          @objects.fetch(item_type.last)[:readers].map(&:to_sym)
        elsif item_type.is_a?(Array) && item_type.first == :vec
          %i[length empty? sum]
        else
          []
        end
      end
      reject(call.block, "&:method #{method || symbol&.slice} is not supported for #{type_name(item_type)}") unless allowed.include?(method)
      method_call = Prism.parse("r2r_symbol_item = nil\nr2r_symbol_item.#{method}").value.statements.body.last
      inner = env.merge(r2r_symbol_item: binding_type)
      result_iteration(call, env, inner, callback: true) { owned(method_call, inner) }
    end

    # A missing index and a stored nil have the same Ruby value.
    def collection_lookup(item, code)
      return [item, "(#{code}).flatten()"] if optional_value?(item)
      return [:nil, "{ let _ = #{code}; () }"] if item == :nil
      [[:option, item], code]
    end

    def collection_element_type(types)
      item = types.find { |type| type != :nil }
      return :nil unless item
      return item if optional_value?(item)
      types.any? { |type| type == :nil || optional_value?(type) } ? [:option, item] : item
    end

    def collection_element(node, expected, type, value, context: "array element")
      return value if type == expected
      if optional_value?(expected)
        return "Some(#{value})" if type == expected.last
        return "{ let _ = #{value}; None::<#{rust_type(expected.last)}> }" if type == :nil
      end
      type_mismatch(node, expected, type, context: context)
    end

    # A guard without an else skips the item when the predicate fails.
    def filter_map_block(node, env)
      return owned(node, env) unless (node.is_a?(Prism::IfNode) || node.is_a?(Prism::UnlessNode)) && !node.consequent
      reject(node, "expected one expression in filter_map guard") unless node.statements&.body&.one?
      branch = env.dup
      condition, prefix = app_condition(node, env, branch, env.dup)
      type, value = owned(node.statements.body.first, branch)
      merge_owned_moves(env, branch)
      reject(node, "cannot collect Results in filter_map") if affine_type?(type)
      return [:nil, "{ if #{condition} { #{prefix} #{value}; } }"] if type == :nil
      unless optional_value?(type)
        type = [:option, type]
        value = "Some(#{value})"
      end
      [type, "(if #{condition} { #{prefix} #{value} } else { None })"]
    end

    def array_map_result(call, source, parameter, result, code)
      if call.name == :filter_map
        case result
        when :nil then code = "{ let _ = #{code}; None::<()> }"
        when :bool then code = "(#{code}).then_some(true)"
        else
          if optional_value?(result)
            result = result.last
            code = "(#{code}).filter(|value| *value)" if result == :bool
          else
            code = "Some(#{code})"
          end
        end
      end
      adapter = call.name == :collect ? :map : call.name
      [[:vec, result], "(#{source}).iter().#{adapter}(|#{parameter}| #{code}).collect::<Vec<_>>()"]
    end

    def array_compact(call, env)
      reject(call, "#{call.name} takes no arguments or block") unless args(call).empty? && !call.block
      type, source = borrowing(call.receiver, env)
      reject(call, "#{call.name} requires a typed Array") unless type.is_a?(Array) && type.first == :vec && type.last
      item = type.last
      return array_compact_bang(call, env, type) if call.name == :compact!
      if optional_value?(item)
        [[:vec, item.last], "(#{source}).iter().flatten().cloned().collect::<Vec<_>>()"]
      elsif item == :nil
        [type, "{ let _ = #{source}; Vec::<()>::new() }"]
      else
        [type, "(#{source}).to_vec()"]
      end
    end

    def array_compact_bang(call, env, type)
      local = call.receiver
      reject(call, "compact! requires a mutable local Array") unless local.is_a?(Prism::LocalVariableReadNode) &&
        %i[vec shared].include?(env.fetch(local.name).first)
      target = var(local.name)
      target = env[local.name].first == :shared ? "#{target}.borrow_mut()" : "&mut #{target}"
      item = type.last
      return [[:option, type], "None::<#{rust_type(type)}>"] unless optional_value?(item) || item == :nil
      action = item == :nil ? "items.clear()" : "items.retain(Option::is_some)"
      result = call.equal?(@discarded_expression) ? "()" : "(items.len() != before).then(|| items.to_vec())"
      [[:option, type], "{ let mut items = #{target}; let before = items.len(); #{action}; #{result} }"]
    end

    def array_symbol_map(call, env)
      type, source = borrowing(call.receiver, env)
      reject(call.receiver, "#{call.name} expects a typed Array") unless type.is_a?(Array) && type.first == :vec && type.last
      result, value = symbol_block_value(call, env, type.last)
      reject(call.block, 'Results and native errors cannot be collected into arrays') if affine_type?(result)
      array_map_result(call, source, "v_r2r_symbol_item", result, value)
    end

    def array_symbol_operation(call, env, type, source)
      result, value = symbol_block_value(call, env, type.last)
      if call.name == :sort_by
        reject(call.block, 'sort_by key must be an integer or String') unless %i[int string].include?(result)
        _, owned_source = owned(call.receiver, env)
        return [type, "{ let mut r2r_sorted = #{owned_source}; r2r_sorted.sort_by_cached_key(|v_r2r_symbol_item| #{value}); r2r_sorted }"]
      end
      type_mismatch(call.block, :bool, result, context: "#{call.name} predicate") unless result == :bool
      filtering = %i[select filter reject].include?(call.name)
      operation = filtering ? 'filter' : 'find'
      value = "!(#{value})" if call.name == :reject
      suffix = filtering ? '.cloned().collect::<Vec<_>>()' : '.cloned()'
      output_type = filtering ? type : [:option, type.last]
      [output_type, "(#{source}).iter().#{operation}(|&v_r2r_symbol_item| #{value})#{suffix}"]
    end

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

    def to_i_runtime
      <<~'RUST'
        fn r2r_to_i(text: &str, requested_base: u32) -> Option<i64> {
            let bytes = text.as_bytes();
            let mut index = 0;
            while bytes.get(index).is_some_and(|byte| matches!(*byte, b' ' | b'\t' | b'\n' | b'\r' | 0x0b | 0x0c)) { index += 1; }
            let negative = bytes.get(index) == Some(&b'-');
            if negative || bytes.get(index) == Some(&b'+') { index += 1; }
            let prefix = if bytes.get(index) == Some(&b'0') {
                match bytes.get(index + 1).map(u8::to_ascii_lowercase) {
                    Some(b'x') => Some(16), Some(b'b') => Some(2),
                    Some(b'o') => Some(8), Some(b'd') => Some(10), _ => None,
                }
            } else { None };
            let base = if requested_base == 0 {
                prefix.unwrap_or(if bytes.get(index) == Some(&b'0') { 8 } else { 10 })
            } else { requested_base };
            if prefix == Some(base) { index += 2; }
            let mut value = 0_i64;
            let mut previous_digit = false;
            while let Some(&byte) = bytes.get(index) {
                if byte == b'_' {
                    let next = bytes.get(index + 1).and_then(|&next| r2r_digit(next));
                    if !previous_digit || !next.is_some_and(|digit| digit < base) { break; }
                    previous_digit = false;
                    index += 1;
                    continue;
                }
                let Some(digit) = r2r_digit(byte) else { break; };
                if digit >= base { break; }
                value = if negative {
                    value.checked_mul(base as i64)?.checked_sub(digit as i64)?
                } else {
                    value.checked_mul(base as i64)?.checked_add(digit as i64)?
                };
                previous_digit = true;
                index += 1;
            }
            Some(value)
        }

        fn r2r_digit(byte: u8) -> Option<u32> {
            match byte {
                b'0'..=b'9' => Some((byte - b'0') as u32),
                b'a'..=b'z' => Some((byte - b'a' + 10) as u32),
                b'A'..=b'Z' => Some((byte - b'A' + 10) as u32),
                _ => None,
            }
        }
      RUST
    end
  end
end
