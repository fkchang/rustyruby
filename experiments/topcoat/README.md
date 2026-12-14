# Topcoat checkout harness

The compiler, templates, dependencies and two example apps now live in the
[rustyruby-topcoat gem](../../packages/rustyruby-topcoat/README.md).
The files here keep the original checkout commands and SQLite paths working.
The example files link to their package sources.

From the repository root, run the compiler checks and either app.

```sh
ruby experiments/topcoat/compiler_test.rb
RUSTUP_TOOLCHAIN=1.100.1 experiments/topcoat/run test
RUSTUP_TOOLCHAIN=1.100.1 experiments/topcoat/run
TOPCOAT_APP=experiments/topcoat/library.rb PORT=38727 RUSTUP_TOOLCHAIN=1.100.1 experiments/topcoat/run
```

The task and library databases stay in the repository's ignored
`.rustyruby/topcoat/` directory. The runner builds each app in a separate
directory. To use disposable storage, set `TOPCOAT_DB=:memory:`.
