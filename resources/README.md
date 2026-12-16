# RustyRuby Resources

One application declaration generates a Ratcn terminal app, a GPUI desktop
app for macOS and a Topcoat web app. The preview supports a single SQLite
table with required text and nonnegative integer fields. The generator is
Ruby tooling. The three applications compile to native Rust.

Install the preview gems together from the tested local release directory
as described in the [release guide](../docs/release-checks.md). Then run
these commands from a new working directory.

```sh
rustyrb-resource new crew --example crew
cd crew
rustyrb-resource generate
```

For a task tracker, substitute `rustyrb-resource new tasks --example projects`
and `cd tasks`. Keep the generated code separate from your application
declaration. After a change use `rustyrb-resource generate --out next`
to build a fresh tree. The generator refuses to overwrite existing output.
Load only trusted declarations. Generation executes Ruby code.

## Share one database

From the new project, choose an unused absolute database path. Install
the native dependencies and seed the database once from the TUI.

```sh
DB="$PWD/app.sqlite"
(cd generated/tui && bundle install && bundle exec rustyrb run app.rb -- --database "$DB" --init-db)
```

Quit the TUI before continuing in the same terminal. To reopen it omit
`--init-db`. Launch the other views against the same file.

```sh
(cd generated/web && rustyrb-topcoat run app.rb --database "$DB")
# On macOS with Rust 1.100.1 installed
(cd generated/desktop && bundle install && bundle exec rustyrb run app.rb -- --database "$DB")
```

Use `bundle install --local` in place of `bundle install` for unpublished
gems already installed locally. The generated terminal app includes a
framework-provided path gem for SQLite. You do not have to implement
the storage binding. If you change stored fields, migrate existing data
separately. Regeneration never rewrites your SQLite file.
