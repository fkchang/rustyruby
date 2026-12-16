mod crew_roster {
    use rusqlite::{params_from_iter, types::Value, Connection, OpenFlags};
    use std::{
        cell::Cell,
        ffi::OsString,
        path::{Path, PathBuf},
        time::Duration,
    };

    const SCHEMA: &[&str] = &[/* SCHEMA */];
    const EXPECTED: &[(&str, &str, bool, bool, i64)] = &[/* EXPECTED */];
    const TABLE: &str = "/* TABLE */";
    const RECORD: &str = "/* RECORD */";
    const RECORD_CAPITALIZED: &str = "/* RECORD_CAPITALIZED */";
    const COLLECTION: &str = "/* COLLECTION */";
    const INSERT: &str = "/* INSERT */";
    const SELECT: &str = "/* SELECT */";
    const UPDATE: &str = "/* UPDATE */";
    const DELETE: &str = "/* DELETE */";

    fn sample() -> Vec<Vec<Value>> {
        vec![/* SAMPLE */]
    }

    /* RULES */

    pub struct Member {
        pub id: i64,
        values: Vec<Value>,
    }

    impl Member {
        pub fn string(&self, index: usize) -> String {
            let Value::Text(value) = &self.values[index] else {
                unreachable!("validated text field")
            };
            value.clone()
        }

        pub fn integer(&self, index: usize) -> i64 {
            let Value::Integer(value) = self.values[index] else {
                unreachable!("validated integer field")
            };
            value
        }
    }

    pub struct Store {
        database: Option<Connection>,
        next_memory_id: Cell<i64>,
        pub members: Vec<Member>,
    }

    fn options(
        mut args: impl Iterator<Item = OsString>,
    ) -> Result<(Option<PathBuf>, bool), String> {
        let mut path = None;
        let mut initialize = false;
        while let Some(arg) = args.next() {
            if arg == "--database" && path.is_none() {
                let value = args
                    .next()
                    .filter(|value| {
                        !value.is_empty() && value != "--init-db" && value != "--database"
                    })
                    .ok_or("--database requires a filename")?;
                path = Some(PathBuf::from(value));
            } else if arg == "--init-db" && !initialize {
                initialize = true;
            } else {
                return Err(format!("Usage: {COLLECTION} [--database PATH [--init-db]]"));
            }
        }
        if initialize && path.is_none() {
            return Err("--init-db requires --database PATH".into());
        }
        Ok((path, initialize))
    }

    pub fn launch() -> Result<Option<Store>, String> {
        let (path, initialize) = options(std::env::args_os().skip(1))?;
        let Some(path) = path else {
            let members = sample()
                .into_iter()
                .enumerate()
                .map(|(index, values)| Member {
                    id: (index + 1) as i64,
                    values,
                })
                .collect::<Vec<_>>();
            return Ok(Some(Store {
                database: None,
                next_memory_id: Cell::new(members.len() as i64 + 1),
                members,
            }));
        };

        if initialize {
            initialize_new(&path)?;
            println!("Database seeded: {}", path.display());
            return Ok(None);
        }
        let reader = Connection::open_with_flags(&path, OpenFlags::SQLITE_OPEN_READ_ONLY).map_err(
            |error| {
                format!(
                    "Could not open existing database {}: {error}",
                    path.display()
                )
            },
        )?;
        validate_schema(&reader).map_err(|error| {
            format!(
                "Incompatible {COLLECTION} database {}: {error}",
                path.display()
            )
        })?;
        let members = read_members(&reader)
            .map_err(|error| format!("Could not read {COLLECTION}: {error}"))?;
        for member in &members {
            let valid =
                member.values.iter().zip(&EXPECTED[1..]).all(
                    |(value, (_, kind, ..))| match value {
                        Value::Text(text) => *kind == "TEXT" && !text.chars().any(char::is_control),
                        Value::Integer(_) => *kind == "INTEGER",
                        _ => false,
                    },
                );
            if !valid {
                return Err("Roster values must match the schema and use single-line text".into());
            }
        }
        drop(reader);
        let database = Connection::open_with_flags(&path, OpenFlags::SQLITE_OPEN_READ_WRITE)
            .map_err(|error| {
                format!(
                    "Could not open writable database {}: {error}",
                    path.display()
                )
            })?;
        database
            .busy_timeout(Duration::from_millis(500))
            .map_err(|error| error.to_string())?;
        validate_schema(&database).map_err(|error| {
            format!(
                "Incompatible {COLLECTION} database {}: {error}",
                path.display()
            )
        })?;
        Ok(Some(Store {
            database: Some(database),
            next_memory_id: Cell::new(1),
            members,
        }))
    }

    fn initialize_new(path: &Path) -> Result<(), String> {
        let parent = path
            .parent()
            .filter(|parent| !parent.as_os_str().is_empty())
            .unwrap_or(Path::new("."));
        let temporary =
            tempfile::NamedTempFile::new_in(parent).map_err(|error| error.to_string())?;
        {
            let mut database =
                Connection::open_with_flags(temporary.path(), OpenFlags::SQLITE_OPEN_READ_WRITE)
                    .map_err(|error| error.to_string())?;
            let tx = database.transaction().map_err(|error| error.to_string())?;
            for ddl in SCHEMA {
                tx.execute(ddl, []).map_err(|error| error.to_string())?;
            }
            for values in sample() {
                tx.execute(INSERT, params_from_iter(values))
                    .map_err(|error| error.to_string())?;
            }
            tx.commit().map_err(|error| error.to_string())?;
        }
        temporary.persist_noclobber(path).map_err(|error| {
            format!(
                "Could not initialize new database {}: {}",
                path.display(),
                error.error
            )
        })?;
        Ok(())
    }

    fn validate_schema(database: &Connection) -> Result<(), String> {
        let kind = database
            .query_row(
                "SELECT type FROM sqlite_schema WHERE name = ?1",
                [TABLE],
                |row| row.get::<_, String>(0),
            )
            .map_err(|error| error.to_string())?;
        if kind != "table" {
            return Err(format!("{TABLE} must be a table"));
        }
        let mut statement = database
            .prepare("SELECT * FROM pragma_table_xinfo(?1)")
            .map_err(|error| error.to_string())?;
        let found: Vec<(String, String, bool, bool, i64)> = statement
            .query_map([TABLE], |row| {
                Ok((
                    row.get(1)?,
                    row.get(2)?,
                    row.get(3)?,
                    row.get(5)?,
                    row.get(6)?,
                ))
            })
            .and_then(|rows| rows.collect())
            .map_err(|error| error.to_string())?;
        if found.len() != EXPECTED.len()
            || !found.iter().all(|(name, kind, required, key, hidden)| {
                EXPECTED.contains(&(name.as_str(), kind.as_str(), *required, *key, *hidden))
            })
        {
            return Err(format!("{TABLE} columns do not match the shared schema"));
        }
        Ok(())
    }

    fn read_members(database: &Connection) -> rusqlite::Result<Vec<Member>> {
        let mut statement = database.prepare(SELECT)?;
        let rows = statement.query_map([], |row| {
            Ok(Member {
                id: row.get(0)?,
                values: (1..EXPECTED.len())
                    .map(|index| row.get(index))
                    .collect::<rusqlite::Result<_>>()?,
            })
        })?;
        rows.collect()
    }

    impl Store {
        pub fn create(&self, values: Vec<Value>) -> Result<i64, String> {
            validate_values(&values)?;
            let Some(database) = &self.database else {
                let id = self.next_memory_id.get();
                self.next_memory_id.set(
                    id.checked_add(1)
                        .ok_or_else(|| format!("Cannot allocate another {RECORD} ID"))?,
                );
                return Ok(id);
            };
            let changed = database
                .execute(INSERT, params_from_iter(values))
                .map_err(|error| format!("Could not create {RECORD}: {error}"))?;
            if changed != 1 {
                return Err(format!("Could not create {RECORD}"));
            }
            Ok(database.last_insert_rowid())
        }

        pub fn delete(&self, id: &str, before: Vec<Value>) -> Result<(), String> {
            let Some(database) = &self.database else {
                return Ok(());
            };
            let id: i64 = id.parse().map_err(|_| format!("Invalid {RECORD} ID"))?;
            let values = [Value::Integer(id)].into_iter().chain(before);
            let changed = database
                .execute(DELETE, params_from_iter(values))
                .map_err(|error| format!("Could not delete {RECORD}: {error}"))?;
            if changed != 1 {
                return Err(
                    format!("{RECORD_CAPITALIZED} changed or was removed. Reopen the {COLLECTION} to reload."),
                );
            }
            Ok(())
        }

        pub fn save(&self, id: &str, before: Vec<Value>, after: Vec<Value>) -> Result<(), String> {
            validate_values(&after)?;
            let Some(database) = &self.database else {
                return Ok(());
            };
            let id: i64 = id.parse().map_err(|_| format!("Invalid {RECORD} ID"))?;
            let values = after.into_iter().chain([Value::Integer(id)]).chain(before);
            let changed = database
                .execute(UPDATE, params_from_iter(values))
                .map_err(|error| format!("Could not save {RECORD}: {error}"))?;
            if changed != 1 {
                return Err(
                    format!("{RECORD_CAPITALIZED} changed or was removed. Reopen the {COLLECTION} to reload."),
                );
            }
            Ok(())
        }
    }
}
