# Dinner at Nobu

The crew is in Vegas. Choose the chef’s menu or order à la carte.
The idea comes from David Heinemeier Hansson’s
[The menu is omakase](https://rubyonrails.org/doctrine#omakase) in the Rails Doctrine.

The picker is written in CRuby so it can run before Rust is installed.
With the compiler gem installed, run `rustyrb setup` in a terminal.
Use arrows or j/k, Space to toggle individual choices and Enter to review.
Press q or Escape to cancel. Setup adds packages and leaves existing ones in place.

| Menu | Profile | What you get |
| --- | --- | --- |
| Apprentice (default) | learn | Terminal Examples and University, plus the desktop browser on macOS |
| Nobu | nobu | All nine RustyRuby gems together via the tenth gem, rustyruby-nobu |
| Specialist | minimal | Compiler, tests and REPL |
| À la carte | --with | Only the named add-ons and their dependencies |

All profiles include the compiler and native tests. Use `--no-repl` to skip
Evcxr. With no profile, `--no-repl`, `--yes` and noninteractive setup retain
the previous toolchain-only behavior. `--dry-run` previews package selection
without changing anything. Use `--yes` with an explicit selection for CI.

```sh
rustyrb setup --profile learn --dry-run
rustyrb setup --profile nobu --yes
rustyrb setup --with ratcn,seaorm --no-repl
rustyrb setup --with resources,topcoat --no-repl
```

The preview uses coordinated gem versions. Follow the [local installation
guide](preview-install.md) to install the compiler first. Add `--local` from
the directory of preview gems when installing unpublished add-ons.
Once published, `gem install rustyruby-nobu --pre` installs the full
prerelease collection. Run setup afterwards to verify the native tools.

## À la carte

- `learn` installs the terminal browser with `ratatui` and `process-stream`.
  Add `gpui` to run the desktop browser on macOS with Rust 1.100.1.
- `ratcn` provides higher-level terminal controls. `ratatui` provides lower-level widgets.
- `gpui` provides desktop components. Database-backed editors also need
  `seaorm` in their Gemfile. The desktop browser runs without the database gem.
- `topcoat` provides web development.
- `resources` generates apps without installing their runtimes. Choose
  `ratcn,seaorm` for SQLite terminal apps, `gpui,seaorm` for desktop
  editors or `topcoat` for web apps.
- `process-stream` streams POSIX subprocess output.

Nobu includes all these packages, even on hosts where specific interfaces
cannot run. Native interfaces build on first use. Mobile remains a separate experiment.
