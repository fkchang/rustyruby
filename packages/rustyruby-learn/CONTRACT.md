# Editable learning examples: shared native core (v2)

`core.rb` is compiled by RustyRuby into one native executable. Both adapters
call that executable for catalog, copy, and compiler actions. Ruby 3.4 runs
compiler/build tooling only; the app controller is the compiled Ruby source.
The protocol intentionally breaks v1. Adapters must require `version\t2`
as the first line of every response and show a useful incompatibility error.

## Arguments and records

The core receives separate argv values:

```text
learn-core ACTION ROOT ID RUSTYRB WORKSPACE REVISION PAYLOAD_PATH STOP_TOKEN_PATH
```

All positions are passed; empty values are allowed for unused tail positions.
No shell interpolation is used.
`ROOT` is the installed package directory, `RUSTYRB` is the compiler CLI,
and `WORKSPACE` is an explicit absolute learner directory. The launcher
chooses the workspace from an override or from
`$XDG_DATA_HOME/rustyruby/examples` (default
`~/.local/share/rustyruby/examples`). It must pass the same workspace to
both adapters. Tests use a temporary workspace.

Every response starts `version\t2`, followed by tab-separated UTF-8 records.
The adapters split records at fixed metadata fields. Base64 fields are
unwrapped, one-line RFC 4648 standard encoding; decoding them restores source
bytes exactly, including UTF-8, tabs, blank lines, and trailing newlines.
Source is limited to 65,536 UTF-8 bytes. Invalid action, ID, workspace,
revision, source, ownership, or IO emits `error\tMESSAGE` and exit 2.
Conflict emits `conflict\tCURRENT_REVISION` and exit 2. Successful query
and mutation actions exit 0.

| Action | Successful records after version | Side effect |
| --- | --- | --- |
| `catalog` | For each example, `item\tID\tTITLE\tKIND`, `action\tID\tCODE\tLABEL`, then `category\tID\tLABEL` | None |
| `select` | `selected\tID` | None |
| `open` | `revision\tSHA256`; `source64\tBASE64`; exercise also `instruction\tTEXT`, `expected64\tBASE64` | Initializes only a missing learner copy |
| `rust` | `rust64\tBASE64` with an optional following `linemap\tRANGES`, or `diagnostic64\tBASE64` alone | Emits Rust from the staged draft without saving or running it |
| `save` | `saved\tSHA256` | Replaces that owned copy from `PAYLOAD_PATH` if `REVISION` matches |
| `reset` | `saved\tSHA256` | Restores that owned copy from the fixture if `REVISION` matches |
| `run`, `run-specs`, `verify` | `started\tACTION\tID`, bounded `output\tLINE`, optional `truncated\t4096`, then `result\tSTATUS\tEXIT_CODE` | Runs a stable snapshot of the saved revision |

`verify` additionally emits `expected64\tBASE64` and
`actual64\tBASE64` immediately before `result`. It passes only when the
compiler child exits 0, output is not truncated, and actual output exactly
matches the exercise target. The expected output includes its final newline.
Failed compiler diagnostics remain ordinary `output` records and refer to
the learner copy path and Ruby source line. `result` statuses are `passed`,
`failed`, `spawn_error`, `signal`, `stream_error`, `cancelled`, or
`timed_out`. A compiler failure
is a completed job response (core exit 0); it is not a protocol error.
Output retention is capped at 4096 characters as in v1. The ProcessStream
child stdin is null. Output records can arrive while the child is still
running; adapters keep polling until the core process exits and drains.

For `rust`, the adapter stages the current editor text as `PAYLOAD_PATH`
and removes it when the query finishes. The core ignores the revision and
stop token. It invokes `emit --pretty --line-map`, adding `--test` for specs and the
catalog's plugin for interop lessons. Compiler diagnostics are a completed
preview (exit 0). An invalid payload, timeout (at most 10 seconds), or result
over 65,536 UTF-8 bytes returns an error (exit 2). The preview does not
update the Run output, save a revision, or grant University credit. Adapters
must discard or mark stale any result for a draft that has since changed.

The CLI outputs the map header before the Rust source. The core moves it
after the encoded Rust so an adapter can validate against the rendered
source. The optional payload is at most 65,536 ASCII bytes. It contains
comma-separated `ruby_line:first_rust_line:last_rust_line` runs. All rows
are one-based and endpoints are inclusive. Runs are ordered by Rust row
and cannot overlap. One Ruby statement can have several runs, for example
around the body of a loop. Only the open draft contributes Ruby origins.
The shared `LineMap` converts to zero-based editor rows and validates
both bounds. Missing or invalid mappings leave the code readable without
linked highlights. A stale preview must never drive navigation.

The literal catalog rows in compiled `core.rb` are the single source for ID,
safe fixture basename, title, category, kind, optional exercise instruction
and expected output, and optional trusted plugin basename. The core derives
action code and label from kind. The catalog begins with these entries:

| ID | Title | Category | Kind / action |
| --- | --- | --- | --- |
| `hello` | Hello | Start here | program / Run |
| `transform` | Collection transformation | Start here | program / Run |
| `native-spec` | Native describe/it spec | Start here | spec / Run specs |
| `hello-exercise` | Hello greeting exercise | Start here | exercise / Verify exercise |
| `aggregation` | Collection totals | Everyday Ruby | program / Run |
| `optional` | Optional values | Everyday Ruby | program / Run |
| `results` | Result-based errors | Everyday Ruby | program / Run |
| `parallel` | Parallel tasks | Everyday Ruby | program / Run |
| `raw-spec` | Test a Rust function | Rust interop | spec / Run specs |
| `interop` | Format with itoa | Rust interop | program / Run |

The **Ruby idioms** category follows Rust interop. Its programs use the same Run action. See [the catalog](core.rb) for the ordered IDs and titles.

The exercise instructs the learner to change the greeting to
`Hello, RustyRuby!` and requires exact output
`Hello, RustyRuby!\n`. The shipped exercise starts with a different greeting,
so a bare run cannot pass. `run-specs` invokes `rustyrb test`; the other
jobs invoke `rustyrb run`. A disallowed ID/action pair is an error.
`raw-spec` and `interop` alone pass `--plugin
ROOT/examples/lessons_plugin.rb` to compiler tooling. This is a fixed
packaged path from the compiled catalog; neither a learner filename nor
arbitrary plugin input can choose it. The other examples use no lesson plugin.

## Workspace and edit handoff

The native helper resolves the caller-selected workspace base, including
platform aliases such as macOS `/tmp` to `/private/tmp`, and guards all
owned descendants. Only the allowlisted example filenames are passed from
the core. Existing copies need a regular per-copy
`FILENAME.rustyruby-owned` marker before any open, save, or reset. Symlinked
or nonregular copies/markers are rejected. A workspace lock serializes copy
initialization and revision checks. Save stages a file in the same directory
and renames it over the copy after checking the current SHA-256 revision.
A stale revision leaves the copy unchanged. Reset replaces only the
selected copy; unrelated files are never deleted. The original package
fixtures are read-only inputs to this flow. The revision is a SHA-256 digest
of complete source bytes and file identity/mtime, so an edit followed by a
reset to identical bytes still invalidates older UI baselines. A job requires
the revision returned by a
successful Save. Under the workspace lock, the helper compares that revision
and copies the bytes into a unique read-only Ruby source snapshot under
`WORKSPACE/.rustyruby-runs`. The compiler receives that path. A competing
save after job start cannot substitute another revision. The snapshot file
preserves the example filename and Ruby line numbers; its path is shown in
diagnostics. These are single-file examples: sibling relative imports from a
snapshot are unsupported.

Successful job snapshots are removed after completion. Failed, cancelled,
and timed-out snapshots remain for inspection; the helper keeps at most
eight completed snapshots per workspace and removes abandoned active
snapshots older than one hour on subsequent job completion. It removes only
its marked snapshot directories.

Each adapter keeps a draft and the revision returned by `open` or `save`.
For Save, it calls the shared native `LearnWorkspace.stage(draft)` helper,
passes the returned payload path as a separate argv value to `save`, then
calls `cleanup_stage(path)`. Staging errors begin `error\t`. Source is
never placed in argv or a shell command. On a conflict or failed save, keep
the draft and show the error; do not start a compiler. Run, Run specs, and
Verify must first save the current draft, then start the job only after a
`saved` result. A conflict does not advance the saved baseline; reload or
discard the draft to recover. Adapters confirm unsaved selection, reset, and
quit. Before a job, call `LearnWorkspace.create_stop_token()` and pass the
returned path as `STOP_TOKEN_PATH`. Stop and Quit call
`LearnWorkspace.request_stop(path)`. The core polls the token and
ProcessStream every 25 ms. On Stop or its 120-second monotonic deadline, it
calls ProcessStream.cancel on the compiler process group, drains/closes the
stream, and reports `cancelled` or `timed_out`. The deadline can be
shortened for targeted tests with `R2R_LEARN_JOB_TIMEOUT_MS` (50–120000).
After core exit and stream drain, the adapter calls
`LearnWorkspace.cleanup_stop_token(path)`. A normal close during a job
requests Stop and waits for the core process to exit and drain; a `result`
record alone is not completion. ProcessStream cancellation targets the
compiler process group; descendants that deliberately detach from that group
are outside this small app's stop guarantee.
Rendering alone never starts a process; selection can call `open` to safely
initialize a missing copy.

Syntax paint is native editor behavior. GPUI Kit Editor can use its
tree-sitter-ruby highlighter and the terminal editor can use its Syntect Ruby
highlighter. Both operate on the UNSAVED draft in-process. The core remains
the single source of application policy, actions, and exercise verification;
there is no per-keystroke core or CRuby launch.

## RustyRuby University

`catalog` with `ID=university` and an explicit workspace returns only the
five guided lessons, in course order. Each emits the unchanged
`item\tID\tTITLE\texercise`,
`action\tID\tverify\tVerify exercise`, and
`category\tID\tGetting started` records, followed immediately by
`lesson\tID\tWHY\tHINT`. WHY and HINT are concise, single-line plain text
(at most 85 characters each). After all five lessons, the core emits
`progress\tNEXT_ID_OR_DASH\tCOMPLETED_IDS_OR_DASH`. Completed IDs are
comma-separated in course order. NEXT is the first incomplete lesson, or
`-` when all five are complete. The ordinary empty-ID `catalog` retains
the ordinary examples and omits University lessons.

| ID | Title | Exact expected output |
| --- | --- | --- |
| `uni-hello` | Name the agent | `Agent Mira opens vault 7\n` |
| `uni-collections` | Count the cargo | `Vault load: 35\n` |
| `uni-optional` | Read the alarm | `Alarm recorded: true\n` |
| `uni-result` | Unlock with Result | `Vault code: 50\n` |
| `uni-parallel` | Sweep in parallel | `west clear, north clear, east clear\n` |

`open` for each University ID uses the normal revision/source64,
instruction, and expected64 records. Every starter is valid Ruby and runs,
but its output differs from the target until edited. A launched `verify`
emits expected64 and actual64, then the current `progress` record **before**
`result` on pass, failure, cancellation, timeout, or compiler error. Only
zero-exit exact-output success marks that lesson complete. The core computes
course order and next lesson from its compiled catalog; the native helper
only stores and returns validated completion IDs.

The workspace contains one guarded
`.rustyruby-university-progress` file with an ownership marker. Reads and
writes use the same workspace lock as learner copies. A successful completion
adds an ID monotonically, with an atomic replacement and no lost concurrent
updates. Malformed, symlinked, or unmarked progress files produce an error
without changing unrelated data. Save and Reset affect source copies only;
they never clear completion milestones. A different explicit workspace has
independent progress. This is local resume state, not an account or sync
service.
