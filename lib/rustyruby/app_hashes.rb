module RustyRuby
  module AppHashes
    HASH_RUNTIME = <<~RUST
      #[allow(dead_code)]
      #[derive(Clone, Debug)]
      struct R2rHash<K,V> { entries: Vec<(K,V)>, indices: std::collections::HashMap<K,usize>, default: Option<V> }
      impl<K: Eq + std::hash::Hash + Clone,V: PartialEq> PartialEq for R2rHash<K,V> {
          fn eq(&self, other: &Self) -> bool {
              self.entries.len() == other.entries.len() && self.entries.iter().all(|(k,v)| other.get(k) == Some(v))
          }
      }
      impl<K: Eq + std::hash::Hash + Clone,V> R2rHash<K,V> {
          fn get<Q: ?Sized + Eq + std::hash::Hash>(&self, key: &Q) -> Option<&V> where K: std::borrow::Borrow<Q> {
              self.indices.get(key).map(|&index| &self.entries[index].1)
          }
          fn set(&mut self, key: K, value: V) {
              if let Some(&index) = self.indices.get(&key) {
                  self.entries[index].1 = value;
              } else {
                  self.indices.insert(key.clone(), self.entries.len());
                  self.entries.push((key,value));
              }
          }
      }
    RUST

    def hash_literal(node, env)
      @runtime[:hash] = HASH_RUNTIME
      type = [:hash, nil, nil, false]
      items = node.elements.map do |pair|
        reject(pair, "expected a hash key and value") unless pair.is_a?(Prism::AssocNode)
        kt, k = owned(pair.key, env)
        vt, v = owned(pair.value, env)
        hash_types(pair, type, kt, vt)
        "h.set(#{k}, #{v});"
      end
      [type, "{ let mut h = R2rHash { entries: Vec::new(), indices: std::collections::HashMap::new(), default: None }; #{items.join(' ')} h }"]
    end

    def hash_types(node, type, kt, vt)
      reject(node, "expected String, Symbol or Integer hash key") unless [:string, :symbol, :int].include?(kt)
      reject(node, "expected scalar hash value") unless [:string, :symbol, :bool, :int, :float].include?(vt)
      type[1] ||= kt
      type[2] ||= vt
      reject(node, "inconsistent hash key or value type") unless type[1,2] == [kt, vt]
    end

    def hash_expr(call, env)
      if call.name == :new && call.receiver.is_a?(Prism::ConstantReadNode) && call.receiver.name == :Hash
        reject(call, "expected Hash.new(default)") unless args(call).one? && !call.block
        t, v = owned(args(call).first, env)
        reject(call, "expected scalar hash default") unless [:string, :symbol, :bool, :int, :float].include?(t)
        @runtime[:hash] = HASH_RUNTIME
        return [[:hash,nil,t,true], "R2rHash { entries: Vec::new(), indices: std::collections::HashMap::new(), default: Some(#{v}) }"]
      end
      return unless %i[[] fetch keys values key? length empty? sort_by].include?(call.name) && call.receiver
      type, receiver = borrowing(call.receiver, env)
      return unless type.is_a?(Array) && type.first == :hash
      if call.name == :sort_by
        reject(call, "hash sort_by takes only a block") unless args(call).empty?
        names, body = block_parts(call, 2)
        reject(call, "expected one sort key expression") unless body.one?
        inner = env.merge(names[0] => [:ref,type[1]], names[1] => [:ref,type[2]])
        key_type, key = owned(body.first, inner)
        reject(call, "sort key must be integer or string") unless [:int,:string].include?(key_type)
        pattern = names.map { |name| var(name) }.join(", ")
        return [[:vec, [:pair,type[1],type[2]]], "{ let mut pairs = (#{receiver}).entries.clone(); pairs.sort_by_cached_key(|(#{pattern})| #{key}); pairs }"]
      end
      reject(call, "hash access does not take a block") if call.block
      if %i[keys values length empty?].include?(call.name)
        reject(call, "#{call.name} takes no arguments") unless args(call).empty?
        items = "(#{receiver}).entries"
        return [:bool, "#{items}.is_empty()"] if call.name == :empty?
        return [:int, "#{items}.len() as i64"] if call.name == :length
        index = call.name == :keys ? 0 : 1
        return [[:vec,type[index + 1]], "#{items}.iter().map(|entry| entry.#{index}.clone()).collect::<Vec<_>>()"]
      end
      values = args(call)
      reject(call, "invalid hash lookup arguments") unless values.one? || (call.name == :fetch && values.size == 2)
      kt, k = borrowing(values.first, env)
      reject(call, "hash key type mismatch") unless kt == type[1]
      return [:bool, "(#{receiver}).indices.contains_key(#{k})"] if call.name == :key?
      lookup = "h.get(#{k}).cloned()"
      if call.name == :fetch && values.size == 2
        vt, fallback = owned(values.last, env)
        reject(call, "hash fallback type mismatch") unless vt == type[2]
        lookup += ".unwrap_or(#{fallback})"
      elsif call.name == :fetch
        lookup += '.expect("key not found")'
      elsif type[3]
        lookup += ".or_else(|| h.default.clone()).unwrap()"
      else
        return [[:option,type[2]], "{ let h = #{receiver}; #{lookup} }"]
      end
      [type[2], "{ let h = #{receiver}; #{lookup} }"]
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
      reject(lookup, "hash key type mismatch") unless kt == type[1]
      fallback_type, fallback = owned(handler.statements.body.first, env)
      reject(handler, "fallback must match the hash value type") unless fallback_type == type[2]
      [type[2], "match (#{receiver}).get(#{key}).cloned() { Some(value) => value, None => #{fallback} }"]
    end

    def hash_statement(node, env)
      increment = node.is_a?(Prism::IndexOperatorWriteNode)
      return unless increment || (node.is_a?(Prism::CallNode) && node.name == :[]=)
      return unless node.receiver.is_a?(Prism::LocalVariableReadNode)
      type = env[node.receiver.name]
      return unless type.is_a?(Array) && type.first == :hash
      values = args(node).dup
      value = increment ? node.value : values.pop
      reject(node, "expected one hash key") unless values.one? && !node.block
      kt, key = owned(values.first, env)
      vt, val = owned(value, env)
      hash_types(node, type, kt, vt)
      name = var(node.receiver.name)
      if increment
        reject(node, "expected integer hash +=") unless node.binary_operator == :+ && vt == :int
        prior = "#{name}.get(&key).or(#{name}.default.as_ref()).expect(\"missing integer key\")"
        "{ let key = #{key}; let before = *#{prior}; let value = before.checked_add(#{val}).expect(\"integer overflow\"); #{name}.set(key, value); }"
      else
        "{ let key = #{key}; let value = #{val}; #{name}.set(key, value); }"
      end
    end
  end
end
