# Release checks

If you have the preview archives, follow the [local install guide](preview-install.md).

Run the release check with Ruby 3.4, Rust, and a C compiler for the Ruby
dependency extensions.

```sh
ruby script/release_check.rb --offline --output /tmp/rustyruby-prerelease
```

The check builds the ten release gems at `0.1.0.pre.3` from the Git index in a
temporary directory. Stage any edits you intend to test. It installs the
archives and their dependencies into a fresh gem directory, then exercises
`rustyrb --version`, `doctor`, `setup --no-repl`, standalone and multi-file
examples, and both Ruby and Rust-backed native specs outside the checkout. The
compiler check generates a local Ruby extension and verifies its PR preview. The
full check installs the terminal learning package in isolation, then builds the Learn TUI for Examples and University and reads
their catalogs through the compiled core. It verifies single-target generation without the full collection, installs Nobu and generates Crew Roster and Project
Manager from the installed resource gem, resolves local Gemfiles and emits
Rust for all six targets. Launching the generated apps remains a separate check.

The gem install always uses local archives. The script searches the RubyGems
caches for `io-console`, `reline`, `csv`, and `prism`. You can also fetch the
dependencies into a directory of your choice and pass it as `--gem-cache DIR`.

```sh
cache=$(mktemp -d)
(
  cd "$cache"
  gem fetch --platform ruby --version 0.8.2 io-console
  gem fetch --platform ruby --version 0.6.3 reline
  gem fetch --platform ruby --version 1.9.0 prism
  gem fetch --platform ruby --version 3.3.5 csv
)
ruby script/release_check.rb --gem-cache "$cache"
```

`--offline` additionally requires cached Cargo dependencies. Run once without
it to populate the Cargo cache. `--core-only` checks the compiler gem and skips
the nine companion gems and Learn builds. By default the script removes the
temporary source, gems, and native artifacts. Supply `--output DIR` with a new
directory to keep the tested release archives. Set `RUSTYRUBY_RELEASE_VERSION`
to check a different coordinated version.

GitHub Actions runs the full check on macOS and Linux with Ruby 3.4. The
workflow downloads dependencies and exercises the installed gems.
