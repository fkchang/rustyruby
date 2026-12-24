module RustyRuby
  module AppStringSplit
    def string_split(call, env)
      arguments = args(call)
      reject(call, "String#split accepts up to two arguments and no block") unless arguments.size <= 2 && !call.block
      fields = borrowed_split(call, env)
      return fields if fields
      type, receiver = owned(call.receiver, env)
      type_mismatch(call.receiver, :string, type, context: "split receiver") unless type == :string
      separator_node, limit_node = arguments
      if pattern = regex_operand(separator_node)
        separator, = compile_regex(pattern)
        @runtime[:regex_split] = REGEX_SPLIT_RUNTIME
        binding = "let r2r_separator = #{separator};"
        invocation = "r2r_split_regex(&r2r_text, r2r_separator, r2r_limit, #{runtime_site(call)})"
      else
        separator = split_separator(separator_node, env)
        @runtime[:string_split] = STRING_SPLIT_RUNTIME
        binding = "let r2r_separator: Option<String> = #{separator};"
        invocation = "r2r_split_string(&r2r_text, r2r_separator.as_deref().unwrap_or(\" \"), r2r_limit, #{runtime_site(call)})"
      end
      limit = split_limit(limit_node, env)
      @runtime[:split_fields] = SPLIT_FIELDS_RUNTIME
      [[:vec, :string], "{ let r2r_text = #{receiver}; #{binding} let r2r_limit = #{limit}; #{invocation} }"]
    end

    private

    def split_separator(node, env)
      return "None" unless node
      type, code = owned(node, env)
      case type
      when :nil then "{ let _ = #{code}; None }"
      when :string then "Some(#{code})"
      when [:option, :string] then code
      else reject(node, "split separator must be a String, nil, or regular expression literal")
      end
    end

    def split_limit(node, env)
      return "0_i64" unless node
      type, code = owned(node, env)
      type_mismatch(node, :int, type, context: "split limit") unless type == :int
      code
    end

    SPLIT_FIELDS_RUNTIME = <<~'RUST'
      fn r2r_split_max_fields(limit: i64, site: &str) -> usize {
          let limit = i32::try_from(limit)
              .unwrap_or_else(|_| panic!("{site}String#split limit outside signed 32-bit range"));
          if limit > 0 { limit as usize } else { usize::MAX }
      }

      fn r2r_split_fields(mut fields: Vec<String>, limit: i64) -> Vec<String> {
          if limit == 0 {
              while fields.last().is_some_and(String::is_empty) { fields.pop(); }
          }
          fields
      }
    RUST

    STRING_SPLIT_RUNTIME = <<~'RUST'
      fn r2r_split_string(text: &str, separator: &str, limit: i64, site: &str) -> Vec<String> {
          let max_fields = r2r_split_max_fields(limit, site);
          if text.is_empty() { return Vec::new(); }
          if max_fields == 1 { return vec![text.to_owned()]; }

          let fields = match separator {
              " " => r2r_split_words(text, max_fields),
              "" => {
                  let mut chars = text.chars();
                  let mut fields = chars.by_ref().take(max_fields - 1).map(|c| c.to_string()).collect::<Vec<_>>();
                  fields.push(chars.as_str().to_owned());
                  fields
              }
              _ => text.splitn(max_fields, separator).map(str::to_owned).collect(),
          };
          r2r_split_fields(fields, limit)
      }

      fn r2r_split_words(mut text: &str, max_fields: usize) -> Vec<String> {
          let space = |c: char| matches!(c, '\x09'..='\x0d' | ' ');
          let mut fields = Vec::new();
          while fields.len() + 1 < max_fields {
              text = text.trim_start_matches(space);
              let Some(end) = text.find(space) else { break; };
              fields.push(text[..end].to_owned());
              text = &text[end..];
          }
          fields.push(text.trim_start_matches(space).to_owned());
          fields
      }
    RUST

    REGEX_SPLIT_RUNTIME = <<~'RUST'
      fn r2r_split_regex(text: &str, regex: &R2rRegex, limit: i64, site: &str) -> Vec<String> {
          let max_fields = r2r_split_max_fields(limit, site);
          if text.is_empty() { return Vec::new(); }
          if max_fields == 1 { return vec![text.to_owned()]; }

          let mut fields = Vec::new();
          let mut offset = 0;
          let mut remaining = max_fields - 1;
          for groups in regex.matches(text) {
              let found = groups.get(0).unwrap();
              // Empty matches at the start of the current field only advance the search.
              if found.is_empty() && found.start() == offset { continue; }
              fields.push(text[offset..found.start()].to_owned());
              fields.extend(groups.iter().skip(1).flatten().map(|group| group.as_str().to_owned()));
              offset = found.end();
              remaining -= 1;
              if remaining == 0 { break; }
          }
          fields.push(text[offset..].to_owned());
          r2r_split_fields(fields, limit)
      }
    RUST
  end
end
