# RustyRuby project guidance

For compiler/REPL method-length review, use the narrowly scoped decisions in
[compiler review exceptions](docs/engineering/compiler-review-exceptions.md).
They apply only to length-only findings on the named methods. All other quality
checks remain in force; do not treat this as a blanket compiler exemption.

## Build artifacts

Let RustyRuby manage GPUI, Ratcn and Topcoat build caches by default.
Use `rustyrb cache info` for sizes and `rustyrb cache prune` for idle caches.
For isolated installation tests, use a temporary absolute `XDG_CACHE_HOME`.

Reuse an existing Cargo target directory for compatible builds. Put one-off
builds in temporary directories and remove them after verification. Keep the
requested demos, databases, logs and receipts. After build-heavy work, run
`rake target:prune` to remove Cargo intermediates under this checkout's
`target/` that have been idle for seven days. Use `rake target:sizes` to
inspect caches. Reserve `rake clean` for an intentional cold rebuild.
Never remove the whole `target/` tree. It also holds user data.
