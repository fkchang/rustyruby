require_relative "app_hash_runtime"
require_relative "app_local_hashes"
require_relative "app_hash_types"
require_relative "app_hash_operations"
require_relative "app_hash_mutations"

module RustyRuby
  module AppHashes
    include AppHashTypes
    include AppLocalHashes
    include AppHashOperations
    include AppHashMutations
    HASH_METHODS = (%i[[] fetch dig keys values key? length empty? sort_by] + HASH_OPERATIONS + HASH_MUTATIONS).freeze

    def hash_literal(node, env, value_hint: nil)
      if @local_tables&.include?(node)
        entries = node.elements.map { |p| "(#{owned(p.key, env).last}, #{owned(p.value, env).last})" }
        return [[:hash, :int, :int, false], "std::collections::HashMap::from([#{entries.join(', ')}])"]
      end
      @runtime[:hash] = HASH_RUNTIME
      type = [:hash, nil, nil, false]
      entries = node.elements.map do |pair|
        reject(pair, "expected a hash key and value") unless pair.is_a?(Prism::AssocNode)
        [pair, *owned(pair.key, env), *owned(pair.value, env)]
      end
      element = collection_element_type(entries.map { |entry| entry[3] })
      if element == :nil && value_hint
        element = optional_value?(value_hint) ? value_hint : [:option, value_hint]
      end
      items = entries.map do |pair, kt, k, vt, v|
        if optional_value?(element)
          v = collection_element(pair.value, element, vt, v, context: "hash value")
          vt = element
        end
        hash_types(pair, type, kt, vt, key_node: pair.key, value_node: pair.value)
        "h.set(#{k}, #{v});"
      end
      [type, "{ let mut h = R2rHash::new(None); #{items.join(' ')} h }"]
    end

    def hash_types(node, type, kt, vt, key_node: node, value_node: node)
      fill_hash_type(vt, type[2])
      type_mismatch(key_node, type[1], kt, context: "hash key") if type[1] && type[1] != kt
      type_mismatch(value_node, type[2], vt, context: "hash value") if type[2] && type[2] != vt
      reject(node, "expected String, Symbol or Integer hash key") unless [:string, :symbol, :int].include?(kt) || hashable_record?(kt)
      reject(node, "expected scalar, Data with scalar fields or fully typed nested hash value") unless hash_value_type?(vt)
      type[1] ||= kt
      type[2] ||= vt
    end

    # Borrow only during the predicate. Evaluate key and default before
    # taking the RefCell guard, including on hits.
    def borrowed_fetch_empty(node, env)
      fetch = node.receiver
      return unless args(node).empty? && !node.block && fetch.is_a?(Prism::CallNode) &&
        fetch.name == :fetch && !fetch.safe_navigation? && !fetch.block && args(fetch).size == 2 &&
        fetch.receiver.is_a?(Prism::LocalVariableReadNode)
      type = env[fetch.receiver.name]
      type = type.last if type.is_a?(Array) && type.first == :ref
      return unless type.is_a?(Array) && type.first == :hash && type[2] == :string
      key, fallback = args(fetch)
      return unless fallback.is_a?(Prism::StringNode)
      _, receiver = borrowing(fetch.receiver, env)
      kt, expression = owned(key, env)
      type_mismatch(key, type[1], kt, context: "hash key") unless kt == type[1]
      literal = rust_string(fallback.unescaped)
      [:bool, "{ let table = (*(#{receiver})).clone(); let key = #{expression}; table.string_empty(&key, #{literal}) }"]
    end

    def hash_expr(call, env)
      return local_table_call(call, env) if @local_tables&.include?(call)
      typed = typed_hash_constructor(call)
      return typed if typed
      if call.name == :new && call.receiver.is_a?(Prism::ConstantReadNode) && call.receiver.name == :Hash
        reject(call, "expected Hash.new or Hash.new(default)") unless args(call).size <= 1 && !call.block
        @runtime[:hash] = HASH_RUNTIME
        if args(call).empty?
          return [[:hash,nil,nil,false], "R2rHash::new(None)"]
        end
        t, v = owned(args(call).first, env)
        reject(call, "expected scalar hash default") unless [:string, :symbol, :bool, :int, :float].include?(t)
        return [[:hash,nil,t,true], "R2rHash::new(Some(#{v}))"]
      end
      return unless call.receiver && HASH_METHODS.include?(call.name)
      type, receiver = borrowing(call.receiver, env)
      require_present(call.receiver, type, call.name) if type.is_a?(Array) && type.first == :option && type.last.is_a?(Array) && type.last.first == :hash
      return local_count_fetch(call, env, receiver) if type == :local_counts && call.name == :fetch
      return unless type.is_a?(Array) && type.first == :hash
      return hash_mutation(call, env, type, "(*(#{receiver})).clone()") if HASH_MUTATIONS.include?(call.name)
      return hash_operation(call, env, type, receiver) if HASH_OPERATIONS.include?(call.name)
      return hash_dig(call, env, type) if call.name == :dig
      if call.name == :sort_by
        reject(call, "hash sort_by takes only a block") unless args(call).empty?
        names, body = block_parts(call, 2)
        reject(call, "expected one sort key expression") unless body.one?
        inner = env.merge(names[0] => [:ref,type[1]], names[1] => [:ref,type[2]])
        key_type, key = result_iteration(call, env, inner, callback: true) { owned(body.first, inner) }
        reject(call, "sort key must be integer or string") unless [:int,:string].include?(key_type)
        pattern = names.map { |name| var(name) }.join(", ")
        return [[:vec, [:pair,type[1],type[2]]], "{ let mut pairs = (#{receiver}).entries(); pairs.sort_by_cached_key(|(#{pattern})| #{key}); pairs }"]
      end
      return hash_lookup(call, env, type, "(*(#{receiver})).clone()") if call.name == :fetch
      reject(call, "hash access does not take a block") if call.block
      if %i[keys values length empty?].include?(call.name)
        reject(call, "#{call.name} takes no arguments") unless args(call).empty?
        return [:bool, "(#{receiver}).is_empty()"] if call.name == :empty?
        return [:int, "(#{receiver}).len() as i64"] if call.name == :length
        index = call.name == :keys ? 0 : 1
        return [[:vec,type[index + 1]], "(#{receiver}).#{call.name}()"]
      end
      values = args(call)
      reject(call, "invalid hash lookup arguments") unless values.one?
      kt, k = borrowing(values.first, env)
      type[1] ||= kt if %i[string symbol int].include?(kt)
      unless type[2]
        reject(call, "Cannot infer the value type of #{call.receiver.slice} before #{call.name}. Store a typed value or use Hash.of(#{type_name(kt)}, Integer).new for integer values. See rustyrb catalog Hash#[]")
      end
      type_mismatch(values.first, type[1], kt, context: "hash key") unless kt == type[1]
      return [:bool, "(#{receiver}).contains_key(#{k})"] if call.name == :key?
      lookup = "h.get(#{k})"
      if type[3]
        lookup += ".or_else(|| h.default_value()).unwrap()"
      else
        return collection_lookup(type[2], "{ let h = #{receiver}; #{lookup} }")
      end
      [type[2], "{ let h = #{receiver}; #{lookup} }"]
    end

    def hash_dig(call, env, type)
      reject(call, 'dig requires one or more keys and no block') if args(call).empty? || call.block
      _, source = owned(call.receiver, env)
      current = type
      bindings = ["let r2r_hash_0 = #{source};"]
      keys = args(call).each_with_index.map do |argument, index|
        reject(argument, "dig cannot continue through #{type_name(current)}") unless current.is_a?(Array) && current.first == :hash && current[1] && current[2]
        key_type, key = owned(argument, env)
        type_mismatch(argument, current[1], key_type, context: "dig key #{index + 1}") unless key_type == current[1]
        bindings << "let r2r_key_#{index} = #{key};"
        layer = current
        current = current[2]
        layer
      end
      reject(call, 'dig through an intermediate hash default is not supported') if keys[0...-1].any? { |layer| layer[3] }
      lookup = 'r2r_hash_0.get(&r2r_key_0)'
      lookup += '.or_else(|| r2r_hash_0.default_value())' if keys.one? && keys.first[3]
      keys[1..].each_with_index do |layer, offset|
        index = offset + 1
        lookup += ".and_then(|r2r_hash_#{index}| r2r_hash_#{index}.get(&r2r_key_#{index})#{layer[3] ? ".or_else(|| r2r_hash_#{index}.default_value())" : ''})"
      end
      if keys.one? && keys.first[3]
        [current, "{ #{bindings.join(' ')} #{lookup}.expect(\"hash default missing\") }"]
      else
        collection_lookup(current, "{ #{bindings.join(' ')} #{lookup} }")
      end
    end

    # A missing key selects the handler lazily. Errors raised while evaluating
    # the fallback must still propagate to the caller.
    def rescued_fetch(node, env)
      handler = node.rescue_clause
      body = node.statements&.body
      lookup = body&.first
      unless handler && !node.ensure_clause && !node.else_clause && !handler.subsequent && !handler.reference &&
          handler.exceptions.one? && handler.exceptions.first.slice == "KeyError" &&
          handler.statements&.body&.one? && body&.one? && lookup.is_a?(Prism::CallNode) &&
          lookup.name == :fetch && lookup.receiver && !lookup.block && args(lookup).one?
        reject(node, "expected a hash fetch with a single rescue KeyError fallback")
      end
      type, receiver = borrowing(lookup.receiver, env)
      reject(lookup, "rescue KeyError expects a hash") unless type.is_a?(Array) && type.first == :hash
      kt, key = borrowing(args(lookup).first, env)
      type_mismatch(args(lookup).first, type[1], kt, context: "hash key") unless kt == type[1]
      fallback_type, fallback = owned(handler.statements.body.first, env)
      reject(handler, "fallback must match the hash value type") unless fallback_type == type[2]
      [type[2], "match (#{receiver}).get(#{key}) { Some(value) => value, None => #{fallback} }"]
    end

    def hash_statement(node, env)
      result = hash_assignment_expr(node, env)
      "#{result.last};" if result
    end

    def hash_assignment_expr(node, env)
      increment = node.is_a?(Prism::IndexOperatorWriteNode)
      return unless increment || (node.is_a?(Prism::CallNode) && node.name == :[]=)
      return unless node.receiver
      return local_table_call(node, env) if @local_tables&.include?(node)
      type, receiver = owned(node.receiver, env)
      if type.is_a?(Array) && type.first == :option && type.last.is_a?(Array) && type.last.first == :hash
        require_present(node.receiver, type, "nested hash mutation")
      end
      return unless type.is_a?(Array) && type.first == :hash
      hash_store(node, env, type, receiver, increment: increment)
    end

    def hash_store(node, env, type, receiver, increment: false)
      values = args(node).dup
      value = increment ? node.value : values.pop
      reject(node, "expected one hash key") unless values.one? && !node.block
      kt, key = owned(values.first, env)
      vt, val = owned(value, env)
      if !increment && optional_value?(type[2])
        stored = collection_element(value, type[2], vt, "value.clone()", context: "hash value")
        hash_types(node, type, kt, type[2], key_node: values.first)
        return [vt, "{ let h = #{receiver}; let key = #{key}; let value = #{val}; h.set(key, #{stored}); value }"]
      end
      hash_types(node, type, kt, vt, key_node: values.first, value_node: value)
      if increment
        reject(node, "expected integer hash +=") unless node.binary_operator == :+ && vt == :int
        prior = checked_runtime_value(node, "h.get(&key).or_else(|| h.default_value())", "missing integer key")
        [vt, "{ let h = #{receiver}; let key = #{key}; let before = #{prior}; let value = #{checked_runtime_value(node, "before.checked_add(#{val})", "integer outside i64 range")}; h.set(key, value); value }"]
      else
        [vt, "{ let h = #{receiver}; let key = #{key}; let value = #{val}; h.set(key, value.clone()); value }"]
      end
    end
  end
end
