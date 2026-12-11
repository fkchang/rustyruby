import sys
sys.dont_write_bytecode = True
import importlib.util
import pathlib
import sqlite3
import tempfile

source = pathlib.Path(__file__).resolve().parents[1] / 'examples/project_desk/migrations/add_due_on.py'
spec = importlib.util.spec_from_file_location('migration', source)
migration = importlib.util.module_from_spec(spec)
spec.loader.exec_module(migration)
with tempfile.TemporaryDirectory() as directory:
    path = pathlib.Path(directory) / 'legacy.sqlite'
    with sqlite3.connect(path) as db:
        db.executescript("CREATE TABLE projects(id INTEGER PRIMARY KEY, name TEXT, description TEXT); CREATE TABLE tasks(id INTEGER PRIMARY KEY, project_id INTEGER, title TEXT, notes TEXT, status TEXT, priority INTEGER); INSERT INTO projects VALUES (1,'Keep','Description'); INSERT INTO tasks VALUES (1,1,'Keep','Notes','Planned',2);")
    migration.migrate(path)
    migration.migrate(path)
    backups = list(path.parent.glob('*.bak'))
    assert len(backups) == 1
    with sqlite3.connect(path) as db, sqlite3.connect(backups[0]) as old:
        assert db.execute('SELECT * FROM tasks').fetchall() == [(1, 1, 'Keep', 'Notes', 'Planned', 2, '')]
        assert old.execute('SELECT * FROM tasks').fetchall() == [(1, 1, 'Keep', 'Notes', 'Planned', 2)]
        assert db.execute('SELECT * FROM projects').fetchall() == old.execute('SELECT * FROM projects').fetchall()
    unknown = path.parent / 'unknown.sqlite'
    with sqlite3.connect(unknown) as db:
        db.execute('CREATE TABLE tasks(unexpected TEXT)')
    try:
        migration.migrate(unknown)
    except ValueError:
        pass
    else:
        raise AssertionError('Unexpected schema was accepted')
print('Migration preserves original values and backup, repeats safely, rejects unknown schema.')
