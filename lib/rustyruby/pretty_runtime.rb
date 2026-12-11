module RustyRuby
  module PrettyRuntime
    SOURCE = <<~'RUST'
      enum R2rPretty {
          Text(String, &'static str),
          Group(String, &'static str, &'static str, Vec<R2rPretty>),
          Pair(Box<R2rPretty>, &'static str, Box<R2rPretty>),
      }
      impl R2rPretty {
          fn flat(&self, color: bool) -> String {
              match self {
                  Self::Text(value, shade) => {
                      if color && !shade.is_empty() { format!("\x1b[{}m{}\x1b[0m", shade, value) }
                      else { value.clone() }
                  }
                  Self::Group(open, close, separator, items) => {
                      format!("{}{}{}", open, items.iter().map(|item| item.flat(color)).collect::<Vec<_>>().join(separator), close)
                  }
                  Self::Pair(key, separator, value) => format!("{}{}{}", key.flat(color), separator, value.flat(color)),
              }
          }
          fn render(&self, indent: usize, column: usize, width: usize, color: bool) -> String {
              let plain = self.flat(false);
              if !plain.contains('\n') && plain.chars().count() <= width.saturating_sub(column) {
                  return self.flat(color);
              }
              match self {
                  Self::Text(_, _) => self.flat(color),
                  Self::Pair(key, separator, value) => {
                      let next_column = column + key.flat(false).chars().count() + separator.chars().count();
                      format!("{}{}{}", key.flat(color), separator, value.render(indent, next_column, width, color))
                  }
                  Self::Group(open, close, separator, items) => {
                      if items.is_empty() { return self.flat(color); }
                      let pad = " ".repeat(indent + 2);
                      let lines = items.iter().map(|item| format!("{}{}", pad, item.render(indent + 2, indent + 2, width, color))).collect::<Vec<_>>();
                      format!("{}\n{}\n{}{}", open.trim_end(), lines.join(&format!("{}\n", separator.trim_end())), " ".repeat(indent), close)
                  }
              }
          }
      }
      fn r2r_pretty_print(value: R2rPretty, repl: bool) {
          use std::io::IsTerminal;
          let terminal = if repl {
              std::env::var("RUSTYRUBY_REPL_TTY").as_deref() == Ok("1")
          } else { std::io::stdout().is_terminal() };
          let color = if repl {
              std::env::var("RUSTYRUBY_REPL_COLOR").as_deref() == Ok("1")
          } else {
              terminal && std::env::var_os("NO_COLOR").is_none() && std::env::var("TERM").as_deref() != Ok("dumb")
          };
          let width = if terminal {
              std::env::var("COLUMNS").ok().and_then(|value| value.parse::<usize>().ok()).filter(|value| (20..=240).contains(value)).unwrap_or(80)
          } else { 80 };
          println!("{}", value.render(0, 0, width, color));
      }
    RUST
  end
end
