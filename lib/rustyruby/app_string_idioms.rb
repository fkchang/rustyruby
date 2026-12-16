module RustyRuby
  module AppStringIdioms
    def string_idiom_expr(call, env)
      return unless call.receiver && %i[capitalize tr squeeze].include?(call.name)
      return string_capitalize(call, env) if call.name == :capitalize

      operands = args(call)
      if call.name == :tr
        reject(call, "tr requires two String arguments and no block") unless operands.size == 2 && !call.block
      else
        reject(call, "squeeze accepts zero or more String arguments and no block") if call.block
      end
      type, receiver = owned(call.receiver, env)
      require_present(call.receiver, type, call.name)
      type_mismatch(call.receiver, :string, type, context: "#{call.name} receiver") unless type == :string
      arguments = operands.map do |operand|
        argument_type, argument = owned(operand, env)
        type_mismatch(operand, :string, argument_type, context: "#{call.name} argument") unless argument_type == :string
        argument
      end

      @runtime[:string_transliteration_ranges] = TRANSLITERATION_RANGES_RUNTIME
      if call.name == :tr
        @runtime[:string_tr] = TR_RUNTIME
        source, replacement = arguments
        [:string, "{ let r2r_text = #{receiver}; r2r_tr(&r2r_text, &(#{source}), &(#{replacement}), #{runtime_site(call)}) }"]
      else
        @runtime[:string_squeeze] = SQUEEZE_RUNTIME
        [:string, "{ let r2r_text = #{receiver}; r2r_squeeze(&r2r_text, &[#{arguments.join(', ')}], #{runtime_site(call)}) }"]
      end
    end

    private def string_capitalize(call, env)
      reject(call, "capitalize takes no arguments or block. Locale/options are not supported") unless args(call).empty? && !call.block
      type, receiver = borrowing(call.receiver, env)
      require_present(call.receiver, type, call.name)
      type_mismatch(call.receiver, :string, type, context: "capitalize receiver") unless type == :string
      @runtime[:capitalize] = CAPITALIZE_RUNTIME
      [:string, "r2r_capitalize(#{receiver})"]
    end

    CAPITALIZE_RUNTIME = <<~'RUST'
      fn r2r_capitalize(text: &str) -> String {
          let mut chars = text.chars();
          let Some(first) = chars.next() else { return String::new(); };
          let mut result = String::with_capacity(text.len());
          r2r_push_titlecase(&mut result, first);
          result.extend(chars.flat_map(char::to_lowercase));
          result
      }

      fn r2r_push_titlecase(result: &mut String, ch: char) {
          // These titlecase mappings differ from keeping the first scalar of
          // the uppercase expansion and lowercasing the rest.
          let special = match ch {
              'ŉ' => "ʼN",
              'Ǆ'..='ǆ' => "ǅ",
              'Ǉ'..='ǉ' => "ǈ",
              'Ǌ'..='ǌ' => "ǋ",
              'Ǳ'..='ǳ' => "ǲ",
              '\u{1fb2}' => "Ὰ\u{345}",
              '\u{1fb3}' | '\u{1fbc}' => "ᾼ",
              '\u{1fb4}' => "Ά\u{345}",
              '\u{1fb7}' => "Α\u{342}\u{345}",
              '\u{1fc2}' => "Ὴ\u{345}",
              '\u{1fc3}' | '\u{1fcc}' => "ῌ",
              '\u{1fc4}' => "Ή\u{345}",
              '\u{1fc7}' => "Η\u{342}\u{345}",
              '\u{1ff2}' => "Ὼ\u{345}",
              '\u{1ff3}' | '\u{1ffc}' => "ῼ",
              '\u{1ff4}' => "Ώ\u{345}",
              '\u{1ff7}' => "Ω\u{342}\u{345}",
              '\u{10d0}'..='\u{10ff}' | '\u{1c90}'..='\u{1cbf}' => {
                  result.extend(ch.to_lowercase());
                  return;
              }
              '\u{1f80}'..='\u{1faf}' => {
                  result.push(char::from_u32(ch as u32 | 8).unwrap());
                  return;
              }
              _ => {
                  let mut upper = ch.to_uppercase();
                  result.extend(upper.next());
                  result.extend(upper.flat_map(char::to_lowercase));
                  return;
              }
          };
          result.push_str(special);
      }
    RUST

    TRANSLITERATION_RANGES_RUNTIME = <<~'RUST'
      fn r2r_transliteration_selector(pattern: &str) -> (bool, &str) {
          if pattern.len() > 1 {
              if let Some(rest) = pattern.strip_prefix('^') { return (true, rest); }
          }
          (false, pattern)
      }

      fn r2r_transliteration_ranges<'a>(pattern: &'a str, site: &'a str) -> impl Iterator<Item = (u32, u32)> + 'a {
          let mut chars = pattern.chars();
          std::iter::from_fn(move || {
              let mut first = chars.next()?;
              if first == '\\' { first = chars.next().unwrap_or(first); }
              let mut tail = chars.clone();
              let last = match (tail.next(), tail.next()) {
                  (Some('-'), Some(end)) => {
                      chars = tail;
                      end
                  }
                  _ => first,
              };
              if first > last {
                  if first.is_ascii() && last.is_ascii() {
                      let range = format!("{first}-{last}");
                      panic!("{site}invalid range {range:?} in string transliteration");
                  }
                  panic!("{site}invalid range in string transliteration");
              }
              Some((first as u32, last as u32))
          })
      }
    RUST

    TR_RUNTIME = <<~'RUST'
      fn r2r_tr_spans(ranges: impl Iterator<Item = (u32, u32)>, limit: usize) -> Vec<(usize, u32, u32)> {
          let mut ranges = ranges;
          let mut spans = Vec::new();
          let mut offset = 0;
          while offset < limit {
              let Some((first, last)) = ranges.next() else { break; };
              spans.push((offset, first, last));
              offset += (last - first + 1) as usize;
          }
          spans
      }

      fn r2r_tr(text: &str, source: &str, replacement: &str, site: &str) -> String {
          if text.is_empty() || source.is_empty() { return text.to_owned(); }
          let (complement, pattern) = r2r_transliteration_selector(source);
          let source = r2r_tr_spans(r2r_transliteration_ranges(pattern, site), usize::MAX);
          let limit = if complement {
              usize::MAX
          } else {
              let &(offset, first, last) = source.last().unwrap();
              offset + (last - first + 1) as usize
          };
          let replacement = r2r_tr_spans(r2r_transliteration_ranges(replacement, site), limit);
          // CRuby's single-byte path stores the last replacement in a byte.
          let narrow_complement = complement && text.is_ascii() && source.iter().all(|&(_, _, last)| last < 256);
          let complement_replacement = replacement.last().map(|&(_, _, last)| {
              if narrow_complement { last & 0xff } else { last }
          });
          let mut translated = String::with_capacity(text.len());
          for ch in text.chars() {
              let scalar = ch as u32;
              // When a source character occurs more than once, its last entry wins.
              let entry = source.iter().rev().find(|&&(_, first, last)| (first..=last).contains(&scalar));
              let mapped = match (complement, entry) {
                  (true, Some(_)) | (false, None) => Some(scalar),
                  (true, None) => complement_replacement,
                  (false, Some(&(offset, first, _))) => r2r_tr_replacement(&replacement, offset + (scalar - first) as usize),
              };
              if let Some(mapped) = mapped {
                  if narrow_complement && mapped >= 0x80 {
                      panic!("{site}string transliteration produced an invalid UTF-8 byte");
                  }
                  translated.push(char::from_u32(mapped).unwrap_or_else(|| {
                      panic!("{site}string transliteration produced an invalid Unicode scalar")
                  }));
              }
          }
          translated
      }

      fn r2r_tr_replacement(spans: &[(usize, u32, u32)], index: usize) -> Option<u32> {
          let entry = spans.partition_point(|&(offset, _, _)| offset <= index).checked_sub(1)?;
          let (offset, first, last) = spans[entry];
          Some(first + (index - offset).min((last - first) as usize) as u32)
      }
    RUST

    SQUEEZE_RUNTIME = <<~'RUST'
      fn r2r_squeeze(text: &str, patterns: &[String], site: &str) -> String {
          let selectors: Vec<_> = patterns.iter().map(|pattern| {
              let (complement, pattern) = r2r_transliteration_selector(pattern);
              let ranges = r2r_transliteration_ranges(pattern, site).collect::<Vec<_>>();
              (complement, ranges)
          }).collect();
          // CRuby does not populate its non-byte inclusion table when a
          // complemented selector comes first.
          let exclude_non_bytes = selectors.first().is_some_and(|(complement, _)| *complement)
              && selectors.iter().any(|(complement, _)| !*complement);
          let mut result = String::with_capacity(text.len());
          let mut previous = None;
          for ch in text.chars() {
              let scalar = ch as u32;
              if previous == Some(ch) && !(exclude_non_bytes && scalar >= 256) && selectors.iter().all(|(complement, ranges)| {
                  ranges.iter().any(|&(first, last)| (first..=last).contains(&scalar)) != *complement
              }) {
                  continue;
              }
              result.push(ch);
              previous = Some(ch);
          }
          result
      }
    RUST
  end
end
