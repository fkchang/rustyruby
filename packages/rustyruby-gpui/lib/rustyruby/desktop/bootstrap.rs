struct LaunchOptions { path: String, initialize_only: bool }

fn launch_options() -> Result<LaunchOptions, String> {
    let mut args = std::env::args().skip(1);
    let mut path = std::env::var("RUSTYRUBY_DATABASE").or_else(|_| std::env::var("RUBY2RUST_DATABASE")).ok();
    let mut initialize_only = false;
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--init-db" => initialize_only = true,
            "--database" => path = Some(args.next().ok_or("--database requires a filename")?),
            _ if !arg.starts_with('-') && path.is_none() => path = Some(arg),
            _ => return Err("Usage: app [--database PATH] [--init-db]".into()),
        }
    }
    let path = match path {
        Some(path) => std::path::PathBuf::from(path),
        None => {
            let home = std::env::var_os("HOME").ok_or("Set RUSTYRUBY_DATABASE or pass --database")?;
            let base = if cfg!(target_os = "macos") { std::path::PathBuf::from(home).join("Library/Application Support") }
                else { std::env::var_os("XDG_DATA_HOME").map(std::path::PathBuf::from).unwrap_or_else(|| std::path::PathBuf::from(home).join(".local/share")) };
            let current = base.join("rustyruby").join(APP_DATA_KEY).join("data.sqlite");
            let legacy = base.join("ruby2rust").join(APP_DATA_KEY).join("data.sqlite");
            if !current.exists() && legacy.is_file() { legacy } else { current }
        }
    };
    let path = if path.is_absolute() { path } else { std::env::current_dir().map_err(|e| e.to_string())?.join(path) };
    Ok(LaunchOptions { path: path.to_str().ok_or("Database path must be UTF-8")?.into(), initialize_only })
}

async fn open_store(path: &str) -> Result<r2r_seaorm::Store, DbError> {
    if let Some(parent) = std::path::Path::new(path).parent() {
        std::fs::create_dir_all(parent).map_err(|e| DbError::new("open", e.to_string()))?;
    }
    let created = match std::fs::OpenOptions::new().write(true).create_new(true).open(path) {
        Ok(_) => true,
        Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => false,
        Err(error) => return Err(DbError::new("open", error.to_string())),
    };
    let store = match r2r_seaorm::Store::open(format!("sqlite://{path}?mode=rw")).await {
        Ok(store) => store,
        Err(error) => { if created { let _ = std::fs::remove_file(path); } return Err(DbError::from(error)); }
    };
    if created {
        if let Err(error) = store.install_schema(SCHEMA_DDL).await.checked() {
            let close = store.close().await;
            if close.is_ok() { let _ = std::fs::remove_file(path); }
            return Err(DbError::from(error));
        }
    }
    Ok(store)
}
