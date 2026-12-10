    pub fn fatal<T>(error: Error) -> T {
        eprintln!("{}: {}", error.kind, error.message);
        std::process::exit(1)
    }

    pub struct Configuration { pub url: String, pub pool: u32 }

    fn configured(url: String, pool: u32) -> Result<Configuration, Error> {
        if url.contains(":memory:") && pool != 1 {
            return Err(Error::new("configuration", "in-memory SQLite requires pool: 1"));
        }
        Ok(Configuration { url, pool })
    }

    pub fn configuration() -> Result<Configuration, Error> {
        if let Ok(url) = std::env::var("DATABASE_URL") {
            if !url.is_empty() {
                let pool = std::env::var("DATABASE_POOL").unwrap_or_else(|_| "1".to_owned());
                return configured(url, parse_pool(&pool)?);
            }
        }
        let path = std::env::var("RUBY2RUST_DATABASE_CONFIG").unwrap_or_else(|_| "config/database.yml".to_owned());
        let source = std::fs::read_to_string(&path)
            .map_err(|error| Error::new("configuration", format!("cannot read {path}: {error}")))?;
        let environment = std::env::var("RUBY2RUST_ENV").or_else(|_| std::env::var("RACK_ENV"))
            .unwrap_or_else(|_| "development".to_owned());
        let mut selected = false;
        let mut found = false;
        let mut sections = std::collections::HashSet::new();
        let mut entries = std::collections::HashMap::new();
        for (index, line) in source.lines().enumerate() {
            let trimmed = line.trim();
            if trimmed.is_empty() || trimmed.starts_with('#') { continue; }
            let invalid = || Error::new("configuration", format!("{path}:{}: expected environment mappings with scalar adapter/database/url/pool values; ERB, YAML aliases and tags are unsupported", index + 1));
            if trimmed.contains("<%") || trimmed.starts_with(['&', '*', '!']) || line.contains('\t') { return Err(invalid()); }
            if !line.starts_with(' ') {
                let section = trimmed.strip_suffix(':').ok_or_else(invalid)?;
                if section.is_empty() || !section.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'_' || c == b'-') || !sections.insert(section.to_owned()) { return Err(invalid()); }
                selected = section == environment;
                found |= selected;
                continue;
            }
            if !line.starts_with("  ") || line.starts_with("   ") { return Err(invalid()); }
            let (key, raw) = trimmed.split_once(':').ok_or_else(invalid)?;
            if !matches!(key, "adapter" | "database" | "url" | "pool") { return Err(invalid()); }
            let raw = raw.trim();
            let raw = if raw.starts_with(['"', '\'']) { raw } else { raw.split(" #").next().unwrap().trim_end() };
            if raw.contains('\\') { return Err(invalid()); }
            if raw.len() < 2 && (raw.starts_with('"') || raw.starts_with('\'')) { return Err(invalid()); }
            if raw.starts_with('"') != raw.ends_with('"') || raw.starts_with('\'') != raw.ends_with('\'') { return Err(invalid()); }
            let value = if raw.starts_with('"') && raw.ends_with('"') || raw.starts_with('\'') && raw.ends_with('\'') {
                let value = &raw[1..raw.len()-1];
                let quote = raw.as_bytes()[0] as char;
                if value.contains(quote) { return Err(invalid()); }
                value
            } else { raw };
            if value.is_empty() || value.starts_with(['&', '*', '!', '{', '[']) { return Err(invalid()); }
            if selected && entries.insert(key.to_owned(), value.to_owned()).is_some() { return Err(invalid()); }
        }
        if !found { return Err(Error::new("configuration", format!("{path}: missing environment {environment}"))); }
        let pool = parse_pool(entries.get("pool").map(String::as_str).unwrap_or("1"))?;
        if let Some(url) = entries.get("url") { return configured(url.clone(), pool); }
        if entries.get("adapter").map(String::as_str) != Some("sqlite3") {
            return Err(Error::new("configuration", "expected adapter: sqlite3 or url"));
        }
        let database = entries.get("database").ok_or_else(|| Error::new("configuration", "missing database path"))?;
        if database == ":memory:" { configured("sqlite::memory:".to_owned(), pool) }
        else { configured(format!("sqlite://{database}?mode=rwc"), pool) }
    }

    fn parse_pool(value: &str) -> Result<u32, Error> {
        value.parse::<u32>().ok().filter(|pool| *pool > 0)
            .ok_or_else(|| Error::new("configuration", "pool must be a positive integer"))
    }
