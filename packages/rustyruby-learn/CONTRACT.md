# Learning examples: first increment contract

The shared controller is `core.rb`, compiled by `rustyrb build` to a native
executable. CRuby runs the compiler/build commands only; no UI event or example
is interpreted by CRuby. Both terminal and GPUI adapters launch the **same
compiled executable** for each user action. This narrow process boundary is
needed because the current GPUI `program_entry :desktop` accepts editor
declarations and does not execute arbitrary compiled Ruby handlers. No shell
owns a separate catalog, selection policy, or check rule.

## Invocation and records

`learn-core ACTION ROOT ID RUSTYRB` uses separate argv values, never a shell
string. `ROOT` is this package directory; `RUSTYRB` is the installed compiler
CLI path. Actions are `catalog`, `select`, `source`, `run`, and `check`.
`catalog` and `select` need no compiler path. Invalid action or ID yields an
`error` record and nonzero exit. The line protocol is UTF-8, tab-separated:

- `item\tID\tTITLE\tKIND` (catalog, in stable order)
- `selected\tID` (selection)
- `source\tLINE` (one per source line, with raw line text after first tab)
- `started\tACTION\tID` (before one run/check child starts)
- `output\tLINE` (merged stdout/stderr, bounded by the core)
- `result\tSTATUS\tEXIT_CODE` (one terminal record; status is `passed`,
  `failed`, `spawn_error`, `signal`, or `stream_error`)
- `truncated\tLIMIT` if output retention reaches the limit
- `error\tMESSAGE` for an invalid action/ID, missing compiler argument, or
  unreadable source; the core exits 2 and starts no job

IDs, titles, and kinds contain no tabs or newlines. Source and output payloads
are opaque after the first tab. `error` messages are fixed, single-line text
with no tabs or newlines; adapters split at the first tab only. A zero exit
from the child is necessary for a
passed Run. Check additionally compares bounded output to each example's
expected result; the native spec uses `rustyrb test` and its exit status for
**both** Run and Check, with the default documentation reporter so the spec
descriptions remain visible. The adapters offer both actions for all three IDs.
Output retention counts the payload and one newline per line toward 4096
characters; once full, later lines are drained without being echoed. The core
emits `truncated\t4096` once. A truncated Check cannot pass.

The shell owns its native widget tree, one pending process handle, and a
selected ID. It invokes `select` for selection and applies the returned ID;
it invokes `source` after selection; it invokes `run` or `check` only on a
user event when no action is pending. Polling the handle is paced by the
shell's event loop. Rendering consumes a snapshot and **never starts work**.
Each action emits at most one `started` and one `result`. An adapter retains
one result and truncates UI display too. The child has null stdin, so these
initial examples must be noninteractive. The current core calls `stream.wait`
before draining events, so `output` records arrive after the compiler child
completes; this increment does not provide live incremental example output.

Normal close/quit is deferred while a Run/Check core process is pending. The
adapter disables Run/Check, shows `Finishing current example...`, and keeps
polling until the **core process exits and its stream is drained**. A `result`
record alone is not a close signal. Then it closes the handle and exits; it
must not abandon the compiler child. These shipped finite fixtures make that
policy bounded in normal operation. A crash or forced OS kill cannot offer
that guarantee. There is no Stop action in increment 1.

## Ownership and limits

`core.rb` owns the fixed catalog, ID validation, source path resolution,
expected output, Run/Check command choice, and output/status mapping. The
fixtures are compiled Ruby. The adapters in `ui/tui` and `ui/gpui` own only
native rendering, keyboard/click wiring, and process polling. GPUI uses a
separate `learn_browser` entry and a thin Ruby declaration; it does not alter
the existing editor DSL or embed a second app controller. `run` invokes
the installed `rustyrb run` toolchain; `check` invokes `rustyrb test` for the
spec fixture. Build tooling may run on CRuby, but the example executable and
the core executable run as native Rust. No Ruby runtime is embedded in either
shell. Shell launch must preserve the configured compiler/Ruby `PATH`, or pass
an explicit installed compiler launcher; this is especially important for a
desktop app started outside a login shell. If the compiler is missing, the core
returns `spawn_error` with its path/error text. It never falls back to CRuby
interpretation. Package loading and executable location are integration
responsibilities.

The ProcessStream queue is unbounded underneath its API. Core retention is
bounded, but a child producing pathological output can still queue memory
before it is drained. The shipped fixtures have finite output. This first
increment does not claim a hard process memory limit or cancellation UI.

Later course/progress/editable-copy work must add separate contracts; it is
not part of this executable's first increment.
