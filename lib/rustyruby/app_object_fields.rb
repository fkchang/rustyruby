module RustyRuby
  module AppObjectFields
    OBJECT_TYPE = Object.new.freeze
    INSTANCE_WRITES = [Prism::InstanceVariableWriteNode, Prism::InstanceVariableOrWriteNode,
      Prism::InstanceVariableAndWriteNode, Prism::InstanceVariableOperatorWriteNode].freeze

    def object_type?(type)
      type.is_a?(Array) && type.first == :object
    end

    def mutable_object?(name)
      @objects.fetch(name)[:writes].any?
    end

    def instance_fields_written(node)
      return [] unless node
      return [] if node.is_a?(Prism::DefNode)
      fields = node.compact_child_nodes.flat_map { |child| instance_fields_written(child) }
      fields.unshift(instance_field_name(node)) if INSTANCE_WRITES.any? { |kind| node.is_a?(kind) }
      fields
    end

    def instance_field_name(node)
      node.name.to_s.delete_prefix("@")
    end

    def object_items
      @objects.filter_map do |name, klass|
        next unless klass[:fields]
        fields = klass[:fields].map do |field, type|
          storage = if late_object_field?(klass, field)
            if @persistent_locals
              "R2rObjectSlot"
            else
              type = klass.dig(:late_types, field) || :nil
              "R2rObjectSlot<#{rust_type(type)}>"
            end
          elsif klass[:writes].include?(field)
            "std::cell::RefCell<#{rust_type(type)}>"
          else
            rust_type(type)
          end
          "f_#{field}: #{storage}"
        end
        attribute = mutable_object?(name) ? "#[allow(dead_code)]" : "#[derive(Clone)]"
        "#{attribute}\nstruct O_#{name} { #{fields.join(', ')} }"
      end
    end

    def object_initializers(ctor, env, klass, call)
      fields = {}
      assignments = {}
      (ctor&.body&.body || []).each do |stmt|
        field, value_node = object_initializer(stmt, klass)
        reject(stmt, "duplicate initializer field") if fields.key?(field)
        type, value = owned(value_node, env)
        # Later construction can supply the key type of an empty Hash.new(default).
        previous = klass[:fields]&.fetch(field, nil)
        if previous.is_a?(Array) && previous.first == :hash && type.is_a?(Array) && type.first == :hash
          previous[1] ||= type[1]
          type[1] ||= previous[1]
        end
        check_object_field_value(stmt, type)
        fields[field] = type
        assignments[field] = value
      end
      klass[:writes].each { |field| fields[field] ||= :nil }
      reject(call, "inconsistent constructor field types") if klass[:fields] && klass[:fields] != fields
      klass[:fields] = fields
      fields.map do |field, _|
        value = assignments[field]
        if late_object_field?(klass, field)
          @runtime[:object_slot] = @persistent_locals ? REPL_OBJECT_SLOT : OBJECT_SLOT
          value = value ? "{ let _ = #{value}; R2rObjectSlot::nil() }" : "R2rObjectSlot::default()"
        elsif klass[:writes].include?(field)
          value = "std::cell::RefCell::new(#{value})"
        end
        "f_#{field}: #{value}"
      end
    end

    def object_initializer(node, klass)
      return [instance_field_name(node), node.value] if node.is_a?(Prism::InstanceVariableWriteNode)
      if node.is_a?(Prism::CallNode) && node.attribute_write? && node.receiver.is_a?(Prism::SelfNode) &&
          args(node).one? && !node.block && !klass[:methods].key?(node.name)
        field = node.name.to_s.delete_suffix("=")
        return [field, args(node).first] if klass[:writers].include?(field)
      end
      reject(node, "expected an instance field assignment in initialize")
    end

    def late_object_field?(klass, field)
      klass[:fields][field] == :nil && klass[:writes].include?(field)
    end

    def object_field_type(klass, field)
      return klass[:fields][field] unless late_object_field?(klass, field)
      if (type = klass.dig(:late_types, field))
        type == :nil ? :nil : [:option, type]
      end
    end

    def check_object_field_value(node, type)
      reject(node, "Results and native errors cannot be stored in class fields yet") if affine_type?(type)
      reject(node, "opaque native value cannot be stored in a class field") if type.is_a?(Array) && type.first == :surface
    end

    def infer_object_field_type(node, klass, field, type)
      check_object_field_value(node, type)
      return object_field_type(klass, field) unless late_object_field?(klass, field)
      return object_field_type(klass, field) if type == :nil
      reject(node, "cannot infer a complete type for instance variable @#{field}") if type.is_a?(Array) && type.flatten.include?(nil)
      inferred = optional_value?(type) ? type.last : type
      klass[:late_types] ||= {}
      klass[:late_types][field] ||= inferred
      object_field_type(klass, field)
    end

    def object_field_read(node, klass, field, receiver)
      type = object_field_type(klass, field)
      reject(node, "cannot infer type of instance variable @#{field}; assign a typed value before reading it") unless type
      access = "(#{receiver}).f_#{field}"
      if late_object_field?(klass, field)
        return [:nil, "{ let _ = #{receiver}; () }"] if type == :nil
        type_argument = @persistent_locals ? "::<#{rust_type(type.last)}>" : ""
        [type, "#{access}.read#{type_argument}()"]
      elsif klass[:writes].include?(field)
        [type, "{ let r2r_field = #{access}.borrow().clone(); r2r_field }"]
      elsif klass[:writes].any?
        [type, "#{access}.clone()"]
      else
        [[:ref, type], "&#{access}"]
      end
    end

    def instance_field_read(node, env)
      return unless (type = env[OBJECT_TYPE])
      klass = @objects.fetch(type.last)
      field = instance_field_name(node)
      reject(node, "unknown instance variable @#{field}") unless klass[:fields].key?(field)
      object_field_read(node, klass, field, "this")
    end

    def object_field_assignment(node, klass, field, receiver, term)
      type, value = term
      stored_type = infer_object_field_type(node, klass, field, type)
      write = object_field_store(node, klass, field, stored_type, type, "r2r_value.clone()")
      [type, "{ let r2r_object = #{receiver}; let r2r_value = #{value}; #{write} r2r_value }"]
    end

    def object_field_store(node, klass, field, stored_type, type, value)
      storage = "r2r_object.f_#{field}"
      if late_object_field?(klass, field)
        return "#{storage}.clear();" if type == :nil
        stored = collection_element(node, stored_type, type, value, context: "instance variable @#{field}")
        inspect = inspect_value(stored_type.last, "r2r_item")
        "#{storage}.write(#{stored}, |r2r_item| #{inspect});"
      else
        stored = collection_element(node, stored_type, type, value, context: "instance variable @#{field}")
        "*#{storage}.borrow_mut() = #{stored};"
      end
    end

    def object_field_write(node, env)
      if INSTANCE_WRITES.any? { |kind| node.is_a?(kind) }
        klass = @objects[env[OBJECT_TYPE]&.last]
        reject(node, "instance variable assignment requires an instance method") unless klass
        field = instance_field_name(node)
        receiver = "this"
      else
        reject(node, "safe navigation assignment is unsupported") if node.safe_navigation?
        type, receiver = borrowing(node.receiver, env)
        reject(node, "compound attribute assignment requires a typed object") unless object_type?(type)
        klass = @objects.fetch(type.last)
        field = node.read_name.to_s
        unless klass[:writers].include?(field) && klass[:readers].include?(field) &&
            !klass[:methods].key?(node.read_name) && !klass[:methods].key?(node.write_name)
          reject(node, "compound attribute assignment requires attr_accessor")
        end
      end
      case node
      when Prism::InstanceVariableWriteNode
        object_field_assignment(node.value, klass, field, receiver, owned(node.value, env))
      when Prism::InstanceVariableOperatorWriteNode, Prism::CallOperatorWriteNode
        compound_object_field(node, env, klass, field, receiver)
      else
        logical_object_field(node, env, klass, field, receiver)
      end
    end

    def compound_object_field(node, env, klass, field, receiver)
      reject(node, "only numeric attribute += is supported") unless node.binary_operator == :+
      type, left = object_field_read(node, klass, field, "r2r_object")
      reject(node, "attribute += requires an initialized numeric field") unless %i[int u64 float].include?(type)
      result, value = binary_operation(node, :+, [type, left], owned(node.value, env))
      type_mismatch(node, type, result, context: "instance variable @#{field}") unless result == type
      object_field_assignment(node, klass, field, receiver, [result, value])
    end

    def logical_object_field(node, env, klass, field, receiver)
      type = object_field_type(klass, field)
      conjunction = node.is_a?(Prism::InstanceVariableAndWriteNode) || node.is_a?(Prism::CallAndWriteNode)
      known_truthy = type && !%i[nil bool].include?(type) && !optional_value?(type)
      return object_field_read(node, klass, field, receiver) if conjunction ? type == :nil : known_truthy
      result, right = logical_branch(env) { |branch| logical_operand(node.value, branch) }
      type = infer_object_field_type(node.value, klass, field, result)
      unless type
        # A memoizer may always return nil. Give its slot a concrete nil type
        # so a later caller cannot silently change the compiled return type.
        klass[:late_types] ||= {}
        klass[:late_types][field] = :nil
        type = :nil
      end
      return object_field_read(node, klass, field, receiver) if type == :nil && conjunction
      return object_field_assignment(node.value, klass, field, receiver, [result, right]) if type == :nil
      _, prior = object_field_read(node, klass, field, "r2r_object")
      write = object_field_store(node.value, klass, field, type, result, "r2r_value.clone()")
      test = logical_truth(type, "r2r_before")
      test = "!(#{test})" unless conjunction
      output = !conjunction && optional_value?(type) && result == type.last ? result : type
      taken = collection_element(node.value, output, result, "r2r_value", context: "assignment result")
      skipped = output == type ? "r2r_before" : "r2r_before.unwrap()"
      [output, "{ let r2r_object = #{receiver}; let r2r_before = #{prior}; if #{test} { let r2r_value = #{right}; #{write} #{taken} } else { #{skipped} } }"]
    end

    OBJECT_SLOT = <<~RUST
      #[allow(dead_code)]
      struct R2rObjectSlot<T> {
          value: std::cell::RefCell<Option<Option<(T, fn(&T) -> String)>>>,
      }

      #[allow(dead_code)]
      impl<T> R2rObjectSlot<T> {
          fn default() -> Self {
              Self { value: std::cell::RefCell::new(None) }
          }

          fn nil() -> Self {
              Self { value: std::cell::RefCell::new(Some(None)) }
          }

          fn read(&self) -> Option<T> where T: Clone {
              self.value.borrow().as_ref().and_then(Option::as_ref).map(|(value, _)| value.clone())
          }

          fn write(&self, value: Option<T>, display: fn(&T) -> String) {
              *self.value.borrow_mut() = Some(value.map(|value| (value, display)));
          }

          fn clear(&self) {
              *self.value.borrow_mut() = Some(None);
          }

          fn inspect(&self) -> Option<String> {
              self.value.borrow().as_ref().map(|value| {
                  match value {
                      Some((value, display)) => display(value),
                      None => "nil".to_owned(),
                  }
              })
          }
      }
    RUST

    # Keep the REPL layout fixed when a later submission infers the slot type.
    # The Ruby lowerer checks that all assignments use that type.
    REPL_OBJECT_SLOT = <<~RUST
      #[derive(Default)]
      struct R2rObjectSlot {
          value: std::cell::RefCell<Option<Option<R2rObjectSlotValue>>>,
      }

      #[allow(dead_code)]
      struct R2rObjectSlotValue {
          data: Box<dyn std::any::Any>,
          display: Box<dyn Fn(&dyn std::any::Any) -> String>,
      }

      #[allow(dead_code)]
      impl R2rObjectSlot {
          fn nil() -> Self {
              Self { value: std::cell::RefCell::new(Some(None)) }
          }

          fn read<T: Clone + 'static>(&self) -> Option<T> {
              self.value.borrow().as_ref().and_then(Option::as_ref).map(|value| {
                  value.data.downcast_ref::<T>().expect("instance field type changed").clone()
              })
          }

          fn write<T: 'static>(&self, value: Option<T>, display: fn(&T) -> String) {
              *self.value.borrow_mut() = Some(value.map(|value| R2rObjectSlotValue {
                  data: Box::new(value),
                  display: Box::new(move |value| display(value.downcast_ref::<T>().expect("instance field type changed"))),
              }));
          }

          fn clear(&self) {
              *self.value.borrow_mut() = Some(None);
          }

          fn inspect(&self) -> Option<String> {
              self.value.borrow().as_ref().map(|value| {
                  match value {
                      Some(value) => (value.display)(value.data.as_ref()),
                      None => "nil".to_owned(),
                  }
              })
          }
      }
    RUST
  end
end
