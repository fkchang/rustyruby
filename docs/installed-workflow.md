# Installing and using the rustyruby gem

Install `rustyruby`; run `rustyrb`. Integration gems and imports use
`rustyruby-*` and `rustyruby/...`; binding code uses the `RustyRuby` namespace
and `rustyruby.features` metadata. `ruby2rust` remains a compatibility command.

Toolchain preferences now use the `rustyruby` config directory. When the new
preference file is absent, the old `ruby2rust` file is read without changing it.
New preferences are written under the new name.

The current gem can be built and installed locally. A clean-install verification
exercises standalone programs, Minitest::Spec, a hand-written Rust crate, and LLDB
outside the source checkout. This does not mean that the gem has been published
to RubyGems or that arbitrary Ruby programs are supported.

## Requirements and installation

- Ruby 3.4 or newer for compilation and the CLI.
- Rust 1.92.0 or newer for native programs; Cargo for Rust crate dependencies.
- LLDB with Python scripting for the optional source-debugging adapter.
- The ordinary Minitest gem only if you also run specs directly under CRuby.

From this checkout:

```sh
gem build rustyruby.gemspec --output rustyruby-0.0.1.gem
gem install --local rustyruby-0.0.1.gem --no-document
rustyrb setup
```

## First-run setup and diagnostics

Gem installation prints the next step, `rustyrb setup`, without downloading
Rust or changing machine configuration during `gem install` itself.

`rustyrb setup` reuses a working Rust/Cargo installation, including the usual
Cargo bin directory when it is not on PATH. It checks versions and compiles/runs
a temporary Ruby-authored program and native spec to verify linking and execution.
Those checks do not download Rust crates. LLDB is optional; its executable is
reported separately, and Python scripting support is not probed by `doctor`.

If Rust is missing or below the supported minimum, setup offers to install Rust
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

## Develop a program

Then, in a new application directory:

```sh
rustyrb run main.rb
rustyrb build main.rb --out program
rustyrb test
rustyrb debug-build main.rb --out .rustyruby/debug-session
lldb -s .rustyruby/debug-session/debug.lldb
```

`test` discovers supported tests/specs under `test/` by default and prints grouped
documentation. `--format native` selects normal Rust harness output. Use a fresh
debug output directory per build; the executable and source map are a matched set.
The [authoring guide](for_llms.md) defines supported source constructs and bindings.
Advanced native bindings that use RBS need that optional Ruby tooling installed;
the clean-install proof uses the primitive native-surface API without RBS.

## What plain LLDB can see

The gem also includes an experimental `rustyrb repl` frontend. Its optional
backend is Evcxr 0.23.x, requiring Rust 1.98+ and the matching `rust-src` component.
Ordinary setup does not install these REPL extras. With Rust 1.98.1 selected, add
the sources with `rustup component add rust-src --toolchain 1.98.1`, install
`evcxr_repl` 0.23.0 or use its prebuilt executable, then run
`RUSTUP_TOOLCHAIN=1.98.1 rustyrb repl [--evcxr PATH]`.
The initial POSIX prototype retains scalar variables/helpers without replaying
earlier statements; use `puts` for output and `:rust`, `:reset`, or `:quit`.
Arrays, imports, async, redefinitions, and rich completion remain unsupported.
Native failures reset the session; effects are not rolled back.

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
