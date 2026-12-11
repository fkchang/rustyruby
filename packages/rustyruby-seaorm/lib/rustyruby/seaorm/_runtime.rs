mod r2r_seaorm {
    use sea_orm::{ConnectOptions, ConnectionTrait, Database, DatabaseConnection, DatabaseTransaction, DbErr, TransactionTrait};
    use std::cell::{Cell, RefCell};
    use std::rc::Rc;
    use std::time::Duration;

    #[derive(Clone, Debug)]
    pub struct Error {
        pub kind: &'static str,
        pub message: String,
    }

    impl Error {
        pub fn new(kind: &'static str, message: impl Into<String>) -> Self {
            Self { kind, message: message.into() }
        }

        pub fn backend(error: DbErr) -> Self {
            let message = error.to_string();
            let kind = if message.contains("UNIQUE constraint failed") {
                "constraint"
            } else if message.contains("no such table") || message.contains("no such column") || message.contains("already exists") {
                "schema"
            } else {
                "backend"
            };
            Self::new(kind, message)
        }
    }

    #[derive(Clone)]
    pub struct Outcome<T: Clone> {
        value: Option<T>,
        error: Option<Error>,
        found: bool,
    }

    impl<T: Clone> Outcome<T> {
        pub fn success(value: T) -> Self {
            Self { value: Some(value), error: None, found: false }
        }

        pub fn found(value: T) -> Self {
            Self { value: Some(value), error: None, found: true }
        }

        pub fn missing() -> Self {
            Self { value: None, error: None, found: false }
        }

        pub fn failure(error: Error) -> Self {
            Self { value: None, error: Some(error), found: false }
        }

        pub fn ok(&self) -> bool { self.error.is_none() }
        pub fn is_found(&self) -> bool { self.found }
        pub fn not_found(&self) -> bool {
            self.error.as_ref().is_some_and(|error| error.kind == "not_found")
        }
        pub fn backend_error(&self) -> bool {
            self.error.as_ref().is_some_and(|error| {
                matches!(error.kind, "backend" | "schema" | "constraint" | "open")
            })
        }
        pub fn error_kind(&self) -> String {
            self.error.as_ref().map_or("none", |error| error.kind).to_owned()
        }
        pub fn error_message(&self) -> String {
            self.error.as_ref().map_or("", |error| error.message.as_str()).to_owned()
        }
        pub fn checked(&self) -> Result<T, Error> {
            self.value.clone().ok_or_else(|| self.error.clone().unwrap_or_else(||
                Error::new("not_found", "optional lookup has no row")))
        }
    }

    pub struct Store {
        pub db: DatabaseConnection,
        pub runtime_state: Rc<RuntimeState>,
    }

    pub struct RuntimeState {
        pub active_transaction: Cell<bool>,
        pub transaction_state: RefCell<Option<Rc<TransactionState>>>,
    }

    pub struct TransactionLease {
        runtime_state: Rc<RuntimeState>,
    }

    impl TransactionLease {
        pub fn acquire(runtime_state: Rc<RuntimeState>) -> Result<Self, Error> {
            if runtime_state.active_transaction.replace(true) {
                return Err(Error::new("nested_transaction", "transaction already active"));
            }
            Ok(Self { runtime_state })
        }

        pub fn bind(&self, state: Rc<TransactionState>) {
            *self.runtime_state.transaction_state.borrow_mut() = Some(state);
        }
    }

    impl Drop for TransactionLease {
        fn drop(&mut self) {
            *self.runtime_state.transaction_state.borrow_mut() = None;
            self.runtime_state.active_transaction.set(false);
        }
    }

    impl Store {
        pub async fn open(url: String) -> Result<Self, Error> {
            Self::open_with_pool(url, 1).await
        }

        pub async fn open_with_pool(url: String, pool: u32) -> Result<Self, Error> {
            let mut options = ConnectOptions::new(url);
            options.max_connections(pool).min_connections(1)
                .connect_timeout(Duration::from_secs(3));
            let db = Database::connect(options).await
                .map_err(|error| Error::new("open", error.to_string()))?;
            Ok(Self { db, runtime_state: Rc::new(RuntimeState {
                active_transaction: Cell::new(false),
                transaction_state: RefCell::new(None),
            }) })
        }

        pub async fn close(self) -> Result<(), Error> {
            self.db.close().await.map_err(Error::backend)
        }

        pub async fn begin(&self) -> Result<DatabaseTransaction, Error> {
            self.db.begin().await.map_err(Error::backend)
        }

        pub async fn install_schema(&self, statements: &[&str]) -> Outcome<()> {
            let connection = Connection::Pool(&self.db, self.runtime_state.clone());
            if let Err(error) = connection.validate() {
                return Outcome::failure(error);
            }
            let transaction = match self.db.begin().await {
                Ok(transaction) => transaction,
                Err(error) => return Outcome::failure(Error::backend(error)),
            };
            for statement in statements {
                if let Err(error) = transaction.execute_unprepared(statement).await {
                    let failure = Error::backend(error);
                    if let Err(rollback_error) = transaction.rollback().await {
                        return Outcome::failure(Error::backend(rollback_error));
                    }
                    return Outcome::failure(failure);
                }
            }
            match transaction.commit().await {
                Ok(()) => Outcome::success(()),
                Err(error) => Outcome::failure(Error::backend(error)),
            }
        }
    }

    pub struct Transaction<'a> {
        pub db: &'a DatabaseTransaction,
        pub state: Rc<TransactionState>,
    }

    impl Transaction<'_> {
        pub fn request_rollback(&self, reason: String) {
            self.state.rollback_only.set(true);
            *self.state.reason.borrow_mut() = Some(reason);
        }
    }

    pub struct TransactionState {
        pub rollback_only: Cell<bool>,
        pub reason: RefCell<Option<String>>,
    }

    impl TransactionState {
        pub fn new() -> Self {
            Self { rollback_only: Cell::new(false), reason: RefCell::new(None) }
        }
    }

    #[derive(Clone)]
    pub enum Connection<'a> {
        Pool(&'a DatabaseConnection, Rc<RuntimeState>),
        Transaction(&'a DatabaseTransaction, Rc<TransactionState>),
    }

    pub async fn install_schema(connection: &Connection<'_>, statements: &[&str]) -> Outcome<()> {
        match connection.pool_parts() {
            Ok((db, runtime_state)) => Store { db: db.clone(), runtime_state }.install_schema(statements).await,
            Err(error) => Outcome::failure(error),
        }
    }

    pub async fn begin(db: &DatabaseConnection) -> Result<DatabaseTransaction, Error> {
        db.begin().await.map_err(Error::backend)
    }
    pub async fn commit(tx: DatabaseTransaction) -> Result<(), Error> {
        tx.commit().await.map_err(Error::backend)
    }
    pub async fn rollback(tx: DatabaseTransaction) -> Result<(), Error> {
        tx.rollback().await.map_err(Error::backend)
    }

    impl<'a> Connection<'a> {
        pub fn pool_parts(&self) -> Result<(&'a DatabaseConnection, Rc<RuntimeState>), Error> {
            self.validate()?;
            match self {
                Self::Pool(db, state) => Ok((db, state.clone())),
                _ => Err(Error::new("nested_transaction", "transaction already active")),
            }
        }

        pub fn check_context(&self, current: &Self) -> Result<(), Error> {
            self.validate()?;
            let same = match (self, current) {
                (Self::Pool(_, a), Self::Pool(_, b)) => Rc::ptr_eq(a, b),
                (Self::Transaction(_, a), Self::Transaction(_, b)) => Rc::ptr_eq(a, b),
                _ => false,
            };
            if same { Ok(()) } else { Err(Error::new("connection_context", "record or relation belongs to a different database scope")) }
        }

        pub fn validate(&self) -> Result<(), Error> {
            match self {
                Self::Pool(_, runtime) if runtime.active_transaction.get() => {
                    if let Some(state) = runtime.transaction_state.borrow().as_ref() {
                        state.rollback_only.set(true);
                    }
                    Err(Error::new("pool_escape", "pool-bound operation awaited inside a transaction"))
                },
                Self::Transaction(_, state) if state.rollback_only.get() => Err(Error::new(
                    "rollback_only", "transaction already marked for rollback")),
                _ => Ok(()),
            }
        }

        pub fn complete<T: Clone>(&self, result: Result<T, Error>) -> Outcome<T> {
            match result {
                Ok(value) => Outcome::found(value),
                Err(error) => {
                    if let Self::Transaction(_, state) = self {
                        state.rollback_only.set(true);
                    }
                    Outcome::failure(error)
                }
            }
        }

        pub fn optional<T: Clone>(&self, result: Result<Option<T>, Error>) -> Outcome<T> {
            match result {
                Ok(Some(value)) => Outcome::found(value),
                Ok(None) => Outcome::missing(),
                Err(error) => self.complete(Err(error)),
            }
        }
    }

    // CONFIGURATION

    // GENERATED TABLE MODULES FOLLOW
}
