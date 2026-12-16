mod crew_roster {
    use rusqlite::{params, Connection, OpenFlags};
    use std::{
        ffi::OsString,
        path::{Path, PathBuf},
        time::Duration,
    };

    const SCHEMA: &[&str] = &[/* SCHEMA */];
    const SAMPLE: &[(&str, &str, i64)] = &[/* SAMPLE */];
    const USAGE: &str = "Usage: roster [--database PATH [--init-db]]";

    pub struct Member {
        pub id: i64,
        pub name: String,
        pub role: String,
        pub hours: i64,
    }

    pub struct Store {
        database: Option<Connection>,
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
                return Err(USAGE.into());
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
            let members = SAMPLE
                .iter()
                .enumerate()
                .map(|(index, &(name, role, hours))| Member {
                    id: (index + 1) as i64,
                    name: name.into(),
                    role: role.into(),
                    hours,
                })
                .collect();
            return Ok(Some(Store {
                database: None,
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
        validate_schema(&reader)
            .map_err(|error| format!("Incompatible roster database {}: {error}", path.display()))?;
        let members =
            read_members(&reader).map_err(|error| format!("Could not read roster: {error}"))?;
        if members.iter().any(|member| {
            member.name.chars().any(char::is_control) || member.role.chars().any(char::is_control)
        }) {
            return Err("Roster names and roles must be single-line text".into());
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
        validate_schema(&database)
            .map_err(|error| format!("Incompatible roster database {}: {error}", path.display()))?;
        Ok(Some(Store {
            database: Some(database),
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
            for &(name, role, hours) in SAMPLE {
                tx.execute(
                    "INSERT INTO crew_members (name, role, hours) VALUES (?1, ?2, ?3)",
                    params![name, role, hours],
                )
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
                "SELECT type FROM sqlite_schema WHERE name = 'crew_members'",
                [],
                |row| row.get::<_, String>(0),
            )
            .map_err(|error| error.to_string())?;
        if kind != "table" {
            return Err("crew_members must be a table".into());
        }
        let mut statement = database
            .prepare("PRAGMA table_xinfo('crew_members')")
            .map_err(|error| error.to_string())?;
        let found: Vec<(String, String, bool, bool, i64)> = statement
            .query_map([], |row| {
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
        let expected = [
            ("id", "INTEGER", false, true, 0),
            ("name", "TEXT", true, false, 0),
            ("role", "TEXT", true, false, 0),
            ("hours", "INTEGER", true, false, 0),
        ];
        if !found
            .iter()
            .map(|(name, kind, required, key, hidden)| {
                (name.as_str(), kind.as_str(), *required, *key, *hidden)
            })
            .eq(expected)
        {
            return Err("crew_members columns do not match the shared schema".into());
        }
        Ok(())
    }

    fn read_members(database: &Connection) -> rusqlite::Result<Vec<Member>> {
        let mut statement =
            database.prepare("SELECT id, name, role, hours FROM crew_members ORDER BY id")?;
        let rows = statement.query_map([], |row| {
            Ok(Member {
                id: row.get(0)?,
                name: row.get(1)?,
                role: row.get(2)?,
                hours: row.get(3)?,
            })
        })?;
        rows.collect()
    }

    impl Store {
        pub fn save(
            &self,
            id: &str,
            before: (&str, &str, i64),
            after: (&str, &str, i64),
        ) -> Result<(), String> {
            let Some(database) = &self.database else {
                return Ok(());
            };
            let id: i64 = id
                .parse()
                .map_err(|_| String::from("Invalid crew member ID"))?;
            let changed = database.execute(
                "UPDATE crew_members SET name = ?1, role = ?2, hours = ?3
                 WHERE id = ?4 AND name COLLATE BINARY = ?5 AND role COLLATE BINARY = ?6 AND hours = ?7",
                params![after.0, after.1, after.2, id, before.0, before.1, before.2],
            ).map_err(|error| format!("Could not save crew member: {error}"))?;
            if changed != 1 {
                return Err(
                    "Crew member changed or was removed. Reopen the roster to reload.".into(),
                );
            }
            Ok(())
        }
    }
}
