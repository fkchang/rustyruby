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

For compiler navigation, use `bin/rustyrb map --source --focus METHOD lib/rustyruby`.
Treat links as hints. See [developer tools](docs/developer-tools.md) for
verification, line parity and native allocation budgets. Use ordinary
read-only checks unless source repairs are authorized.

## Concurrent work and publication

Give each active thread its own worktree and a clear scope. Fetch origin
and start new work from `origin/main` unless the task calls for another
base. For example, choose a unique topic and worktree path.

```sh
git fetch origin main
git worktree add -b codex/my-topic ../rustyruby-my-topic origin/main
```

Check `git status --short` and `git worktree list` first. When picking up
work from a shared checkout, copy only the relevant files or hunks into
your worktree. Leave the originals and other threads' edits intact. Agree
on ownership before editing overlapping files. Never clean, stash, reset
or publish another thread's work to clear your path.

Before handoff, decide where each artifact belongs.

- **Ship** includes focused implementation, tests and maintained docs.
- **Research** belongs in a named experiment with a question, replay steps,
  evidence and limitations. Use synthetic or reviewed, sanitized fixtures.
- **WIP** stays on its own branch or worktree until ready for review.
- **Archive** keeps superseded designs, prompts and personal notes outside
  the published tree. Preserve originals unless authorized to move or delete them.
- **Generated** output stays local unless the project intentionally tracks
  it, such as a published guide, lockfile or benchmark receipt.

Stage explicit paths or hunks. Check the staged diff and all outgoing commits
for unrelated work, private data and secrets. When authorized to publish,
run focused checks and the pre-push skill, including the shared AI slop
gate, on the candidate. If the target advances, integrate it in your own
worktree and revalidate. Push only after all required checks pass. Use a
normal fast-forward push and verify the remote commit. Report what shipped,
what remains local, its location and any blockers. Remove only your own
clean, finished worktrees after preserving any requested artifacts.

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
