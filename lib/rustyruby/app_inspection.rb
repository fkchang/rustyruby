require_relative "pretty_runtime"

module RustyRuby
  module AppInspection
    def inspection_call(node)
      node = node.body.body.first while node.is_a?(Prism::ParenthesesNode) && node.body&.body&.one?
      node if node.is_a?(Prism::CallNode) && !node.receiver && %i[p pp].include?(node.name)
    end

    def inspection_argument(call)
      reject(call, "#{call.name} currently accepts zero or one value and no block; use separate calls for multiple values") unless args(call).size <= 1 && !call.block
      args(call).first
    end

    def inspection_print(call, type, code)
      return "println!(\"{}\", #{inspect_value(type, code)});" if call.name == :p
      @runtime[:pretty] = PrettyRuntime::SOURCE
      "r2r_pretty_print(#{pretty_value(type, code)}, #{@persistent_locals});"
    end

    def inspection_statement(call, env)
      argument = inspection_argument(call)
      return "();" unless argument
      type, code = borrowing(argument, env)
      "{ #{inspection_print(call, type, code)} }"
    end

    def inspection_expr(call, env)
      return unless inspection_call(call)
      argument = inspection_argument(call)
      return [:nil, "()"] unless argument
      type, code = owned(argument, env)
      [type, "{ let r2r_inspected = #{code}; #{inspection_print(call, type, '&r2r_inspected')} r2r_inspected }"]
    end

    def inspection_assignment(node, env)
      call = inspection_call(node.value)
      return unless call
      argument = inspection_argument(call)
      return unless direct_local_reference(argument)
      output = inspection_statement(call, env)
      assignment = node.copy(value: argument)
      @shared_candidates[assignment] = @shared_candidates[node]
      @locations[assignment] = @locations[node] if @locations.key?(node)
      @source_origins[assignment] = @source_origins[node] if @source_origins.key?(node)
      "#{output}\n#{statement(assignment, env)}"
    end

    def pretty_value(type, code)
      return deferred { pretty_value(type, code) } if unresolved_optional?(type)
      if type.is_a?(Array)
        case type.first
        when :ref then return pretty_value(type.last, code)
        when :shared then return pretty_value(type.last, "&*(#{code}).borrow()")
        when :vec
          item = pretty_value(type.last, "r2r_item")
          return "R2rPretty::Group(\"[\".into(), \"]\", \", \", (#{code}).iter().map(|r2r_item| #{item}).collect())"
        when :set
          item = pretty_value(type.last, "r2r_item")
          return "R2rPretty::Group("#<Set: {".into(), "}>", ", ", (#{code}).to_vec().iter().map(|r2r_item| #{item}).collect())"
        when :hash
          key = pretty_value(type[1], "r2r_key")
          value = pretty_value(type[2], "r2r_item")
          return "R2rPretty::Group(\"{\".into(), \"}\", \", \", (#{code}).entries().iter().map(|(r2r_key, r2r_item)| R2rPretty::Pair(Box::new(#{key}), \" => \", Box::new(#{value}))).collect())"
        when :result
          ok = pretty_value(type[1], "r2r_value")
          error = pretty_value(type[2], "r2r_error")
          return "match (#{code}).as_ref() { Ok(r2r_value) => R2rPretty::Group(\"Ok(\".into(), \")\", \", \", vec![#{ok}]), Err(r2r_error) => R2rPretty::Group(\"Err(\".into(), \")\", \", \", vec![#{error}]) }"
        when :option
          value = pretty_value(type.last, "r2r_value")
          return "match (#{code}).as_ref() { Some(r2r_value) => #{value}, None => R2rPretty::Text(\"nil\".into(), \"2\") }"
        when :pair
          first = pretty_value(type[1], "&(#{code}).0")
          second = pretty_value(type[2], "&(#{code}).1")
          return "R2rPretty::Group(\"[\".into(), \"]\", \", \", vec![#{first}, #{second}])"
        when :object
          klass = @objects.fetch(type.last)
          values = klass[:fields].map do |name, field_type|
            label = "R2rPretty::Text(#{rust_string("@#{name}")}.into(), \"36\")"
            if late_object_field?(klass, name)
              "r2r_object.f_#{name}.inspect().map(|r2r_field| R2rPretty::Pair(Box::new(#{label}), \"=\", Box::new(R2rPretty::Text(r2r_field, \"\"))))"
            else
              value = pretty_value(field_type, inspect_object_field(klass, name))
              "Some(R2rPretty::Pair(Box::new(#{label}), \"=\", Box::new(#{value})))"
            end
          end
          open = rust_string("#<#{type.last}")
          return "{ let r2r_object = #{code}; let r2r_fields: Vec<Option<R2rPretty>> = vec![#{values.join(', ')}]; let r2r_fields: Vec<_> = r2r_fields.into_iter().flatten().collect(); let r2r_open = if r2r_fields.is_empty() { #{open}.into() } else { format!(\"{} \", #{open}) }; R2rPretty::Group(r2r_open, \">\", \" \", r2r_fields) }"
        end
      end
      color = {string: "32", symbol: "36", int: "33", u64: "33", float: "33", bool: "35", nil: "2", io_error: "31"}.fetch(type, "")
      "R2rPretty::Text(#{inspect_value(type, code)}, #{rust_string(color)})"
    end
  end
end
