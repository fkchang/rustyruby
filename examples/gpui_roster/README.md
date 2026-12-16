# Crew Roster

Crew Roster uses GPUI Kit's DataTable for sorting and selecting saved crew
members. Install `rustyruby`, `rustyruby-seaorm`, and `rustyruby-gpui` from the
same checkout and use Ruby 3.4 or newer. Run from this directory.

```sh
bundle install --local
bundle exec rustyrb app.rb
```

On the first run, choose **Import crew members CSV**, select
`sample_crew.csv`, and confirm the review. The file adds Ada, Grace, and Matz,
in that order, to a fresh database. Importing the file again adds another
set of records.

Click a table header's sort button to sort by that column. With table focus,
Alt-1 through Alt-3 (Option on macOS) cycles Name, Role, or Hours through
descending, ascending, and ID order. Hours sort numerically.

Use Up and Down to select a row. Press Enter, double-click the row, or
choose **Open selected** to edit the crew member. Save stores changes and
Revert reloads the last saved values. Closing the editor returns focus to
the selected row if it still matches the search. Closing a dirty editor
offers Save, Discard, or Cancel.


## Open a shared roster

The Ratcn Crew Roster and this example use the same SQLite schema.
To open a database created by either app, pass its absolute path.

```sh
bundle exec rustyrb run app.rb -- --database "/tmp/shared crew.sqlite"
```

The [Ratcn Crew Roster](../ratcn_roster) documents its create-only seed
command. A database seeded there is ready to open here.
