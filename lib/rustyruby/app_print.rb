module RustyRuby
  module AppPrint
    # An Optional Struct field has no value type until something non-nil is
    # stored in it, which may come later in the source. Formatting waits.
    def deferred(&code)
      @deferred_code << code
      "\u0003#{@deferred_code.size - 1}\u0004"
    end

    def resolve_deferred(text)
      text.gsub(/\u0003(\d+)\u0004/) { resolve_deferred(@deferred_code.fetch(Integer($1)).call) }
    end

    def inspect_value(type, code)
      return deferred { inspect_value(type, code) } if unresolved_optional?(type)
      if type.is_a?(Array)
        case type.first
        when :enumerator then return %Q[{ let _ = #{code}; String::from("#<Enumerator>") }]
        when :shared then return inspect_value(type.last, "&*(#{code}).borrow()")
        when :ref then return inspect_value(type.last, code)
        when :result
          ok = inspect_value(type[1], "r2r_ok")
          error = inspect_value(type[2], "r2r_error")
          return "match (#{code}).as_ref() { Ok(r2r_ok) => format!(\"Ok({})\", #{ok}), Err(r2r_error) => format!(\"Err({})\", #{error}) }"
        when :range
          first, last = type.last == :inclusive ? ["start()", "end()"] : ["start", "end"]
          separator = type.last == :inclusive ? ".." : "..."
          return "{ let r2r_range = #{code}; format!(\"{}#{separator}{}\", r2r_range.#{first}, r2r_range.#{last}) }"
        when :vec
          item = inspect_value(type.last, "r2r_item")
          return "{ let r2r_value = #{code}; let r2r_parts = r2r_value.iter().map(|r2r_item| #{item}).collect::<Vec<_>>(); format!(\"[{}]\", r2r_parts.join(\", \")) }"
        when :set
          item = inspect_value(type.last, "r2r_item")
          return "{ let r2r_value = #{code}; let r2r_parts = r2r_value.to_vec().iter().map(|r2r_item| #{item}).collect::<Vec<_>>(); format!(#{rust_string("#<Set: {{{}}}>")}, r2r_parts.join(#{rust_string(", ")})) }"
        when :hash
          key = inspect_value(type[1], "r2r_key")
          value = inspect_value(type[2], "r2r_item")
          return "{ let r2r_value = #{code}; let r2r_parts = r2r_value.entries().iter().map(|(r2r_key, r2r_item)| format!(\"{} => {}\", #{key}, #{value})).collect::<Vec<_>>(); format!(\"{{{}}}\", r2r_parts.join(\", \")) }"
        when :pair
          first = inspect_value(type[1], "&r2r_value.0")
          second = inspect_value(type[2], "&r2r_value.1")
          return "{ let r2r_value = #{code}; format!(\"[{}, {}]\", #{first}, #{second}) }"
        when :option
          value = inspect_value(type.last, "r2r_some")
          return "match (#{code}).as_ref() { Some(r2r_some) => #{value}, None => \"nil\".to_owned() }"
        when :object
          klass = @objects.fetch(type.last)
          parts = klass[:fields].map do |field, field_type|
            label = rust_string("@#{field}={}")
            if late_object_field?(klass, field)
              "r2r_object.f_#{field}.inspect().map(|r2r_field| format!(#{label}, r2r_field))"
            else
              value = inspect_value(field_type, inspect_object_field(klass, field))
              "Some(format!(#{label}, #{value}))"
            end
          end
          return "{ let r2r_object = #{code}; let r2r_fields: Vec<Option<String>> = vec![#{parts.join(', ')}]; let r2r_fields = r2r_fields.into_iter().flatten().collect::<Vec<_>>(); format!(#{rust_string("#<#{type.last}{}>")}, if r2r_fields.is_empty() { String::new() } else { format!(\" {}\", r2r_fields.join(\" \")) }) }"
        end
      end
      return inspect_record(type, code) if @records.key?(type)
      case type
      when :nil then "{ let _ = #{code}; \"nil\".to_owned() }"
      when :io_error then "format!(\"IOError({:?})\", (#{code}).to_string())"
      when :string, :float then "format!(\"{:?}\", #{code})"
      when :int, :u64, :bool then "format!(\"{}\", #{code})"
      when :symbol then "format!(\":{}\", (#{code}).0)"
      when :time then "format!(\"Time({})\", r2r_time_seconds(*(#{code})).expect(\"Time epoch outside i64 range\"))"
      when :date then "format!(\"{}\", (#{code}).format(\"%Y-%m-%d\"))"
      else raise Unsupported, "cannot display #{type.inspect}"
      end
    end

    def inspect_object_field(klass, field)
      access = "r2r_object.f_#{field}"
      klass[:writes].include?(field) ? "&*#{access}.borrow()" : "&#{access}"
    end

    # Formatting can run user-defined to_s methods. Finish it before taking
    # the stream lock, even when one Ruby call expands to many lines.
    def append_lines(type, code)
      return deferred { append_lines(type, code) } if unresolved_optional?(type)
      if type.is_a?(Array)
        case type.first
        when :shared then return append_lines(type.last, "&*(#{code}).borrow()")
        when :ref then return append_lines(type.last, code)
        when :vec
          return "{ let r2r_values = #{code}; for r2r_item in r2r_values.iter() { #{append_lines(type.last, 'r2r_item')} } }"
        when :pair
          return "{ let r2r_pair = #{code}; #{append_lines(type[1], '&r2r_pair.0')} #{append_lines(type[2], '&r2r_pair.1')} }"
        when :option
          return "match (#{code}).as_ref() { Some(r2r_some) => { #{append_lines(type.last, 'r2r_some')} }, None => r2r_lines.push('\\n') };"
        end
      end
      scalar_line(interpolation_value(type, code), nil)
    end

    def scalar_line(text, stream)
      write = if stream
        %Q{#{stream}!("{}{}", r2r_text, ending);}
      else
        "r2r_lines.push_str(&r2r_text); r2r_lines.push_str(ending);"
      end
      <<~RUST.strip
        {
            let r2r_text = #{text};
            let ending = if r2r_text.ends_with('\\n') { "" } else { "\\n" };
            #{write}
        }
      RUST
    end

    def line_output(terms, stream)
      return stream == "print" ? "println!();" : "" if terms.empty?
      first_type = terms.first.first
      if terms.one? && !first_type.is_a?(Array)
        return scalar_line(interpolation_value(first_type, "&r2r_output_0"), stream)
      end
      lines = terms.each_with_index.map { |(type, _), i| append_lines(type, "&r2r_output_#{i}") }
      %Q{let mut r2r_lines = String::new(); #{lines.join(' ')} #{stream}!("{}", r2r_lines);}
    end

    def print_output(terms)
      values = terms.each_with_index.map { |(type, _), i| interpolation_value(type, "&r2r_output_#{i}") }
      <<~RUST.strip
        print!("#{'{}' * values.size}", #{values.join(', ')});
        use std::io::Write as _;
        std::io::stdout().flush().expect("stdout flush failed");
      RUST
    end

    def interpolation_value(type, code)
      return deferred { interpolation_value(type, code) } if unresolved_optional?(type)
      if type.is_a?(Array)
        case type.first
        when :shared then return interpolation_value(type.last, "&*(#{code}).borrow()")
        when :ref then return interpolation_value(type.last, code)
        when :option
          value = interpolation_value(type.last, "r2r_some")
          return "match (#{code}).as_ref() { Some(r2r_some) => #{value}, None => String::new() }"
        end
      end
      return interpolate_record(type, code) if @records.key?(type)
      case type
      when :string then "(#{code}).to_string()"
      when :symbol then "(#{code}).0.to_owned()"
      when :date then "(#{code}).format(\"%Y-%m-%d\").to_string()"
      when :io_error then "(#{code}).to_string()"
      when :nil then "{ let _ = #{code}; String::new() }"
      else inspect_value(type, code)
      end
    end

    def output_argument(argument, env)
      actual_type, actual_code = expr(argument, env)
      type = env[argument.name] if argument.is_a?(Prism::LocalVariableReadNode)
      if affine_type?(actual_type)
        [:string, interpolation_value(actual_type, "&(#{actual_code})")]
      elsif type.is_a?(Array) && type.first == :shared
        [type, "std::rc::Rc::clone(&#{var(argument.name)})"]
      else
        shared_block_chain(argument, env) || shared_array_mutation(argument, env) || owned(argument, env)
      end
    end

    def output_expr(node, env)
      return unless !node.receiver && %i[puts warn print].include?(node.name)
      reject(node, "output does not take a block") if node.block
      reject(node, 'print without arguments depends on $_ and is not supported') if node.name == :print && args(node).empty?
      stream = node.name == :warn ? "eprint" : "print"
      terms = args(node).map { |argument| output_argument(argument, env) }
      bindings = terms.each_with_index.map { |(_, value), i| "let r2r_output_#{i} = #{value};" }
      output = node.name == :print ? print_output(terms) : line_output(terms, stream)
      [:nil, "{ #{bindings.join(' ')} #{output} () }"]
    end
  end
end
