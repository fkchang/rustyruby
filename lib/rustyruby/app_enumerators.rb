module RustyRuby
  module AppEnumerators
    ARRAY_ENUMERATOR_SOURCES = %i[each each_slice each_cons each_with_index map collect].freeze
    ENUMERATOR_FACTORY_METHODS = %i[to_enum enum_for].freeze
    ENUMERATOR_METHODS = %i[
      each with_index each_with_index to_a entries next rewind
      map collect select filter reject filter_map
    ].freeze
    ENUMERATOR_WINDOWS = %i[each_slice each_cons].freeze

    def enumerator_expr(call, env)
      receiver = call.receiver
      return unless receiver && (!receiver.is_a?(Prism::ConstantReadNode) || receiver.name == :ARGV)
      name = call.name
      return unless ENUMERATOR_METHODS.include?(name) || ARRAY_ENUMERATOR_SOURCES.include?(name) ||
        ENUMERATOR_FACTORY_METHODS.include?(name)
      type, = borrowing(receiver, env)
      return enumerator_operation(call, env, type) if enumerator_type?(type)
      return unless array_type?(type)
      array_enumerator_expr(call, env, type)
    end

    def enumerator_type?(type)
      type.is_a?(Array) && type.first == :enumerator
    end

    private

    def array_enumerator_expr(call, env, type)
      method = call.name
      arguments = args(call)
      if ENUMERATOR_FACTORY_METHODS.include?(method)
        reject(call, "Array##{method} does not accept a block") if call.block
        method, arguments = enumerator_factory_arguments(call)
      elsif !ARRAY_ENUMERATOR_SOURCES.include?(method) || (call.block && !ENUMERATOR_WINDOWS.include?(method))
        return
      end
      reject(call.receiver, "Array##{method} requires a typed Array") unless fully_typed_array?(type)

      handle = block_chain_handle(call.receiver, env) || shared_expression(call.receiver, env)
      source = if handle
        handle.last
      else
        _, value = owned(call.receiver, env)
        "std::rc::Rc::new(std::cell::RefCell::new(#{value}))"
      end
      generated = array_enumerator(call, env, type, source, method, arguments)
      call.block ? enumerator_consume(call, env, *generated, :each) : generated
    end

    def enumerator_factory_arguments(call)
      arguments = args(call)
      return [:each, []] if arguments.empty?
      method = arguments.first
      if !method.is_a?(Prism::SymbolNode) || !ARRAY_ENUMERATOR_SOURCES.include?(method.unescaped.to_sym)
        reject(method, "Array##{call.name} requires a literal symbol naming a supported Array enumeration method")
      end
      [method.unescaped.to_sym, arguments.drop(1)]
    end

    def array_enumerator(call, env, type, source, method, arguments)
      window = ENUMERATOR_WINDOWS.include?(method)
      count = window ? 1 : 0
      reject(call, "Array##{method} requires #{count} arguments") unless arguments.size == count
      @runtime[:enumerator] ||= enumerator_runtime
      mode = %i[map collect].include?(method)
      arity = 1
      item = type.last
      width = 0
      step = "cursor.item(items)"
      setup = "let r2r_array = #{source};"
      if window
        size = enumerator_window_size(call, env, method, arguments.first)
        setup += " let r2r_window = #{size};"
        item = type
        step = "cursor.#{method}(items, r2r_window)"
        width = method == :each_cons ? enumerator_literal_width(arguments.first) : 1
      elsif method == :each_with_index
        item = [:pair, item, :int]
        arity = 2
        index = enumerator_index(call, "0_i64")
        step = "cursor.item(items).map(|item| (item, #{index}))"
      end
      result = [:enumerator, item, type, mode, arity, width]
      [result, "{ #{setup} R2rEnumerator::new(r2r_array, move |items, cursor| #{step}) }"]
    end

    def enumerator_literal_width(argument)
      argument.is_a?(Prism::IntegerNode) ? argument.value : 1
    end

    def enumerator_window_size(call, env, method, argument)
      type, size = owned(argument, env)
      type_mismatch(argument, :int, type, context: "Array##{method} size") unless type == :int
      if argument.is_a?(Prism::IntegerNode) && !argument.value.positive?
        reject(argument, "Array##{method} requires a positive size")
      end
      checked_runtime_value(call, "usize::try_from(#{size}).ok().filter(|size| *size > 0)", "ArgumentError: Array##{method} requires a positive size")
    end

    def enumerator_index(call, offset)
      index = "i64::try_from(cursor.yielded as i128 + i128::from(#{offset})).ok()"
      checked_runtime_value(call, index, "iteration index outside i64 range")
    end

    def enumerator_operation(call, env, type)
      reject(call, "unsupported Enumerator##{call.name}") unless ENUMERATOR_METHODS.include?(call.name)
      _, source = owned(call.receiver, env)
      case call.name
      when :with_index, :each_with_index
        generated = indexed_enumerator(call, env, type, source)
        call.block ? enumerator_consume(call, env, *generated, :each) : generated
      when :each, :map, :collect
        reject(call, "Enumerator##{call.name} takes no arguments") unless args(call).empty?
        return enumerator_consume(call, env, type, source, call.name) if call.block
        return [type, source] if call.name == :each
        [type.dup.tap { |result| result[3] = true }, "(#{source}).restart()"]
      when :select, :filter, :reject, :filter_map
        reject(call, "Enumerator##{call.name} requires a block and no arguments") unless args(call).empty? && call.block
        enumerator_consume(call, env, type, source, call.name)
      else
        enumerator_simple_operation(call, type, source)
      end
    end

    def indexed_enumerator(call, env, type, source)
      arguments = args(call)
      maximum = call.name == :with_index ? 1 : 0
      reject(call, "Enumerator##{call.name} accepts #{maximum == 1 ? 'at most one argument' : 'no arguments'}") if arguments.size > maximum
      offset = if arguments.empty?
        "0_i64"
      else
        offset_type, offset_code = owned(arguments.first, env)
        if offset_type == :nil
          "{ let _ = #{offset_code}; 0_i64 }"
        else
          type_mismatch(arguments.first, :int, offset_type, context: "with_index offset") unless offset_type == :int
          offset_code
        end
      end
      index = enumerator_index(call, "r2r_offset")
      result = [:enumerator, [:pair, type[1], :int], type[2], type[3], 2, [type[5], 0]]
      [result, <<~RUST.strip]
        {
          let r2r_parent = #{source};
          let r2r_offset = #{offset};
          r2r_parent.transform(move |item, cursor| (item, #{index}))
        }
      RUST
    end

    def enumerator_simple_operation(call, type, source)
      reject(call, "Enumerator##{call.name} takes no arguments or block") unless args(call).empty? && !call.block
      case call.name
      when :to_a, :entries
        [[:vec, type[1]], "(#{source}).items().collect::<Vec<_>>()"]
      when :next
        [type[1], checked_runtime_value(call, "(#{source}).next()", "StopIteration: iteration reached an end")]
      when :rewind
        [type, "{ let r2r_enum = #{source}; r2r_enum.rewind(); r2r_enum }"]
      end
    end

    def enumerator_consume(call, env, type, source, operation)
      item_type, array, map_backed = type.drop(1)
      collecting = operation != :each || map_backed
      inner = env.dup
      if symbol_block?(call)
        bindings, compiled = enumerator_symbol_block(call, env, type, operation, collecting)
      else
        bindings, body = enumerator_block(call, inner, type, operation)
        compiled = if collecting
          enumerator_collection_body(call, env, inner, body, operation, item_type)
        else
          result_iteration(call, env, inner) { body.map { |part| block_chain_statement(part, inner) }.join("\n") }
        end
      end
      if collecting
        result, code = compiled
        output = "let mut r2r_output = Vec::new();"
        tail = "r2r_output"
      elsif call.equal?(@discarded_expression)
        result, code = :nil, compiled
        tail = "()"
      else
        result, code = [:shared, array], compiled
        tail = "r2r_enum.array()"
      end
      [result, <<~RUST.strip]
        {
          let r2r_enum = #{source};
          #{output}
          for r2r_item in r2r_enum.items() {
            #{bindings}
            #{code}
          }
          #{tail}
        }
      RUST
    end

    def enumerator_packs_items?(operation)
      %i[select filter reject].include?(operation)
    end

    def enumerator_block(call, env, type, operation)
      block = call.block
      reject(call, "#{call.name} requires an ordinary block") unless block.is_a?(Prism::BlockNode)
      parameters = block.parameters
      declaration = parameters.parameters if parameters.is_a?(Prism::BlockParametersNode)
      if parameters && (!parameters.is_a?(Prism::BlockParametersNode) || !parameters.locals.empty? ||
          (declaration && declaration.requireds != declaration.compact_child_nodes))
        reject(block, "#{call.name} accepts only required block parameters")
      end
      targets = declaration&.requireds || []
      reject(block, "expected ordinary Enumerator block statements") unless block.body.nil? || block.body.is_a?(Prism::StatementsNode)
      item, arity, width = type.values_at(1, 4, 5)
      unpack = (arity == 2 && !enumerator_packs_items?(operation)) || targets.size > 1
      bindings = if targets.empty?
        []
      elsif unpack
        enumerator_unpack(targets, env, item, width, "r2r_item")
      else
        [enumerator_bind(targets.first, env, item, width, "r2r_item")]
      end
      [bindings.join("\n"), block.body&.body || []]
    end

    def enumerator_unpack(targets, env, item, width, code)
      if item.is_a?(Array) && item.first == :pair
        reject(targets.last, "Enumerator yields at most two values here") if targets.size > 2
        return targets.each_with_index.map do |target, index|
          extent = width.is_a?(Array) ? width[index] : 0
          enumerator_bind(target, env, item[index + 1], extent, "#{code}.#{index}")
        end
      end
      reject(targets.first, "Enumerator destructuring needs an Array or a pair") unless array_type?(item)
      targets.each_with_index.map do |target, index|
        if index < width
          enumerator_bind(target, env, item.last, 0, "#{code}[#{index}]")
        else
          type, value = collection_lookup(item.last, "#{code}.get(#{index}).cloned()")
          enumerator_bind(target, env, type, 0, "(#{value})")
        end
      end
    end

    def enumerator_bind(target, env, item, width, code)
      if target.is_a?(Prism::MultiTargetNode)
        unless !target.rest && target.rights.empty? && target.lefts.all? { |part| part.is_a?(Prism::RequiredParameterNode) }
          reject(target, "Enumerator blocks support simple destructured parameters")
        end
        return enumerator_unpack(target.lefts, env, item, width, code).join("\n")
      end
      reject(target, "expected an Enumerator block parameter") unless target.is_a?(Prism::RequiredParameterNode)
      env[target.name] = item
      "let mut #{var(target.name)} = #{code}.clone();"
    end

    def enumerator_symbol_block(call, env, type, operation, collecting)
      item, arity = type.values_at(1, 4)
      if arity == 2 && !enumerator_packs_items?(operation)
        reject(call.block, "use an explicit block for an indexed Enumerator")
      end
      result, value = symbol_block_value(call, env, item, binding_type: item)
      compiled = if collecting
        output, push = enumerator_collect_item(call, result, value, operation, item)
        [[:vec, output], push]
      else
        "let _ = #{value};"
      end
      ["let v_r2r_symbol_item = r2r_item.clone();", compiled]
    end

    def enumerator_collection_body(call, env, inner, body, operation, item_type)
      reject_block_chain_control(call.block, call.name)
      result_iteration(call, env, inner, callback: true) do
        prefix = body[0...-1].map { |part| block_chain_statement(part, inner) }.join("\n")
        result, value = enumerator_block_value(body.last, inner, operation)
        reject(call, "Results and native errors cannot be collected into arrays yet") if affine_type?(result)
        type, push = enumerator_collect_item(call, result, value, operation, item_type)
        [[:vec, type], "#{prefix}\n#{push}"]
      end
    end

    def enumerator_block_value(node, env, operation)
      return [:nil, "()"] unless node
      return filter_map_block(node, env) if operation == :filter_map
      type, value = block_chain_result(node, env)
      if type.is_a?(Array) && type.first == :shared
        [type.last, "(*(#{value}).borrow()).clone()"]
      else
        [type, value]
      end
    end

    def enumerator_collect_item(call, type, value, operation, item_type)
      case operation
      when :select, :filter, :reject
        predicate = logical_truth(type, value)
        predicate = "!(#{predicate})" if operation == :reject
        [item_type, "if #{predicate} { r2r_output.push(r2r_item); }"]
      when :filter_map
        return [:nil, "let _ = #{value}; if false { r2r_output.push(()); }"] if type == :nil
        return [:bool, "if #{value} { r2r_output.push(true); }"] if type == :bool
        if optional_value?(type)
          option = type.last == :bool ? "(#{value}).filter(|value| *value)" : value
          return [type.last, "if let Some(r2r_value) = #{option} { r2r_output.push(r2r_value); }"]
        end
        [type, "r2r_output.push(#{value});"]
      else
        reject(call, "cannot infer Enumerator block result Array element type") if array_type?(type) && !fully_typed_array?(type)
        [type, "r2r_output.push(#{value});"]
      end
    end

    def enumerator_runtime
      <<~'RUST'
        use std::cell::RefCell as R2rEnumCell;
        use std::collections::VecDeque as R2rEnumBuffer;
        use std::rc::Rc as R2rEnumRc;

        struct R2rEnumeratorCursor<S> {
            position: usize,
            yielded: usize,
            ended: bool,
            window: R2rEnumBuffer<S>,
        }
        impl<S> R2rEnumeratorCursor<S> {
            fn new() -> Self {
                Self { position: 0, yielded: 0, ended: false, window: R2rEnumBuffer::new() }
            }
        }
        #[allow(dead_code)]
        impl<S: Clone> R2rEnumeratorCursor<S> {
            fn item(&mut self, items: &[S]) -> Option<S> {
                let item = items.get(self.position)?.clone();
                self.position += 1;
                Some(item)
            }
            fn each_slice(&mut self, items: &[S], width: usize) -> Option<Vec<S>> {
                let remaining = items.get(self.position..)?;
                if remaining.is_empty() { return None; }
                let length = width.min(remaining.len());
                self.position += length;
                self.ended = length < width;
                Some(remaining[..length].to_vec())
            }
            fn each_cons(&mut self, items: &[S], width: usize) -> Option<Vec<S>> {
                if self.window.is_empty() && items.len() < width { return None; }
                while self.window.len() < width {
                    let item = self.item(items)?;
                    self.window.push_back(item);
                }
                let result = self.window.iter().cloned().collect();
                self.window.pop_front();
                Some(result)
            }
        }

        type R2rEnumeratorStep<T, S> = dyn Fn(&[S], &mut R2rEnumeratorCursor<S>) -> Option<T>;
        struct R2rEnumerator<T, S> {
            array: R2rEnumRc<R2rEnumCell<Vec<S>>>,
            step: R2rEnumRc<R2rEnumeratorStep<T, S>>,
            cursor: R2rEnumRc<R2rEnumCell<R2rEnumeratorCursor<S>>>,
        }
        impl<T, S> Clone for R2rEnumerator<T, S> {
            fn clone(&self) -> Self {
                Self { array: self.array.clone(), step: self.step.clone(), cursor: self.cursor.clone() }
            }
        }
        #[allow(dead_code)]
        impl<T: 'static, S: 'static> R2rEnumerator<T, S> {
            fn new(
                array: R2rEnumRc<R2rEnumCell<Vec<S>>>,
                step: impl Fn(&[S], &mut R2rEnumeratorCursor<S>) -> Option<T> + 'static,
            ) -> Self {
                Self { array, step: R2rEnumRc::new(step), cursor: R2rEnumRc::new(R2rEnumCell::new(R2rEnumeratorCursor::new())) }
            }
            fn array(&self) -> R2rEnumRc<R2rEnumCell<Vec<S>>> {
                self.array.clone()
            }
            fn restart(&self) -> Self {
                Self { array: self.array(), step: self.step.clone(), cursor: R2rEnumRc::new(R2rEnumCell::new(R2rEnumeratorCursor::new())) }
            }
            fn transform<U: 'static>(
                &self,
                transform: impl Fn(T, &R2rEnumeratorCursor<S>) -> U + 'static,
            ) -> R2rEnumerator<U, S> {
                let step = self.step.clone();
                R2rEnumerator::new(self.array(), move |items, cursor| {
                    step(items, cursor).map(|item| transform(item, cursor))
                })
            }
            fn advance(&self, cursor: &mut R2rEnumeratorCursor<S>) -> Option<T> {
                if cursor.ended { return None; }
                let item = (self.step)(&self.array.borrow(), cursor);
                if item.is_some() {
                    cursor.yielded += 1;
                } else {
                    cursor.ended = true;
                }
                item
            }
            fn items(&self) -> impl Iterator<Item = T> + '_ {
                let mut cursor = R2rEnumeratorCursor::new();
                std::iter::from_fn(move || self.advance(&mut cursor))
            }
            fn next(&self) -> Option<T> {
                self.advance(&mut self.cursor.borrow_mut())
            }
            fn rewind(&self) {
                *self.cursor.borrow_mut() = R2rEnumeratorCursor::new();
            }
        }
      RUST
    end
  end
end
