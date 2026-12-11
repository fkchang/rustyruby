#[derive(Clone, Debug)]
struct DbError { kind: String, message: String }
impl DbError {
    fn new(kind: &str, message: impl Into<String>) -> Self { Self { kind: kind.into(), message: message.into() } }
}
impl From<r2r_seaorm::Error> for DbError {
    fn from(error: r2r_seaorm::Error) -> Self {
        let message = if error.kind == "constraint" {
            let field = EDITORS.iter().find_map(|editor| editor.fields.iter().find(|field|
                error.message.contains(&format!("{}.{}", editor.table, field.key))));
            field.map(|field| format!("{} is already in use. Choose a different value.", field.label))
                .unwrap_or_else(|| "A unique value is already in use. Choose a different value.".into())
        } else if error.message.contains("FOREIGN KEY constraint failed") {
            "The related record is no longer available. Refresh the list and choose another.".into()
        } else { error.message };
        Self::new(error.kind, message)
    }
}
enum Command { List, Save(Vec<Change>), Import { model: &'static str, path: String, job: ImportJob } }
type DbResult = Result<Vec<Record>, DbError>;
struct Request { command: Command, reply: async_channel::Sender<DbResult> }
struct Database { sender: std::sync::mpsc::Sender<Request> }

impl Database {
    fn start(path: String) -> Result<Self, DbError> {
        let (sender, receiver) = std::sync::mpsc::channel();
        std::thread::Builder::new().name("editor-database".into()).spawn(move || serve(path, receiver))
            .map_err(|error| DbError::new("worker", error.to_string()))?;
        Ok(Self { sender })
    }
    fn send(&self, command: Command) -> Result<async_channel::Receiver<DbResult>, DbError> {
        let (reply, receiver) = async_channel::bounded(1);
        self.sender.send(Request { command, reply }).map_err(|_| DbError::new("worker", "The database worker stopped. Your edits are still here."))?;
        Ok(receiver)
    }
}

fn serve(path: String, receiver: std::sync::mpsc::Receiver<Request>) {
    let runtime = tokio::runtime::Builder::new_current_thread().enable_all().build();
    let store = match &runtime {
        Ok(rt) => rt.block_on(open_store(&path)),
        Err(error) => Err(DbError::new("runtime", error.to_string())),
    };
    for request in receiver {
        let result = match (&runtime, &store) {
            (Ok(rt), Ok(store)) => rt.block_on(async {
                match request.command {
                    Command::List => list_records(store).await,
                    Command::Save(changes) => save_records(store, changes).await,
                    Command::Import { model, path, job } => import_records(store, model, path, job).await,
                }
            }),
            (_, Err(error)) => Err(error.clone()),
            (Err(error), _) => Err(DbError::new("runtime", error.to_string())),
        };
        let _ = request.reply.send_blocking(result);
    }
    if let (Ok(rt), Ok(store)) = (runtime, store) {
        if let Err(error) = rt.block_on(store.close()) { eprintln!("Database close: {}", error.message); }
    }
}
