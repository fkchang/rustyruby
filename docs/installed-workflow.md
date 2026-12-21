# Installing and using the rustyruby gem

The `rustyruby` gem installs the `rustyrb` command. The old `ruby2rust` command
remains an alias using the same implementation and flags. From a checkout, use
`bin/rustyrb`. Integration gems and imports use `rustyruby-*` and `rustyruby/...`;
binding code uses the `RustyRuby` namespace and `rustyruby.features` metadata.

Toolchain preferences and REPL history now live under `rustyruby` in the XDG
config/state directories. If a new file does not yet exist, the old `ruby2rust`
file is read. New writes use the new location and leave the old file intact.
`RUSTYRB_EVCXR` selects an explicit REPL backend; `RUSTYRUBY_EVCXR` and the legacy
`RUBY2RUST_EVCXR` are also accepted, in that order.


The current gem can be built and installed locally. A clean-install verification
exercises standalone programs, RustyRuby's native spec DSL, a hand-written Rust crate, and LLDB
outside the source checkout. This does not mean that the gem has been published
to RubyGems or that arbitrary Ruby programs are supported.

## Requirements and installation

- Ruby 3.4 or newer for compilation and the CLI.
- On macOS, Apple's Command Line Tools for the native compiler/linker. If they
  are missing, run `xcode-select --install` and complete the system prompt.
- Rust 1.92.0 or newer for native programs; Cargo for Rust crate dependencies.
- The REPL requires Rust 1.98+, matching Rust sources, and Evcxr 0.23.x; setup
  offers to install these on macOS and Linux.
- LLDB with Python scripting for the optional source-debugging adapter.
- The ordinary Minitest gem only if you also run specs directly under CRuby.

For University and the examples browser, follow the
[GitHub quick start](../README.md#try-rustyruby-from-github). The checkout
includes the learning packages. Installing the compiler gem alone does
not install them.

To install the compiler and REPL from source with Ruby 3.4 or newer,
run the following commands. Skip the first two if you're already in the
checkout. RubyGems can fetch missing dependencies such as Reline.

```sh
git clone https://github.com/fkchang/rustyruby.git
cd rustyruby
ruby -v
gem build rustyruby.gemspec --output rustyruby-0.0.1.gem
gem install ./rustyruby-0.0.1.gem --no-document
rustyrb setup
```

If `rustyrb` is not found after installation, check that `ruby`, `gem`, and
the gem executable directory belong to the same Ruby installation:

```sh
command -v ruby
command -v gem
ruby -rrubygems -e 'puts Gem.bindir'
```

Add that printed directory to your shell's PATH, or select the Ruby installation
used for `gem install`, then run `rustyrb setup` again. On Linux, the OS C
compiler and linker must also be installed; Linux setup has not yet been
validated end to end. Windows REPL setup is unsupported.

After setup reports `Ready: compile, run, and test with rustyrb.`, try the
experimental prompt:

```text
$ rustyrb repl
6 * 7
=> 42
[1, 2, 3].sum
=> 6
"ruby".upcase
=> "RUBY"
\quit
```

The first REPL startup may take longer while Rust prepares its backend. If a
line is rejected, see the [REPL guide](../experiments/repl/README.md) and
[Differences from Ruby](differences-from-ruby.md) for the supported subset.

To make a standalone executable in the same checkout:

```sh
printf 'puts "hello"\n' > hello.rb
rustyrb build hello.rb
./hello
```

The build prints the executable path, then `./hello` prints `hello`. The binary
runs without Ruby. The first native build may take longer than a cached build;
`rustyrb build --force hello.rb` replaces it after an edit.

## First native spec

The same installed `rustyrb` command runs RustyRuby's spec-style DSL on Rust's
native test harness. Create a spec with no runtime Minitest dependency:

```sh
mkdir -p test
cat > test/first_spec.rb <<'RUBY'
describe "Addition" do
  it "adds two numbers" do
    _(2 + 3).must_equal 5
  end
end
RUBY
rustyrb test test/first_spec.rb
```

The default documentation reporter shows:

```text
Addition
  adds two numbers

1 example, 0 failures
```

Changing `must_equal 5` to `must_equal 6` makes the command exit nonzero; the
failure names the Ruby file and line. `rustyrb test` also supports a bounded
Minitest-compatible syntax, including `assert_equal`, `assert`, `refute`, and
class-based `test_*` methods. Install the Minitest gem only if you also want to
run compatible specs directly under CRuby. Hooks, mocks, `let`, and `subject`
are outside the native subset; see the [spec workflow](../experiments/spec_workflow/README.md).

### Test your Rust, too

The same spec syntax can call a hand-written Rust crate through an explicit
typed binding. RustyRuby compiles the spec to Rust's native test harness while
the production crate stays Rust. The [hand-written Rust example](../experiments/spec_workflow/README.md#test-hand-written-rust)
shows the binding and test command. It does not automatically import arbitrary
crates.

## First-run setup and diagnostics

Gem installation prints the next step, `rustyrb setup`, without downloading
Rust or changing machine configuration during `gem install` itself.

`rustyrb setup` reuses a working Rust/Cargo installation, including the usual
Cargo bin directory when it is not on PATH. It checks versions and compiles/runs
a temporary Ruby-authored program and native spec to verify linking and execution.
Those checks do not download Rust crates. LLDB is optional; its executable is
reported separately, and Python scripting support is not probed by `doctor`.

By default, setup also prepares the REPL. It reuses a compatible installed Rust
toolchain and Evcxr backend where possible. Otherwise it offers to add `rust-src`
to the selected rustup toolchain and build Evcxr 0.23.0 with
`cargo install --locked --version 0.23.0`. The backend is installed under
`$CARGO_HOME/rustyruby/evcxr-0.23.0` (normally `~/.cargo/rustyruby/evcxr-0.23.0`),
so an existing Evcxr executable is not overwritten. RustyRuby discovers that
directory without a PATH edit. The first Cargo build downloads dependencies and
can take several minutes; setup streams its progress.

Setup starts Evcxr and evaluates a native expression before reporting the REPL
ready. Repeating setup reuses compatible tools and repeats the checks. A failed
installation or startup exits with an error; after correcting the reported issue,
rerun setup. Refusing an installation leaves that step unchanged; earlier
completed setup steps remain installed.

Use `rustyrb setup --no-repl` for native compilation only, including on Windows.
Automatic setup triggered by `run`, `build`, `test`, or `debug-build` also stays
compile-only. `doctor` verifies native compilation and never installs REPL tools.

If Rust is missing, below the supported minimum, or no installed toolchain meets
the REPL requirements, setup offers to install Rust
1.98.1 through rustup using the minimal profile. Automatic installation currently
supports macOS and Linux and needs curl when rustup itself is missing. It downloads
the official installer over HTTPS, preserves existing global toolchain defaults,
and does not edit shell profiles. On a completely new installation, rustup may
establish its initial default. OS linker/build tools are not installed automatically;
a failed link check provides platform-specific guidance.

After installation, rustyruby locates the tools immediately. Its own selection is
stored in `$XDG_CONFIG_HOME/rustyruby/toolchain.json` (normally
`~/.config/rustyruby/toolchain.json`) and applied only to child processes. It honors
`CARGO_HOME` and `RUSTUP_HOME`. An explicit `RUSTUP_TOOLCHAIN` or a `rust-toolchain`
file in the current directory/ancestors takes precedence: if that selection does
not work, setup asks you to fix it rather than replacing it.

For unattended environments, installation requires explicit consent:

```sh
rustyrb setup --yes
```

`run`, `build`, `test`, and `debug-build` offer the same setup when their native
tools are unavailable. Without a terminal they fail with setup instructions and
do not download tools. `emit` and `explain` do not require Rust installation.
Once tools are working, ordinary builds do not repeat the setup smoke checks.
Interactive Cargo builds announce the dependency-build step; their first build
can take longer than a cached build.

```sh
rustyrb doctor
```

Doctor never installs or reconfigures tools and disables rustup's implicit
toolchain installation. It uses temporary files for its native checks and exits
nonzero when required tools, linking, or execution fail. It does not prove that
every third-party crate can build: bindings may require newer Rust, external C
libraries, or other dependencies. Windows users currently need to install Rust
and MSVC build tools manually before running these checks.

The setup simulator (`ruby spec/verify_setup.rb`) covers prompt refusal/acceptance,
unattended installation, missing PATH entries, repeat setup, installation/link
failures, and explicit-selection preservation. A real fresh installation into
temporary Rust/Cargo/config directories also passed on macOS arm64; the working
user Rust settings were unchanged. Linux installation uses the same official
Unix installer but has not been exercised end to end in this workspace.

`ruby spec/verify_repl_setup.rb` exercises REPL installation consent, managed
backend discovery, repeated setup, explicit toolchains/backends, and component,
Cargo, and backend-startup failures. A separate macOS arm64 installed-gem check
used isolated gem/config/Cargo directories and an existing Rust 1.98.1 toolchain:
setup built Evcxr 0.23.0 from source, repeated without rebuilding, and a plain
`rustyrb repl` evaluated `6 * 7` as `42` without checkout tools on its load path.

## Develop a program

Then, in a new application directory:

```sh
rustyrb run main.rb
rustyrb build main.rb --out program
rustyrb test
rustyrb debug-build main.rb --out .rustyruby/debug-session
lldb -s .rustyruby/debug-session/debug.lldb
```

## Native build caches

GPUI, Ratcn and Topcoat each reuse a separate Cargo build directory across
projects. Executables and databases stay with their apps. The default cache
root is `~/.cache/rustyruby/build-v1`, or `$XDG_CACHE_HOME/rustyruby/build-v1`
when that variable is an absolute path. Each managed build checks for caches
that have gone unused for seven days. It skips busy caches. There is no
background process or fixed size limit.

```sh
rustyrb cache info   # Show location and approximate sizes
rustyrb cache prune  # Remove idle intermediates now
rustyrb cache clean  # Clear all inactive framework build intermediates
```

After a cleanup the next build recompiles dependencies. These commands leave
older project-local targets, application files and Cargo's downloaded sources
alone. Set `RUSTYRUBY_BUILD_CACHE=off` for an isolated build. An explicit
`CARGO_BUILD_BUILD_DIR` takes precedence and remains outside automatic cleanup.
Managed builds default to incremental compilation off and omit development
and test debug symbols unless configured through Cargo environment variables.
Use `rustyrb debug-build` for LLDB symbols.

`test` discovers supported tests/specs under `test/` by default and prints grouped
documentation. `--format native` selects normal Rust harness output. Use a fresh
debug output directory per build; the executable and source map are a matched set.
The [authoring guide](for_llms.md) defines supported source constructs and bindings.
Advanced native bindings that use RBS need that optional Ruby tooling installed;
the clean-install proof uses the primitive native-surface API without RBS.

## Experimental REPL

The gem includes an experimental `rustyrb repl` frontend. Run `rustyrb setup`
once to prepare Evcxr 0.23.x, Rust 1.98+, and matching `rust-src`, then start
`rustyrb repl`. The launcher discovers Evcxr on PATH, in RustyRuby's managed
installation, or in the development checkout, and selects a compatible
installed Rust/rust-src pair if the default
is unsuitable. Explicit toolchain/backend choices are honored, and discovery
never installs tools or changes the global Rust default. `--evcxr PATH` remains
available as an override.
The POSIX prototype retains scalar variables/helpers, homogeneous arrays/hashes, and ordinary class instances
without replaying earlier statements. Classes can be defined once, constructed,
and called across submissions, including `attr_reader` access and required
positional method arguments. Results display automatically; `_` holds the last result.
Reline provides Emacs editing, persistent history, and Tab completion for session names, supported globals, and known receiver types. Use `\rust`, `\reset`, or `\quit`.
Class reopening, inheritance, and post-construction field mutation are unsupported;
rejected class edits leave existing instances intact.
Imports, async, redefinitions, and general chained-expression completion remain unsupported.
See the [REPL guide](../experiments/repl/README.md) for collection limits and history storage.
Native failures reset the session; effects are not rolled back. Panics display
concise messages by default; add `--rust-backtrace` to see native details. See
[runtime errors and recovery](runtime-errors-and-recovery.md).

## What plain LLDB can see

There are two layers:

1. Rust debug information maps machine instructions to generated `.rs` files,
   Rust functions, and native variables. Plain LLDB can use it directly.
2. `source-map.json` maps generated lines to original Ruby files and lines. Plain
   LLDB does not read this rustyruby-specific file. The bundled Python adapter
   uses it to implement `rb-break`, `rb-step`, `rb-next`, `rb-where`, and `rb-locals`.

For raw debugging, launch `lldb .rustyruby/debug-session/program` and work against
the retained generated source. For Ruby-aware debugging, load `debug.lldb` as
shown above. It imports the bundled adapter and validates source/artifact hashes.
Both are genuine native LLDB sessions; neither is a Ruby interpreter debugger.

The clean-install test verified that a raw Ruby-file breakpoint remained
unresolved, a generated-Rust breakpoint stopped and exposed `v_score = 12`, and
the adapter stopped at the original Ruby line and displayed `score = 12`.
The current adapter is synchronous, line-based, and verified for scalar locals.
IDE/DAP integration, async stepping, arbitrary Ruby watch expressions, and rich
collection formatting remain separate work.

## Borrow-lifetime fix

The array-return issue discovered in the Levenshtein port was a lowering bug.
Shared-array access uses a temporary Rust borrow guard; emitting the lookup as
the block's final expression kept that temporary alive beyond the local owner.
The compiler now introduces an owned result temporary before leaving the block:

```rust
let r2r_result = /* compute or copy the owned result */;
r2r_result
```

The semicolon ends the expression's temporary guards while the owner is still
alive. Returning the owned value then needs no extra Ruby syntax. This does not
disable Rust's lifetime checks, leak memory, or add unsafe code. If the source
language later exposes borrowed return values, those will require their own
explicit lifetime/ownership contract; this fix concerns already-owned results.

## Reproduce the installation proof

```sh
ruby spec/verify_installed_workflow.rb
```

It builds the gem, installs it with a separate GEM_HOME/GEM_PATH and no checkout
RUBYLIB, copies applications outside the checkout, runs program/spec/native-crate
checks, and exercises both raw and Ruby-aware LLDB. Its temporary install is
removed afterward. Existing user gems and the default Rust toolchain are unchanged.

The proven scope supports an initial, explicitly limited distribution. This is
not a general Ruby-to-Rust compatibility claim, an automatic Rust API importer,
or a full Minitest implementation. Keep the documented supported subset visible.
