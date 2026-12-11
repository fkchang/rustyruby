"""Initialize from generated schema DDL; inspect or populate isolated test files."""
import json
import pathlib
import sqlite3
import sys

command, filename, *args = sys.argv[1:]
path = pathlib.Path(filename).resolve()
if command == "init":
    with path.open("xb"):
        pass
    with sqlite3.connect(path) as db:
        db.execute("PRAGMA foreign_keys=ON")
        db.executescript(pathlib.Path(args[0]).read_text())
elif command == "sql":
    with sqlite3.connect(path) as db:
        db.execute("PRAGMA foreign_keys=ON")
        db.executescript(args[0])
elif command == "read":
    table = args[0]
    if not table.replace("_", "").isalnum():
        raise SystemExit("invalid table name")
    with sqlite3.connect(path.as_uri() + "?mode=ro", uri=True) as db:
        print(json.dumps(db.execute(f'SELECT * FROM "{table}" ORDER BY id').fetchall()))
else:
    raise SystemExit("expected init, sql or read")
