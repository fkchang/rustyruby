module RustyRuby
  module AppFileRuntime
    GLOB_SOURCE = <<~'RUST'
      fn r2r_glob(pattern: &str) -> Vec<String> {
          if pattern.contains("**") || pattern.ends_with('/') || pattern.chars().any(|c| matches!(c, '[' | ']' | '{' | '}' | '\\')) {
              panic!("Dir.glob supports only literal path segments, *, and ?");
          }
          let mut paths = if pattern.starts_with('/') {
              vec![std::path::PathBuf::from("/")]
          } else {
              vec![std::path::PathBuf::new()]
          };
          for segment in pattern.split('/').filter(|part| !part.is_empty()) {
              let wildcard = segment.contains('*') || segment.contains('?');
              let mut next = Vec::new();
              for path in paths {
                  if wildcard {
                      let directory = if path.as_os_str().is_empty() { std::path::Path::new(".") } else { path.as_path() };
                      let Ok(entries) = std::fs::read_dir(directory) else { continue; };
                      for entry in entries.flatten() {
                          let name = entry.file_name();
                          let Some(name) = name.to_str() else { continue; };
                          if name.starts_with('.') && !segment.starts_with('.') { continue; }
                          if r2r_glob_segment(segment, name) { next.push(path.join(name)); }
                      }
                  } else {
                      let candidate = path.join(segment);
                      if candidate.exists() { next.push(candidate); }
                  }
              }
              paths = next;
          }
          if pattern.is_empty() { return Vec::new(); }
          let mut result = paths.into_iter().map(|path| path.to_string_lossy().into_owned()).collect::<Vec<String>>();
          result.sort();
          result.dedup();
          result
      }

      fn r2r_glob_segment(pattern: &str, name: &str) -> bool {
          let pattern = pattern.chars().collect::<Vec<_>>();
          let name = name.chars().collect::<Vec<_>>();
          let mut current = vec![false; name.len() + 1];
          current[0] = true;
          for part in pattern {
              let mut next = vec![false; name.len() + 1];
              if part == '*' {
                  next[0] = current[0];
                  for index in 1..=name.len() { next[index] = current[index] || next[index - 1]; }
              } else {
                  for index in 1..=name.len() {
                      next[index] = current[index - 1] && (part == '?' || part == name[index - 1]);
                  }
              }
              current = next;
          }
          current[name.len()]
      }
    RUST
  end
end
