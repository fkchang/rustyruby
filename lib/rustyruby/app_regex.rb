module RustyRuby
  module AppRegex
    METHODS = %i[match? =~ !~ scan sub gsub].freeze

    def regex_expr(call, env)
      return unless call.receiver && METHODS.include?(call.name)
      left, right = regex_operand(call.receiver), regex_operand(args(call).first)
      case call.name
      when :match?, :=~, :!~
        reject(call, "#{call.name} requires a String and a regular expression literal") if left.nil? == right.nil?
        text = left ? args(call).first : call.receiver
        regex_search(call, env, left || right, text)
      when :scan
        reject(call, "#{call.name} requires a String receiver and a regular expression literal") if left || !right
        regex_search(call, env, right, call.receiver)
      when :sub, :gsub
        regex_replace(call, env, right) if right
      end
    end

    private

    def regex_operand(node)
      while node.is_a?(Prism::ParenthesesNode) && node.body&.body&.one?
        node = node.body.body.first
      end
      node if node.is_a?(Prism::RegularExpressionNode) || node.is_a?(Prism::InterpolatedRegularExpressionNode)
    end

    def regex_search(call, env, pattern, text)
      reject(call, "#{call.name} accepts one argument and no block") unless args(call).one? && !call.block
      regex, captures = compile_regex(pattern)
      type, receiver = borrowing(text, env)
      type_mismatch(text, :string, type, context: "#{call.name} String operand") unless type == :string
      type, value = regex_search_result(call.name, captures)
      [type, "{ let r2r_text: &str = #{receiver}; let r2r_regex = #{regex}; #{value} }"]
    end

    def regex_search_result(method, captures)
      case method
      when :match? then [:bool, 'r2r_regex.find(r2r_text).is_some()']
      when :!~ then [:bool, 'r2r_regex.find(r2r_text).is_none()']
      when :=~
        [[:option, :int], 'r2r_regex.find(r2r_text).map(|found| r2r_text[..found.start()].chars().count() as i64)']
      when :scan
        if captures.zero?
          [[:vec, :string], 'r2r_regex.matches(r2r_text).map(|groups| groups[0].to_owned()).collect::<Vec<_>>()']
        else
          [[:vec, [:vec, [:option, :string]]], 'r2r_regex.matches(r2r_text).map(|groups| groups.iter().skip(1).map(|found| found.map(|m| m.as_str().to_owned())).collect::<Vec<_>>()).collect::<Vec<_>>()']
        end
      end
    end

    def regex_replace(call, env, pattern)
      reject(call, "#{call.name} requires a regular expression literal and String replacement, with no block") unless args(call).size == 2 && !call.block
      regex, = compile_regex(pattern)
      type, receiver = owned(call.receiver, env)
      type_mismatch(call.receiver, :string, type, context: "#{call.name} receiver") unless type == :string
      replacement_node = args(call).last
      type, replacement = owned(replacement_node, env)
      type_mismatch(replacement_node, :string, type, context: "#{call.name} replacement") unless type == :string
      @runtime[:expand_replacement] = AppStrings::EXPAND_REPLACEMENT_RUNTIME
      @runtime[:regex_replace] = REGEX_REPLACE_RUNTIME
      all = call.name == :gsub
      [:string, "{ let r2r_text = #{receiver}; let r2r_replacement = #{replacement}; (#{regex}).replace(&r2r_text, &r2r_replacement, #{all}) }"]
    end

    def compile_regex(node)
      require_relative "regex_pattern"
      reject(node, "interpolated regular expressions are not supported; use a static literal") unless node.is_a?(Prism::RegularExpressionNode)
      options = node.closing_loc.slice[1..]
      reject(node, "regular expression options must be i or m") unless options.match?(/\A[im]*\z/)
      pattern = RegexPattern.new(node.unescaped, ignore_case: node.ignore_case?)
      translated = pattern.translate
      @dependencies["regex"] ||= "=1.12.4"
      @runtime[:regex] = REGEX_RUNTIME
      site = rust_string(location_for(node).join(":"))
      builder = "R2rRegex::new(#{rust_string(translated)}, #{node.ignore_case?}, #{node.multi_line?}, #{pattern.leading_line_anchor?}, #{site})"
      expression = "{ static R2R_REGEX: std::sync::OnceLock<R2rRegex> = std::sync::OnceLock::new(); R2R_REGEX.get_or_init(|| #{builder}) }"
      [expression, pattern.captures]
    rescue RegexPattern::Unsupported => error
      reject(node, "unsupported regular expression: #{error.message}")
    end

    REGEX_RUNTIME = <<~'RUST'
      struct R2rRegex {
          compiled: regex::Regex,
          leading_line_anchor: bool,
      }

      #[allow(dead_code)]
      impl R2rRegex {
          fn new(pattern: &str, ignore_case: bool, dot_all: bool, leading_line_anchor: bool, site: &str) -> Self {
              let compiled = regex::RegexBuilder::new(pattern)
                  .multi_line(true)
                  .case_insensitive(ignore_case)
                  .dot_matches_new_line(dot_all)
                  .build()
                  .unwrap_or_else(|error| panic!("{site}: unsupported regular expression: {error}"));
              Self { compiled, leading_line_anchor }
          }

          // Ruby's ^ skips the empty line after a terminal newline.
          fn accepts(&self, text: &str, found: regex::Match<'_>) -> bool {
              !(self.leading_line_anchor && found.start() == text.len() && text.ends_with('\n'))
          }

          fn find<'a>(&self, text: &'a str) -> Option<regex::Match<'a>> {
              self.compiled.find(text).filter(|found| self.accepts(text, *found))
          }

          fn matches<'a>(&'a self, text: &'a str) -> impl Iterator<Item = regex::Captures<'a>> + 'a {
              let mut offset = 0;
              std::iter::from_fn(move || {
                  if offset > text.len() { return None; }
                  let groups = self.compiled.captures_at(text, offset)?;
                  let found = groups.get(0).unwrap();
                  if !self.accepts(text, found) { return None; }
                  offset = found.end();
                  if found.is_empty() {
                      offset += text[offset..].chars().next().map_or(1, char::len_utf8);
                  }
                  Some(groups)
              })
          }
      }
    RUST

    REGEX_REPLACE_RUNTIME = <<~'RUST'
      impl R2rRegex {
          fn replace(&self, text: &str, replacement: &str, all: bool) -> String {
              let mut result = String::new();
              let mut offset = 0;
              for groups in self.matches(text) {
                  let found = groups.get(0).unwrap();
                  result.push_str(&text[offset..found.start()]);
                  let group = |index| match index {
                      Some(number) => groups.get(number),
                      None => groups.iter().skip(1).flatten().last(),
                  }.map(|part| part.as_str());
                  result.push_str(&r2r_expand_replacement(replacement, text, found.range(), group, "named capture replacements are not supported", ""));
                  offset = found.end();
                  if !all { break; }
              }
              result.push_str(&text[offset..]);
              result
          }
      }
    RUST
  end
end
