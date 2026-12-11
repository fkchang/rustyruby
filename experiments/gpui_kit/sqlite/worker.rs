#[derive(Clone, Debug)]
struct DbFailure {
    message: String,
    kind: String,
    record_id: Option<i64>,
    writes_before_failure: usize,
    rolled_back: bool,
}

impl DbFailure {
    fn database(error: r2r_seaorm::Error, record_id: Option<i64>, writes: usize) -> Self {
        Self { message: error.message, kind: error.kind.into(), record_id,
            writes_before_failure: writes, rolled_back: false }
    }

    fn unavailable(message: impl Into<String>) -> Self {
        Self { message: message.into(), kind: "unavailable".into(), record_id: None,
            writes_before_failure: 0, rolled_back: false }
    }
}

enum DbCommand { Load(Vec<i64>), Save(Vec<FormRecord>) }
type DbResult = Result<Vec<FormRecord>, DbFailure>;
type DbReceiver = async_channel::Receiver<DbResult>;
struct DbRequest { command: DbCommand, reply: async_channel::Sender<DbResult> }

#[derive(Clone)]
struct DbClient { sender: std::sync::mpsc::Sender<DbRequest> }

impl DbClient {
    fn start(path: String) -> Result<Self, DbFailure> {
        let (sender, receiver) = std::sync::mpsc::channel();
        std::thread::Builder::new().name("profile-database".into())
            .spawn(move || serve_database(path, receiver))
            .map_err(|error| DbFailure::unavailable(error.to_string()))?;
        Ok(Self { sender })
    }

    fn request(&self, command: DbCommand) -> Result<DbReceiver, DbFailure> {
        let (reply, receiver) = async_channel::bounded(1);
        self.sender.send(DbRequest { command, reply })
            .map_err(|_| DbFailure::unavailable("Database worker stopped"))?;
        Ok(receiver)
    }
}

fn serve_database(path: String, receiver: std::sync::mpsc::Receiver<DbRequest>) {
    let runtime = tokio::runtime::Builder::new_current_thread().enable_all().build();
    let store = match &runtime {
        Ok(runtime) => {
            // Refuse to silently create an empty database on a typo in the filename.
            if std::path::Path::new(&path).is_file() {
                runtime.block_on(r2r_seaorm::Store::open(format!("sqlite://{}?mode=rw", path)))
                    .map_err(|error| DbFailure::database(error, None, 0))
            } else { Err(DbFailure::unavailable("Database file does not exist")) }
        }
        Err(error) => Err(DbFailure::unavailable(error.to_string())),
    };
    for request in receiver {
        let result = match (&runtime, &store) {
            (Ok(runtime), Ok(store)) => runtime.block_on(async {
                match request.command {
                    DbCommand::Load(ids) => load_records(store, ids).await,
                    DbCommand::Save(drafts) => save_records(store, drafts).await,
                }
            }),
            (_, Err(error)) => Err(error.clone()),
            (Err(error), _) => Err(DbFailure::unavailable(error.to_string())),
        };
        // Closing a window drops its receiver. The transaction still finishes on this thread.
        let _ = request.reply.send_blocking(result);
    }
    if let (Ok(runtime), Ok(store)) = (runtime, store) {
        if let Err(error) = runtime.block_on(store.close()) { eprintln!("Database close: {}", error.message); }
    }
}
