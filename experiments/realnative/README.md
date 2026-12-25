# RustyRuby × RealNative prototype

Can a Ruby screen declaration and a RustyRuby rule drive RealNative's
SwiftUI and Compose generators while reusing a portable task resource?
This experiment sits outside the gem release. It targets RealNative commit
`b72da509c7fea675867ba1c30bc4ec74dd751da1`.
`generator.rb` takes the checkout from `REALNATIVE_ROOT`, refuses another
revision, and refuses to overwrite files changed since its prior generation.
The generated app is `$REALNATIVE_ROOT/examples/rustyruby`.

## Reproduce

From this RustyRuby checkout, with Ruby 3.4.10 (and the project's Ruby gems)
and Rust 1.100.1. Use a clean checkout in a new directory. The revision
check compares HEAD and does not detect uncommitted upstream edits.
Only use trusted inputs since the screen and resource declarations execute
as Ruby. The generated app resolves its own Cargo.lock on first build.
Keep that file to reuse the same transitive versions.

```sh
export RUSTYRUBY_ROOT="$PWD"
export REALNATIVE_ROOT="$PWD/../realnative"
git clone https://github.com/ovvyx/realnative.git "$REALNATIVE_ROOT"
git -C "$REALNATIVE_ROOT" checkout b72da509c7fea675867ba1c30bc4ec74dd751da1
git -C "$REALNATIVE_ROOT" rev-parse HEAD
df -h .
cd "$REALNATIVE_ROOT"
RUSTUP_TOOLCHAIN=1.100.1 cargo build --locked -p realnative-cli --bin realnative
cd examples/counter
"$REALNATIVE_ROOT/target/debug/realnative" check
RUSTUP_TOOLCHAIN=1.100.1 CARGO_TARGET_DIR="$REALNATIVE_ROOT/target" \
  CARGO_PROFILE_DEV_DEBUG=0 cargo test -p app-logic
"$REALNATIVE_ROOT/target/debug/realnative" generate

cd "$RUSTYRUBY_ROOT"
ruby experiments/realnative/spec/generator_test.rb
ruby experiments/realnative/spec/native_setup_test.rb
ruby experiments/realnative/generator.rb "$REALNATIVE_ROOT/examples/rustyruby"
cd "$REALNATIVE_ROOT/examples/rustyruby"
"$REALNATIVE_ROOT/target/debug/realnative" check
RUSTUP_TOOLCHAIN=1.100.1 CARGO_TARGET_DIR="$REALNATIVE_ROOT/target" \
  CARGO_PROFILE_DEV_DEBUG=0 cargo test -p app-logic
RUSTUP_TOOLCHAIN=1.100.1 CARGO_TARGET_DIR="$REALNATIVE_ROOT/target" \
  CARGO_PROFILE_DEV_DEBUG=0 cargo check -p app-ui
"$REALNATIVE_ROOT/target/debug/realnative" generate
"$REALNATIVE_ROOT/target/debug/realnative" generate
cd "$RUSTYRUBY_ROOT"
ruby experiments/realnative/native_setup.rb "$REALNATIVE_ROOT/examples/rustyruby"
```

If the checkout already exists at the pinned revision, set `REALNATIVE_ROOT`
to its path and begin at `df -h .`. The baseline counter check returned
`ok: 1 screen(s)`, its Rust logic test passed (1 test), and regeneration
reported 17 unchanged files.

`native_setup.rb` runs the pinned checkout's `realnative new` in a temporary
directory with name `RustyRubyPrototype`, then copies **only** `native/` into
the generated app. It inserts the documented Android and iOS storage adapters
in the temporary host shell before copying. It refuses to replace an existing
`native/` directory. The generator and setup leave the framework checkout's
other examples and the portable resource declaration untouched.

For Android, install the `aarch64-linux-android` target for Rust 1.100.1,
Android SDK Platform 37, Build-Tools 36.0.0, NDK 28.2.13676358, and
`cargo-ndk` 4.1.2. The observed run used an Android 34 arm64 emulator and
`ANDROID_HOME` pointing at the installed SDK. From the generated app:

```sh
rustup target add --toolchain 1.100.1 aarch64-linux-android
cargo install cargo-ndk --version 4.1.2 --locked
export CARGO_TARGET_DIR="$REALNATIVE_ROOT/target"
# The CLI currently reads the host UniFFI library under the app-local target.
test -e target || ln -s "$CARGO_TARGET_DIR" target
RUSTUP_TOOLCHAIN=1.100.1 ANDROID_HOME="$HOME/Library/Android/sdk" \
  "$REALNATIVE_ROOT/target/debug/realnative" run android
```

For a particular emulator, set `ANDROID_SERIAL` before `run`. Gradle may
download Platform 37 and Build-Tools 36.0.0 on first run. The app-local target
symlink is needed when reusing a separate Cargo cache; without it, the CLI's
UniFFI step cannot find `libapp_logic.dylib`.

`screen.rb` declares counter controls and the Counter/Tasks tabs.
The `logic:` symbol names the Rust object and its event and view-model types.
Only `:Counter` and `:Tally` are supported to avoid name collisions with the
fixed task types, storage imports and generated platform code.
For example, replacing `:Counter` with `:Tally` generates `TallyEvent` and
`TallyVm` while keeping the `counter` screen route. This names the built-in
counter implementation. It does not load arbitrary logic classes. The generator
loads the **unchanged** `examples/project_manager/resource.rb` for its task
fields, edit labels, search fields and label, title, seed rows, and priority
minimum. It invokes `RustyRuby::Program` on `counter.rb`, extracts only its
checked `rule_increment` function, and embeds it in the UniFFI `Counter`
object. All other Rust logic and UI structure comes from the hand-authored
templates. This is a narrow integration, not general Ruby-to-RealNative
compilation.

The app has a counter tab and a task tab. Tasks supports case-insensitive
search, detail/edit, required-field and priority validation, and SQLite save.
It uses RealNative's `storage::open_db` in the app data directory. A database
open error currently fails the UniFFI constructor with a Rust panic; it does
not silently switch to volatile data. A user-facing database error is still
needed.

## Evidence and limits

- Before building, `df -h .` showed 22 GiB free. The existing RealNative
  `target` cache was reused; after the host build, 18 GiB remained.
- Ruby generator and host tests: 8 runs, 87 assertions, pass. They cover compiler
  insertion, logic renaming, resource preservation, repeat generation,
  storage adapter wiring and overwrite refusal.
- `realnative check`: 2 screens, pass. `cargo test -p app-logic`: 3 tests,
  pass, including validation, search, edit, and SQLite reopen persistence.
  `cargo check -p app-ui`: pass.
- `realnative generate`: 17 files written initially; repeat: 17 unchanged.
  They include `CounterScreen` and `TasksScreen` in SwiftUI and Jetpack
  Compose. These generated UI sources were inspected for event and input
  bindings. UniFFI view-model/event definitions compile on the host, but
  platform bindings were not separately built here.
- Hand-authored source: 518 lines across generator, native setup, Ruby DSL/logic,
  and all templates (excluding tests and this README). Generated app Rust: 296 lines
  across `app-ui` and `app-logic`. RealNative platform generation: 17 files,
  610 lines, excluding its manifest. Generated Rust contains template material;
  only the `rule_increment` function is RustyRuby compiler output. The pinned
  `realnative new` supplied another 32 native host files, with two adapter
  calls inserted by the setup script.
- The original prototype ran on an API 34 arm64 emulator.
  Observed checks: counter 0→1 and reset to 0; Tasks showed 3 rows; searching
  `Ada` returned one row; invalid priority `x` was rejected; priority `7` saved
  and survived force-stop and cold launch; the seed value `2` was restored.
  No physical device was touched. The cleanup was verified on the host
  with both Counter and Tally, including generated Rust tests and checks,
  Swift and Kotlin source generation, and native shell setup. The emulator
  run predates that cleanup. Rust warns about an unnecessary `mut` in
  the compiler-generated increment function.
- No iOS runtime was available in the initial environment check. The iOS
  storage host adapter was generated but no iOS build or simulator run was
  performed.
- The task resource adapter is intentionally specific to the current portable
  Task schema; general resource/schema translation, create/delete flows, rich
  navigation, and platform UI interaction tests remain future work.
- A fresh local clone at a different temporary location passed generator
  execution and `realnative check` (2 screens), verifying that the generator
  does not depend on the original checkout path.
