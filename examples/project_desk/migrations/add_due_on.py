#!/usr/bin/env python3
"""One-time migration for the pre-due-date Project Desk example. Close the app first."""
import argparse
import datetime
import pathlib
import sqlite3


def migrate(path):
    path = pathlib.Path(path).resolve(strict=True)
    with sqlite3.connect(path, timeout=5) as connection:
        columns = [row[1] for row in connection.execute('PRAGMA table_info(tasks)')]
        expected = ['id', 'project_id', 'title', 'notes', 'status', 'priority']
        if columns == expected + ['due_on']:
            print('Already migrated:', path)
            return
        if columns != expected:
            raise ValueError('Unexpected tasks schema; migration stopped without changes')
        before = list(connection.execute('SELECT * FROM tasks ORDER BY id'))
        projects = list(connection.execute('SELECT * FROM projects ORDER BY id'))
        stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
        backup = path.with_name(path.name + '.before-due-on-' + stamp + '.bak')
        with backup.open('xb'):
            pass
        with sqlite3.connect(backup) as saved:
            connection.backup(saved)
            if list(saved.execute('SELECT * FROM tasks ORDER BY id')) != before:
                raise RuntimeError('Database changed during backup; close app and retry')
        connection.execute('BEGIN IMMEDIATE')
        try:
            if list(connection.execute('SELECT * FROM tasks ORDER BY id')) != before:
                raise RuntimeError('Database changed after backup; close app and retry')
            if list(connection.execute('SELECT * FROM projects ORDER BY id')) != projects:
                raise RuntimeError('Projects changed after backup; close app and retry')
            connection.execute("ALTER TABLE tasks ADD COLUMN due_on TEXT NOT NULL DEFAULT ''")
            rows = list(connection.execute('SELECT * FROM tasks ORDER BY id'))
            if [row[:-1] for row in rows] != before or any(row[-1] != '' for row in rows):
                raise RuntimeError('Existing task values changed')
            if connection.execute('PRAGMA integrity_check').fetchone() != ('ok',):
                raise RuntimeError('Database integrity check failed')
            connection.commit()
        except BaseException:
            connection.rollback()
            raise
        print('Migrated:', path)
        print('Backup:', backup)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('database')
    migrate(parser.parse_args().database)
