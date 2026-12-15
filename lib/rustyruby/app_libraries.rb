require_relative "app_file_runtime"

module RustyRuby
  module AppLibraries
    def string_value(node, env)
      type, value = owned(node, env)
      reject(node, "expected a String") unless type == :string
      value
    end

    def library_expr(call, env)
      values = args(call)
      return if call.block
      if call.name == :clock_gettime && call.receiver.is_a?(Prism::ConstantReadNode) &&
          call.receiver.name == :Process && values.length == 2 &&
          values.first.is_a?(Prism::ConstantPathNode) &&
          values.first.slice == "Process::CLOCK_MONOTONIC" &&
          values.last.is_a?(Prism::SymbolNode) && values.last.unescaped == "millisecond"
        @runtime[:monotonic_clock] ||= <<~RUST
          fn r2r_monotonic_milliseconds() -> i64 {
              static START: std::sync::OnceLock<std::time::Instant> = std::sync::OnceLock::new();
              let elapsed = START.get_or_init(std::time::Instant::now).elapsed().as_millis();
              i64::try_from(elapsed).expect("monotonic clock outside i64 range")
          }
        RUST
        return [:int, "r2r_monotonic_milliseconds()"]
      end
      if call.name == :__dir__ && !call.receiver && values.empty?
        return [:string, "#{rust_string(File.dirname(File.realpath(location_for(call).first)))}.to_owned()"]
      end
      if call.receiver.is_a?(Prism::ConstantReadNode) && call.receiver.name == :ENV && call.name == :fetch
        reject(call, "ENV.fetch requires a String key and optional String fallback") unless (1..2).cover?(values.size)
        key = string_value(values.first, env)
        if values.size == 2
          fallback = string_value(values.last, env)
          return [:string, "{ let r2r_env_key = #{key}; let r2r_env_fallback = #{fallback}; std::env::var(&r2r_env_key).unwrap_or(r2r_env_fallback) }"]
        end
        missing = checked_runtime_value(call, "std::env::var(&r2r_env_key).ok()", "ENV.fetch missing key")
        return [:string, "{ let r2r_env_key = #{key}; #{missing} }"]
      end
      if call.receiver.is_a?(Prism::ConstantReadNode) && call.receiver.name == :File
        case call.name
        when :write
          reject(call, "expected File.write(path, text)") unless values.size == 2
          path, text = values.map { |value| string_value(value, env) }
          written = checked_runtime_value(call, "std::fs::write(&r2r_path, r2r_text.as_bytes()).ok()", "File.write failed")
          count = checked_runtime_value(call, "i64::try_from(r2r_text.as_bytes().len()).ok()", "File.write byte count outside i64 range")
          return [:int, "{ let r2r_path = #{path}; let r2r_text = #{text}; #{written}; #{count} }"]
        when :exist?
          reject(call, "expected File.exist?(path)") unless values.one?
          path = string_value(values.first, env)
          return [:bool, "std::path::Path::new(&#{path}).exists()"]
        when :readlines
          reject(call, "expected File.readlines(path, chomp: true or false)") unless (1..2).cover?(values.size)
          chomp = false
          if values.size == 2
            keyword = values.last
            reject(keyword, "File.readlines supports only chomp: true or false") unless keyword.is_a?(Prism::KeywordHashNode) && keyword.elements.one? &&
              keyword.elements.first.is_a?(Prism::AssocNode) && keyword.elements.first.key.is_a?(Prism::SymbolNode) &&
              keyword.elements.first.key.unescaped == "chomp" &&
              (keyword.elements.first.value.is_a?(Prism::TrueNode) || keyword.elements.first.value.is_a?(Prism::FalseNode))
            chomp = keyword.elements.first.value.is_a?(Prism::TrueNode)
          end
          path = string_value(values.first, env)
          suffix = chomp ? ".map(|line| line.strip_suffix(\"\\n\").map(|s| s.strip_suffix(\"\\r\").unwrap_or(s)).unwrap_or(line).to_owned())" : ".map(str::to_owned)"
          read = checked_runtime_value(call, "std::fs::read_to_string(&r2r_path).ok()", "File.readlines failed")
          return [[:vec, :string], "{ let r2r_path = #{path}; let r2r_text = #{read}; r2r_text.split_inclusive('\\n')#{suffix}.collect::<Vec<String>>() }"]
        when :read
          reject(call, "expected File.read(path)") unless values.one?
          path = string_value(values.first, env)
          return [:string, "std::fs::read_to_string(#{path}).expect(\"File.read failed\")"]
        when :join
          parts = values.map { |part| string_value(part, env) }
          @runtime[:path_join] ||= <<~RUST
            fn r2r_join(parts: &[String]) -> String {
                let Some(first) = parts.first() else { return String::new() };
                let mut path = first.clone();
                for part in &parts[1..] {
                    if part.starts_with('/') {
                        path.truncate(path.trim_end_matches('/').len());
                    } else if !path.ends_with('/') {
                        path.push('/');
                    }
                    path.push_str(part);
                }
                path
            }
          RUST
          return [:string, "r2r_join(&[#{parts.join(', ')}])"]
        end
      end
      if call.receiver.is_a?(Prism::ConstantReadNode) && call.receiver.name == :Dir && call.name == :glob
        reject(call, "expected Dir.glob(pattern)") unless values.one?
        if values.first.is_a?(Prism::StringNode) && (values.first.unescaped.include?("**") || values.first.unescaped.end_with?("/") || values.first.unescaped.match?(/[\[\]{}\\]/))
          reject(values.first, "Dir.glob supports only literal path segments, *, and ?")
        end
        pattern = string_value(values.first, env)
        @runtime[:glob] = AppFileRuntime::GLOB_SOURCE
        return [[:vec, :string], "r2r_glob(&#{pattern})"]
      end
      if library_call?(call, :JSON, :parse, "json")
        reject(call, "expected JSON.parse(text)") unless values.one?
        text = string_value(values.first, env)
        return [:json, "serde_json::from_str::<serde_json::Value>(&#{text}).expect(\"invalid JSON\")"]
      end
      if library_call?(call, :JSON, :generate, "json")
        reject(call, "JSON.generate requires one typed value") unless values.one?
        @dependencies["serde_json"] = {version: "1", features: ["preserve_order"]} if @dependencies["serde_json"] == "1"
        return [:string, '"[]".to_owned()'] if values.first.is_a?(Prism::ArrayNode) && values.first.elements.empty?
        return [:string, '"{}".to_owned()'] if values.first.is_a?(Prism::HashNode) && values.first.elements.empty?
        type, value = borrowing(values.first, env)
        encoded = json_value(type, "r2r_json_input", values.first)
        # Keep an indexed receiver's temporary borrow alive through serialization.
        return [:string, "{ let r2r_json_value = match #{value} { r2r_json_input => #{encoded} }; serde_json::to_string(&r2r_json_value).expect(\"JSON.generate failed\") }"]
      end
      if call.receiver && @features.include?("json") && !call.block &&
          %i[is_a? to_s to_i length key?].include?(call.name) &&
          !call.receiver.is_a?(Prism::ConstantReadNode)
        type, receiver = borrowing(call.receiver, env)
        if type == :json
          case call.name
          when :is_a?
            klass = values.first
            reject(call, "expected a JSON value class") unless values.one? && klass.is_a?(Prism::ConstantReadNode)
            predicate = { Array: "is_array", Hash: "is_object", String: "is_string",
                          Integer: "is_i64", Float: "is_f64" }[klass.name]
            reject(call, "unsupported JSON value class") unless predicate
            return [:bool, "(#{receiver}).#{predicate}()"]
          when :to_s
            return [:string, "(#{receiver}).as_str().expect(\"JSON value is not a string\").to_owned()"] if values.empty?
          when :to_i
            return [:int, "(#{receiver}).as_i64().expect(\"JSON value is not an integer\")"] if values.empty?
          when :length
            if values.empty?
              return [:int, <<~RUST.strip]
                { let value = #{receiver};
                  match value {
                    serde_json::Value::Array(items) => items.len() as i64,
                    serde_json::Value::Object(items) => items.len() as i64,
                    serde_json::Value::String(text) => text.chars().count() as i64,
                    _ => panic!("JSON value has no length"),
                  }
                }
              RUST
            end
          when :key?
            key = string_value(values.first, env) if values.one?
            return [:bool, "(#{receiver}).as_object().expect(\"JSON value is not an object\").contains_key(&#{key})"] if key
          end
        end
      end
      if @features.include?("net/http") && call.name == :new &&
          call.receiver.is_a?(Prism::ConstantPathNode) && call.receiver.slice == "Net::HTTP::Get"
        reject(call, "expected Net::HTTP::Get.new(path)") unless values.one?
        path = string_value(values.first, env)
        return [:request, "http::Request::get(#{path}).body(()).expect(\"invalid request path\")"]
      end
      if @features.include?("net/http") && call.receiver && %i[path method].include?(call.name) && values.empty?
        type, request = borrowing(call.receiver, env)
        if type == :request
          accessor = call.name == :path ? "uri()" : "method()"
          return [:string, "(#{request}).#{accessor}.to_string()"]
        end
      end
      return unless call.receiver && %i[fetch []].include?(call.name) && values.one?
      return unless @features.include?("json") || @features.include?("net/http")
      type, receiver = borrowing(call.receiver, env)
      if type == :request && call.name == :[]
        key = string_value(values.first, env)
        [[:option,:string], "(#{receiver}).headers().get(#{key}).map(|v| v.to_str().expect(\"invalid header\").to_owned())"]
      elsif type == :json && call.name == :fetch
        kt, key = owned(values.first, env)
        reject(call, "expected JSON object key or array index") unless [:string,:int].include?(kt)
        key = "usize::try_from(#{key}).expect(\"negative JSON index\")" if kt == :int
        [:json, "(#{receiver}).get(#{key}).expect(\"missing JSON entry\").clone()"]
      end
    end

    def header_assignment(call, env)
      return unless call.is_a?(Prism::CallNode) && call.name == :[]= && call.receiver.is_a?(Prism::LocalVariableReadNode)
      return unless env[call.receiver.name] == :request
      reject(call, "expected header name and value") unless args(call).size == 2 && !call.block
      key, value = args(call).map { |arg| string_value(arg, env) }
      <<~RUST
        {
            let name = http::header::HeaderName::from_bytes((#{key}).as_bytes()).expect("invalid header name");
            let value = http::HeaderValue::from_str(&#{value}).expect("invalid header value");
            #{var(call.receiver.name)}.headers_mut().insert(name, value);
        }
      RUST
    end

    def json_value(type, value, node)
      case type
      when :json then "(#{value}).clone()"
      when :nil then "serde_json::Value::Null"
      when :string then "serde_json::Value::String((#{value}).to_string())"
      when :symbol then "serde_json::Value::String((#{value}).0.to_owned())"
      when :bool then "serde_json::Value::Bool(*(#{value}))"
      when :int then "serde_json::Value::Number(serde_json::Number::from(*(#{value})))"
      when :float
        number = checked_runtime_value(node, "serde_json::Number::from_f64(*(#{value}))", "JSON.generate cannot serialize nonfinite Float")
        "serde_json::Value::Number(#{number})"
      when Array
        if type.first == :vec
          reject(node, "JSON.generate requires a typed Array") unless type.last
          member = json_value(type.last, "r2r_item", node)
          return "serde_json::Value::Array((#{value}).iter().map(|r2r_item| #{member}).collect())"
        end
        if type.first == :option
          member = json_value(type.last, "r2r_some", node)
          return "match (#{value}).as_ref() { Some(r2r_some) => #{member}, None => serde_json::Value::Null }"
        end
        if type.first == :hash
          reject(node, "JSON.generate requires String or Symbol hash keys") unless %i[string symbol].include?(type[1])
          reject(node, "JSON.generate requires a fully typed Hash") unless type[2]
          key = type[1] == :symbol ? "r2r_key.0.to_owned()" : "r2r_key.to_string()"
          member = json_value(type[2], "r2r_item", node)
          return "{ let mut r2r_object = serde_json::Map::new(); for (r2r_key, r2r_item) in (#{value}).entries().iter() { r2r_object.insert(#{key}, #{member}); } serde_json::Value::Object(r2r_object) }"
        end
        reject(node, "JSON.generate does not support #{type_name(type)} values")
      else
        reject(node, "JSON.generate does not support #{type_name(type)} values")
      end
    end

    def equality_terms(terms)
      terms.map.with_index do |(type, code), i|
        other = terms[1-i].first
        if other == :json && [:int,:bool,:string].include?(type)
          [:json, "serde_json::Value::from(#{code})"]
        elsif other == [:option,type]
          [other, "Some(#{code})"]
        else
          [type, code]
        end
      end
    end
  end
end
