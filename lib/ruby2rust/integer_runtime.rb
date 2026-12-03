module Ruby2Rust
  # Rust implementation of Integer(String)'s base-0 parsing for command-line text.
  # The generated function accepts Unicode text from std::env::args, but only
  # ASCII bytes can form a number. Exact invalid-input error text is supported
  # for ASCII arguments on CRuby 3.4.10. Non-ASCII argument encoding and error
  # rendering depend on the locale; std::env::args also rejects non-UTF-8 OS
  # arguments, and OS arguments cannot contain NUL.
  # Values outside i64 receive a separate range diagnostic:
  # CRuby represents those values as Bignum, which this Rust interface cannot hold.
  module IntegerRuntime
    module_function

    def source(path:, line:, map_line:)
      location = rust_string(path.to_s)
      integer_line = Integer(line)
      map_line = Integer(map_line)

      <<~RUST
        fn r2r_integer(text: &str) -> i64 {
            let bytes = text.as_bytes();
            let whitespace = |byte: u8| matches!(byte, b' ' | b'\\t' | b'\\n' | 11 | 12 | b'\\r');
            let mut start = 0;
            let mut end = bytes.len();
            while start < end && whitespace(bytes[start]) { start += 1; }
            while end > start && whitespace(bytes[end - 1]) { end -= 1; }

            let mut index = start;
            let negative = if index < end && (bytes[index] == b'+' || bytes[index] == b'-') {
                let negative = bytes[index] == b'-';
                index += 1;
                negative
            } else {
                false
            };

            let radix = if index < end && bytes[index] == b'0' {
                match bytes.get(index + 1).copied() {
                    Some(b'x' | b'X') => { index += 2; 16_u64 }
                    Some(b'b' | b'B') => { index += 2; 2_u64 }
                    Some(b'o' | b'O') => { index += 2; 8_u64 }
                    Some(b'd' | b'D') => { index += 2; 10_u64 }
                    _ => 8_u64,
                }
            } else {
                10_u64
            };

            let mut value = 0_u64;
            let mut digits = 0_usize;
            let mut previous_digit = false;
            let mut overflow = false;
            while index < end {
                let byte = bytes[index];
                if byte == b'_' {
                    if !previous_digit { r2r_integer_invalid(text); }
                    previous_digit = false;
                    index += 1;
                    continue;
                }
                let digit = match byte {
                    b'0'..=b'9' => (byte - b'0') as u64,
                    b'a'..=b'f' => (byte - b'a' + 10) as u64,
                    b'A'..=b'F' => (byte - b'A' + 10) as u64,
                    _ => r2r_integer_invalid(text),
                };
                if digit >= radix { r2r_integer_invalid(text); }
                let limit = if negative { (i64::MAX as u64) + 1 } else { i64::MAX as u64 };
                if !overflow {
                    match value.checked_mul(radix).and_then(|n| n.checked_add(digit)) {
                        Some(next) if next <= limit => value = next,
                        _ => overflow = true,
                    }
                }
                digits += 1;
                previous_digit = true;
                index += 1;
            }
            if digits == 0 || !previous_digit { r2r_integer_invalid(text); }
            if overflow {
                eprintln!("{}:#{integer_line}: integer outside i64 range: {}", #{location}, text);
                std::process::exit(1);
            }
            if negative { value.wrapping_neg() as i64 } else { value as i64 }
        }

        fn r2r_integer_invalid(text: &str) -> ! {
            let mut dumped = String::from("\\\"");
            for (index, byte) in text.bytes().enumerate() {
                match byte {
                    b'\\\\' => dumped.push_str("\\\\\\\\"),
                    b'"' => dumped.push_str("\\\\\\\""),
                    b'#' if matches!(text.as_bytes().get(index + 1).copied(), Some(b'@' | b'{' | b'$')) => dumped.push_str("\\\\#"),
                    7 => dumped.push_str("\\\\a"),
                    8 => dumped.push_str("\\\\b"),
                    9 => dumped.push_str("\\\\t"),
                    10 => dumped.push_str("\\\\n"),
                    11 => dumped.push_str("\\\\v"),
                    12 => dumped.push_str("\\\\f"),
                    13 => dumped.push_str("\\\\r"),
                    27 => dumped.push_str("\\\\e"),
                    32..=126 => dumped.push(byte as char),
                    _ => dumped.push_str(&format!("\\\\x{:02X}", byte)),
                }
            }
            dumped.push('"');
            eprintln!("<internal:kernel>:288:in 'Kernel#Integer': invalid value for Integer(): {} (ArgumentError)", dumped);
            eprintln!("\\tfrom {}:#{integer_line}:in 'block in <main>'", #{location});
            eprintln!("\\tfrom {}:#{map_line}:in 'Array#map'", #{location});
            eprintln!("\\tfrom {}:#{map_line}:in '<main>'", #{location});
            std::process::exit(1);
        }
      RUST
    end

    def rust_string(text)
      '"' + text.each_codepoint.map { |codepoint|
        case codepoint
        when 34 then '\\"'
        when 92 then '\\\\'
        when 32..126 then codepoint.chr
        else "\\u{#{codepoint.to_s(16)}}"
        end
      }.join + '"'
    end
    private_class_method :rust_string
  end
end
