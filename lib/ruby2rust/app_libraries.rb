module Ruby2Rust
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
      if call.receiver.is_a?(Prism::ConstantReadNode) && call.receiver.name == :File
        case call.name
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
      if library_call?(call, :JSON, :parse, "json")
        reject(call, "expected JSON.parse(text)") unless values.one?
        text = string_value(values.first, env)
        return [:json, "serde_json::from_str::<serde_json::Value>(&#{text}).expect(\"invalid JSON\")"]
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
