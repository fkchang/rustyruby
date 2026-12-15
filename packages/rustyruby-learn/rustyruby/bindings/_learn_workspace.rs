pub mod r2r_learn_workspace {
    use base64::{engine::general_purpose::STANDARD, Engine as _};
    use sha2::{Digest, Sha256};
    use std::fs::{self, File, OpenOptions};
    use std::io::{Read, Write};
    use std::os::unix::fs::{DirBuilderExt, MetadataExt, OpenOptionsExt, PermissionsExt};
    use std::path::{Path, PathBuf};
    use std::sync::atomic::{AtomicU64, Ordering};
    use std::sync::OnceLock;
    use std::time::{Duration, Instant};

    const LIMIT: usize = 65_536;

    // Both editors use zero-based rows. Only the wire format is one-based.
    #[derive(Clone, Debug, Default, PartialEq, Eq)]
    pub struct LineMap {
        origins: Vec<Option<usize>>,
        ranges: std::collections::BTreeMap<usize, Vec<(usize, usize)>>,
    }

    impl LineMap {
        pub fn parse(payload: &str, rust: &str, ruby: &str) -> Option<Self> {
            if payload.is_empty() || payload.len() > LIMIT || rust.len() > LIMIT || ruby.len() > LIMIT {
                return None;
            }
            let row = |value: &str| {
                if !value.bytes().all(|b| b.is_ascii_digit()) { return None; }
                value.parse::<usize>().ok()?.checked_sub(1)
            };
            let mut map = Self::default();
            let ruby_lines = ruby.lines().count();
            map.origins.resize(rust.lines().count(), None);
            let mut next = 0;
            for run in payload.split(',') {
                let mut fields = run.split(':');
                let source = row(fields.next()?)?;
                let first = row(fields.next()?)?;
                let last = row(fields.next()?)?;
                if fields.next().is_some() || source >= ruby_lines || first < next ||
                    last < first || last >= map.origins.len() {
                    return None;
                }
                map.origins[first..=last].fill(Some(source));
                map.ranges.entry(source).or_default().push((first, last));
                next = last + 1;
            }
            Some(map)
        }

        pub fn ruby_line(&self, rust: usize) -> Option<usize> {
            self.origins.get(rust).copied().flatten()
        }

        pub fn rust_ranges(&self, ruby: usize) -> &[(usize, usize)] {
            self.ranges.get(&ruby).map(Vec::as_slice).unwrap_or_default()
        }
    }
    const MARKER: &[u8] = b"rustyruby-learn-copy-v2\n";
    const ACTIVE: &[u8] = b"rustyruby-learn-active-v2\n";
    const FINISHED: &[u8] = b"rustyruby-learn-finished-v2\n";
    static NEXT: AtomicU64 = AtomicU64::new(0);
    static STARTED: OnceLock<Instant> = OnceLock::new();

    fn error(message: &str) -> String { format!("error\t{message}") }
    fn revision(path: &Path, bytes: &[u8]) -> Result<String, String> {
        let metadata = fs::symlink_metadata(path).map_err(|_| "cannot inspect learner copy".to_string())?;
        if !metadata.is_file() || metadata.file_type().is_symlink() {
            return Err("learner copy is not a regular file".into());
        }
        let mut digest = Sha256::new();
        digest.update(bytes);
        digest.update(metadata.dev().to_le_bytes());
        digest.update(metadata.ino().to_le_bytes());
        digest.update(metadata.mtime().to_le_bytes());
        digest.update(metadata.mtime_nsec().to_le_bytes());
        Ok(format!("{:x}", digest.finalize()))
    }
    fn valid_revision(value: &str) -> bool {
        value.len() == 64 && value.bytes().all(|byte| byte.is_ascii_hexdigit() && !byte.is_ascii_uppercase())
    }
    fn valid_name(name: &str) -> bool {
        name.ends_with(".rb") && name.len() > 3 && name.bytes().all(|byte|
            byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_' | b'.')) &&
            !name.starts_with('.') && !name.contains("..")
    }
    fn regular(path: &Path) -> Result<bool, String> {
        match fs::symlink_metadata(path) {
            Ok(metadata) if metadata.is_file() && !metadata.file_type().is_symlink() => Ok(true),
            Ok(_) => Err("owned path is not a regular file".into()),
            Err(err) if err.kind() == std::io::ErrorKind::NotFound => Ok(false),
            Err(_) => Err("cannot inspect owned path".into()),
        }
    }
    fn read_limited(path: &Path) -> Result<Vec<u8>, String> {
        let metadata = fs::symlink_metadata(path).map_err(|_| "unable to read source".to_string())?;
        if !metadata.is_file() || metadata.file_type().is_symlink() { return Err("source is not a regular file".into()); }
        if metadata.len() > LIMIT as u64 { return Err("source exceeds 65536 bytes".into()); }
        let mut bytes = Vec::new();
        File::open(path).and_then(|file| file.take((LIMIT + 1) as u64).read_to_end(&mut bytes))
            .map_err(|_| "unable to read source".to_string())?;
        if bytes.len() > LIMIT { return Err("source exceeds 65536 bytes".into()); }
        std::str::from_utf8(&bytes).map_err(|_| "source must be UTF-8".to_string())?;
        Ok(bytes)
    }
    fn workspace(path: &str) -> Result<PathBuf, String> {
        let selected = Path::new(path);
        if !selected.is_absolute() { return Err("workspace must be absolute".into()); }
        fs::create_dir_all(selected).map_err(|_| "cannot create workspace".to_string())?;
        let base = selected.canonicalize().map_err(|_| "cannot resolve workspace".to_string())?;
        if !base.is_dir() { return Err("workspace is not a directory".into()); }
        Ok(base)
    }
    fn with_lock<T>(base: &Path, operation: impl FnOnce() -> Result<T, String>) -> Result<T, String> {
        let path = base.join(".rustyruby-learn.lock");
        regular(&path)?;
        let lock = OpenOptions::new().read(true).write(true).create(true).mode(0o600).open(path)
            .map_err(|_| "cannot lock workspace".to_string())?;
        rustix::fs::flock(&lock, rustix::fs::FlockOperation::LockExclusive)
            .map_err(|_| "cannot lock workspace".to_string())?;
        operation()
    }
    fn marker_path(base: &Path, name: &str) -> PathBuf { base.join(format!("{name}.rustyruby-owned")) }
    fn owned(base: &Path, name: &str) -> Result<bool, String> {
        let copy = base.join(name);
        let exists = regular(&copy)?;
        let marker = marker_path(base, name);
        if exists {
            if !regular(&marker)? { return Err("existing copy lacks ownership marker".into()); }
            if fs::read(marker).map_err(|_| "cannot read ownership marker".to_string())? != MARKER {
                return Err("invalid ownership marker".into());
            }
        } else if regular(&marker)? {
            if fs::read(marker).map_err(|_| "cannot read ownership marker".to_string())? != MARKER {
                return Err("invalid ownership marker".into());
            }
        }
        Ok(exists)
    }
    fn create_owned(base: &Path, name: &str, bytes: &[u8]) -> Result<(), String> {
        let copy = base.join(name);
        let mut file = OpenOptions::new().write(true).create_new(true).mode(0o600).open(&copy)
            .map_err(|_| "cannot create learner copy".to_string())?;
        if file.write_all(bytes).and_then(|_| file.sync_all()).is_err() {
            let _ = fs::remove_file(&copy);
            return Err("cannot write learner copy".into());
        }
        let marker = marker_path(base, name);
        if !regular(&marker)? {
            let result = OpenOptions::new().write(true).create_new(true).mode(0o600).open(&marker)
                .and_then(|mut owned| owned.write_all(MARKER).and_then(|_| owned.sync_all()));
            if result.is_err() {
                let _ = fs::remove_file(&copy);
                return Err("cannot mark learner copy".into());
            }
        }
        Ok(())
    }
    fn replace(base: &Path, name: &str, bytes: &[u8]) -> Result<(), String> {
        let nonce = NEXT.fetch_add(1, Ordering::Relaxed);
        let temporary = base.join(format!(".{name}.{}.{}.tmp", std::process::id(), nonce));
        let mut file = OpenOptions::new().write(true).create_new(true).mode(0o600).open(&temporary)
            .map_err(|_| "cannot stage learner copy".to_string())?;
        let result = file.write_all(bytes).and_then(|_| file.sync_all())
            .and_then(|_| fs::rename(&temporary, base.join(name)));
        if result.is_err() {
            let _ = fs::remove_file(&temporary);
            return Err("cannot save learner copy".into());
        }
        Ok(())
    }
    fn open_inner(base: &Path, name: &str, fixture: &str) -> Result<String, String> {
        if !valid_name(name) { return Err("invalid copy name".into()); }
        with_lock(base, || {
            if !owned(base, name)? {
                let template = read_limited(Path::new(fixture))?;
                create_owned(base, name, &template)?;
            }
            let bytes = read_limited(&base.join(name))?;
            Ok(format!("ok\t{}\t{}", revision(&base.join(name), &bytes)?, STANDARD.encode(bytes)))
        })
    }
    pub fn open(workspace_path: &str, name: &str, fixture: &str) -> String {
        workspace(workspace_path).and_then(|base| open_inner(&base, name, fixture))
            .unwrap_or_else(|message| error(&message))
    }
    pub fn save(workspace_path: &str, name: &str, expected: &str, payload: &str) -> String {
        let operation = || -> Result<String, String> {
            if !valid_name(name) || !valid_revision(expected) { return Err("invalid save request".into()); }
            let source = read_limited(Path::new(payload))?;
            let base = workspace(workspace_path)?;
            with_lock(&base, || {
                if !owned(&base, name)? { return Err("learner copy is missing".into()); }
                let current = read_limited(&base.join(name))?;
                let actual = revision(&base.join(name), &current)?;
                if actual != expected { return Ok(format!("conflict\t{actual}")); }
                replace(&base, name, &source)?;
                Ok(format!("saved\t{}", revision(&base.join(name), &source)?))
            })
        };
        operation().unwrap_or_else(|message| error(&message))
    }
    pub fn reset(workspace_path: &str, name: &str, expected: &str, fixture: &str) -> String {
        let operation = || -> Result<String, String> {
            if !valid_name(name) || !valid_revision(expected) { return Err("invalid reset request".into()); }
            let template = read_limited(Path::new(fixture))?;
            let base = workspace(workspace_path)?;
            with_lock(&base, || {
                if !owned(&base, name)? { return Err("learner copy is missing".into()); }
                let current = read_limited(&base.join(name))?;
                let actual = revision(&base.join(name), &current)?;
                if actual != expected { return Ok(format!("conflict\t{actual}")); }
                replace(&base, name, &template)?;
                Ok(format!("saved\t{}", revision(&base.join(name), &template)?))
            })
        };
        operation().unwrap_or_else(|message| error(&message))
    }
    fn run_directory(base: &Path) -> Result<PathBuf, String> {
        let runs = base.join(".rustyruby-runs");
        match fs::symlink_metadata(&runs) {
            Ok(metadata) if metadata.is_dir() && !metadata.file_type().is_symlink() => {},
            Ok(_) => return Err("run directory is not owned".into()),
            Err(err) if err.kind() == std::io::ErrorKind::NotFound => {
                fs::DirBuilder::new().mode(0o700).create(&runs)
                    .map_err(|_| "cannot create run directory".to_string())?;
            },
            Err(_) => return Err("cannot inspect run directory".into()),
        }
        Ok(runs)
    }
    pub fn snapshot(workspace_path: &str, name: &str, expected: &str) -> String {
        let operation = || -> Result<String, String> {
            if !valid_name(name) { return Err("invalid copy name".into()); }
            if !valid_revision(expected) { return Err("revision required".into()); }
            let base = workspace(workspace_path)?;
            with_lock(&base, || {
                if !owned(&base, name)? { return Err("learner copy is missing".into()); }
                let source = read_limited(&base.join(name))?;
                let actual = revision(&base.join(name), &source)?;
                if actual != expected { return Ok(format!("conflict\t{actual}")); }
                let runs = run_directory(&base)?;
                let nonce = NEXT.fetch_add(1, Ordering::Relaxed);
                let directory = runs.join(format!("{}-{nonce}", std::process::id()));
                fs::DirBuilder::new().mode(0o700).create(&directory)
                    .map_err(|_| "cannot create run snapshot".to_string())?;
                let path = directory.join(name);
                let result = OpenOptions::new().write(true).create_new(true).mode(0o600).open(&path)
                    .and_then(|mut file| file.write_all(&source).and_then(|_| file.sync_all()))
                    .and_then(|_| fs::set_permissions(&path, fs::Permissions::from_mode(0o400)))
                    .and_then(|_| OpenOptions::new().write(true).create_new(true).mode(0o600)
                        .open(directory.join(".active"))
                        .and_then(|mut marker| marker.write_all(ACTIVE).and_then(|_| marker.sync_all())));
                if result.is_err() {
                    let _ = fs::remove_dir_all(&directory);
                    return Err("cannot write run snapshot".into());
                }
                Ok(path.to_string_lossy().into_owned())
            })
        };
        operation().unwrap_or_else(|message| error(&message))
    }
    fn prune_snapshots(runs: &Path) {
        let Ok(entries) = fs::read_dir(runs) else { return; };
        let mut completed = Vec::new();
        for entry in entries.flatten() {
            let directory = entry.path();
            let Ok(metadata) = fs::symlink_metadata(&directory) else { continue; };
            if !metadata.is_dir() || metadata.file_type().is_symlink() { continue; }
            let finished = directory.join(".finished");
            if regular(&finished) == Ok(true) && fs::read(&finished).ok().as_deref() == Some(FINISHED) {
                if let Ok(modified) = metadata.modified() { completed.push((modified, directory)); }
                continue;
            }
            let active = directory.join(".active");
            if regular(&active) == Ok(true) && fs::read(&active).ok().as_deref() == Some(ACTIVE) &&
                metadata.modified().ok().and_then(|time| time.elapsed().ok()).is_some_and(|age| age > Duration::from_secs(3600)) {
                let _ = fs::remove_dir_all(directory);
            }
        }
        completed.sort_by_key(|(modified, _)| *modified);
        let remove = completed.len().saturating_sub(8);
        for (_, directory) in completed.into_iter().take(remove) {
            let _ = fs::remove_dir_all(directory);
        }
    }
    pub fn finish_snapshot(workspace_path: &str, snapshot: &str, retain: bool) {
        let Ok(base) = workspace(workspace_path) else { return; };
        let path = Path::new(snapshot);
        let Some(directory) = path.parent() else { return; };
        let runs = base.join(".rustyruby-runs");
        if directory.parent() != Some(runs.as_path()) { return; }
        if !valid_name(path.file_name().and_then(|name| name.to_str()).unwrap_or("")) { return; }
        if regular(path) != Ok(true) { return; }
        let active = directory.join(".active");
        if regular(&active) != Ok(true) || fs::read(&active).ok().as_deref() != Some(ACTIVE) { return; }
        if retain {
            if fs::rename(&active, directory.join(".finished")).is_ok() {
                let _ = fs::write(directory.join(".finished"), FINISHED);
            }
        } else {
            let _ = fs::remove_dir_all(directory);
        }
        prune_snapshots(&runs);
    }
    pub fn stage(source: &str) -> String {
        if source.len() > LIMIT { return error("source exceeds 65536 bytes"); }
        let nonce = NEXT.fetch_add(1, Ordering::Relaxed);
        let path = std::env::temp_dir().join(format!("rustyruby-learn-stage-{}-{nonce}.rb", std::process::id()));
        match OpenOptions::new().write(true).create_new(true).mode(0o600).open(&path)
            .and_then(|mut file| file.write_all(source.as_bytes()).and_then(|_| file.sync_all())) {
            Ok(()) => path.to_string_lossy().into_owned(),
            Err(_) => { let _ = fs::remove_file(path); error("cannot stage source") }
        }
    }
    pub fn cleanup_stage(path: &str) {
        let candidate = Path::new(path);
        let name = candidate.file_name().and_then(|name| name.to_str()).unwrap_or("");
        if candidate.parent() == Some(std::env::temp_dir().as_path()) &&
            name.starts_with("rustyruby-learn-stage-") && name.ends_with(".rb") {
            let _ = fs::remove_file(candidate);
        }
    }
    fn stop_directory(path: &str) -> Result<PathBuf, String> {
        let token = Path::new(path);
        let directory = token.parent().ok_or("invalid stop token")?;
        let name = directory.file_name().and_then(|name| name.to_str()).unwrap_or("");
        if token.file_name().and_then(|name| name.to_str()) != Some("stop") ||
            directory.parent() != Some(std::env::temp_dir().as_path()) ||
            !name.starts_with("rustyruby-learn-stop-") {
            return Err("invalid stop token".into());
        }
        let metadata = fs::symlink_metadata(directory).map_err(|_| "missing stop token".to_string())?;
        if !metadata.is_dir() || metadata.file_type().is_symlink() { return Err("invalid stop token".into()); }
        let marker = directory.join(".owned");
        if !regular(&marker)? || fs::read(marker).map_err(|_| "invalid stop token".to_string())? != b"rustyruby-learn-stop-v2\n" {
            return Err("invalid stop token".into());
        }
        Ok(directory.to_path_buf())
    }
    pub fn create_stop_token() -> String {
        let nonce = NEXT.fetch_add(1, Ordering::Relaxed);
        let directory = std::env::temp_dir().join(format!("rustyruby-learn-stop-{}-{nonce}", std::process::id()));
        if fs::DirBuilder::new().mode(0o700).create(&directory).is_err() {
            return error("cannot create stop token");
        }
        let marker = directory.join(".owned");
        let result = OpenOptions::new().write(true).create_new(true).mode(0o600).open(&marker)
            .and_then(|mut file| file.write_all(b"rustyruby-learn-stop-v2\n").and_then(|_| file.sync_all()));
        if result.is_err() {
            let _ = fs::remove_file(marker);
            let _ = fs::remove_dir(directory);
            return error("cannot create stop token");
        }
        directory.join("stop").to_string_lossy().into_owned()
    }
    pub fn request_stop(path: &str) -> String {
        if stop_directory(path).is_err() { return error("invalid stop token"); }
        let token = Path::new(path);
        match regular(token) {
            Ok(true) => String::from("stopped"),
            Ok(false) => match OpenOptions::new().write(true).create_new(true).mode(0o600).open(token)
                .and_then(|mut file| file.write_all(b"stop\n")) {
                Ok(()) => String::from("stopped"),
                Err(_) => error("cannot request stop"),
            },
            Err(_) => error("invalid stop token"),
        }
    }
    pub fn stop_requested(path: &str) -> bool {
        stop_directory(path).is_ok() && regular(Path::new(path)) == Ok(true)
    }
    pub fn valid_stop_token(path: &str) -> bool { stop_directory(path).is_ok() }
    pub fn cleanup_stop_token(path: &str) {
        let Ok(directory) = stop_directory(path) else { return; };
        if regular(Path::new(path)) == Ok(true) { let _ = fs::remove_file(path); }
        let _ = fs::remove_file(directory.join(".owned"));
        let _ = fs::remove_dir(directory);
    }
    pub fn begin_job() { let _ = STARTED.set(Instant::now()); }
    pub fn preview_input(path: &str) -> String {
        match read_limited(Path::new(path)) {
            Ok(_) => String::new(),
            Err(message) => error(&message),
        }
    }
    pub fn preview_expired() -> bool {
        job_expired() || STARTED.get().is_some_and(|start| start.elapsed() >= Duration::from_secs(10))
    }
    pub fn job_expired() -> bool {
        let limit = std::env::var("R2R_LEARN_JOB_TIMEOUT_MS").ok()
            .and_then(|value| value.parse::<u64>().ok())
            .filter(|value| (50..=120_000).contains(value))
            .unwrap_or(120_000);
        STARTED.get().is_some_and(|start| start.elapsed() >= Duration::from_millis(limit))
    }
    pub fn job_tick() { std::thread::sleep(Duration::from_millis(25)); }
    pub fn encode(source: &str) -> String { STANDARD.encode(source.as_bytes()) }

    const UNIVERSITY_PROGRESS: &str = ".rustyruby-university-progress";

    fn university_ids(allowed: &str) -> Result<Vec<&str>, String> {
        let ids: Vec<&str> = allowed.split(',').collect();
        if ids.is_empty() || ids.len() > 32 || ids.iter().any(|id|
            !id.starts_with("uni-") || id.len() < 5 ||
            !id.bytes().all(|byte| byte.is_ascii_lowercase() || byte.is_ascii_digit() || byte == b'-')
        ) {
            return Err("invalid university course".into());
        }
        for (index, id) in ids.iter().enumerate() {
            if ids[..index].contains(id) { return Err("duplicate university lesson".into()); }
        }
        Ok(ids)
    }
    fn read_university(base: &Path, ids: &[&str]) -> Result<Vec<String>, String> {
        if !owned(base, UNIVERSITY_PROGRESS)? { return Ok(Vec::new()); }
        let bytes = read_limited(&base.join(UNIVERSITY_PROGRESS))?;
        if bytes.len() > 1024 { return Err("university progress is too large".into()); }
        let text = std::str::from_utf8(&bytes).map_err(|_| "invalid university progress".to_string())?;
        if !text.is_empty() && !text.ends_with('\n') { return Err("invalid university progress".into()); }
        let mut recorded = Vec::new();
        for line in text.lines() {
            if !ids.contains(&line) || recorded.iter().any(|seen| seen == line) {
                return Err("invalid university progress".into());
            }
            recorded.push(line.to_string());
        }
        let mut ordered = Vec::new();
        for id in ids {
            if recorded.iter().any(|seen| seen.as_str() == *id) { ordered.push((*id).to_string()); }
        }
        Ok(ordered)
    }
    pub fn university_progress(workspace_path: &str, allowed: &str) -> String {
        let operation = || -> Result<String, String> {
            let ids = university_ids(allowed)?;
            let base = workspace(workspace_path)?;
            with_lock(&base, || Ok(read_university(&base, &ids)?.join(",")))
        };
        operation().unwrap_or_else(|message| error(&message))
    }
    pub fn complete_university(workspace_path: &str, id: &str, allowed: &str) -> String {
        let operation = || -> Result<String, String> {
            let ids = university_ids(allowed)?;
            if !ids.contains(&id) { return Err("unknown university lesson".into()); }
            let base = workspace(workspace_path)?;
            with_lock(&base, || {
                let mut completed = read_university(&base, &ids)?;
                if completed.iter().any(|done| done == id) { return Ok(completed.join(",")); }
                completed.push(id.to_string());
                let mut ordered = Vec::new();
                for candidate in &ids {
                    if completed.iter().any(|done| done.as_str() == *candidate) { ordered.push((*candidate).to_string()); }
                }
                completed = ordered;
                let contents = format!("{}\n", completed.join("\n"));
                if owned(&base, UNIVERSITY_PROGRESS)? {
                    replace(&base, UNIVERSITY_PROGRESS, contents.as_bytes())?;
                } else {
                    create_owned(&base, UNIVERSITY_PROGRESS, contents.as_bytes())?;
                }
                Ok(completed.join(","))
            })
        };
        operation().unwrap_or_else(|message| error(&message))
    }
}
