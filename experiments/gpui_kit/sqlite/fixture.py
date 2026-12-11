"""Create an isolated demo database, or read it through independent SQLite."""
import json
import pathlib
import sqlite3
import sys

command, filename = sys.argv[1:]
path = pathlib.Path(filename).resolve()
if command == "init":
    # Exclusive creation protects an existing database from fixture setup.
    with path.open("xb"):
        pass
    with sqlite3.connect(path) as db:
        db.executescript("""
            CREATE TABLE profiles (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              email TEXT NOT NULL UNIQUE,
              notifications BOOLEAN NOT NULL
            );
            INSERT INTO profiles VALUES (1, 'Forrest Work', 'work@example.test', 1);
            INSERT INTO profiles VALUES (2, 'Forrest Personal', 'personal@example.test', 0);
            CREATE TABLE profile_updates (record_id INTEGER NOT NULL);
            CREATE TRIGGER audit_profile_update AFTER UPDATE ON profiles BEGIN
              INSERT INTO profile_updates VALUES (NEW.id);
            END;
        """)
elif command in ("read", "audit"):
    with sqlite3.connect(path.as_uri() + "?mode=ro", uri=True) as db:
        query = "SELECT id, name, email, notifications FROM profiles ORDER BY id" if command == "read" else "SELECT record_id FROM profile_updates ORDER BY rowid"
        print(json.dumps(db.execute(query).fetchall()))
else:
    raise SystemExit("expected init, read or audit")
