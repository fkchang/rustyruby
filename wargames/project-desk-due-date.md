# Project Desk additive due-date migration

Scope: the existing `target/project_desk/demo.sqlite` used by the running demo.
No other app database is in scope. The new example includes an explicit migration
helper; ordinary startup does not migrate existing databases.

1. Inspect the running app and its database argument. Quit with the normal menu.
   If a dirty-editor prompt appears, preserve edits with Save; on validation or
   database failure, stop migration and report it. Never kill the app to bypass it.
2. Inspect the tasks schema. Expected original columns: id, project_id, title,
   notes, status, priority. If due_on already exists, no-op. Any other shape aborts.
3. Use SQLite's backup API to create a new timestamped adjacent backup. Verify
   the backup's task rows match the source. Backup errors stop before any DDL.
4. Acquire an immediate transaction; recheck tasks and projects against the
   pre-backup snapshot. A concurrent change aborts without DDL; close the writer
   and retry. Add `due_on TEXT NOT NULL DEFAULT ''`.
5. Verify all original task columns/values and empty new dates, plus SQLite
   integrity. Any failure rolls back. Commit only after checks pass.
6. Launch the new app against the same database. Verify rows and date editing.
   If the app fails to launch, keep the backup and report the error. Do not restore
   over the database automatically: an additive column remains compatible with
   the old app, and restoring could discard subsequent edits.

## Acceptance

- Clean app shutdown observed before applying.
- A distinct consistent backup exists.
- Existing tasks and projects retain their values.
- Existing tasks have an empty due date.
- A repeat invocation is a no-op.
- New app can read the same database and show the DatePicker.

## Execution receipt

Completed December 10, 2026 (America/Los_Angeles). The original app showed no
unsaved changes and exited through Cmd-Q. Migration and repeat no-op passed.
Backup: `target/project_desk/demo.sqlite.before-due-on-20261211T020456306788Z.bak`
(the filename uses UTC). Native tests and the live calendar/picker check passed;
the main updated app remains open. The temporary SDK verification app was quit.
