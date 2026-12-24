# RustyRuby project guidance

For compiler/REPL method-length review, use the narrowly scoped decisions in
[compiler review exceptions](docs/engineering/compiler-review-exceptions.md).
They apply only to length-only findings on the named methods. All other quality
checks remain in force; do not treat this as a blanket compiler exemption.

## Working with RustyRuby

For application code and CRuby comparisons, use [rustyruby](.agents/skills/rustyruby/SKILL.md).
For application performance audits and baseline comparisons, use
[rustyruby-optimize](.agents/skills/rustyruby-optimize/SKILL.md).
For a missing Ruby method, use [rustyruby-feature](.agents/skills/rustyruby-feature/SKILL.md).
For a desktop adapter, use [rustyruby-gpui-component](.agents/skills/rustyruby-gpui-component/SKILL.md).
Run the local check before proposing upstream changes. A preview is local.
Publishing a draft PR requires explicit authorization.

For generated I/O, callbacks or parallel workers, apply the
[compiler concurrency review](docs/compiler-guide.md#concurrency-review).
Run the focused stress and CRuby parity checks listed there.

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
