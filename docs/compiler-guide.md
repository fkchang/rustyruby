# From Ruby to Rust

[← RustyRuby](../README.md)

[Follow the performance investigation](engineering/ruby-to-rust-performance.md) from type inference through ownership and concurrency to Red Leader’s UTF-8 matcher.

[Developer tools](developer-tools.md) explains `verify --repair`,
`parity`, native allocation limits and `map --source` for ordinary Ruby.

## Check an edit before building

Use `check` for quick feedback while editing a supported Ruby application.

```sh
bin/rustyrb check examples/score_report/list.rb
bin/rustyrb check --json examples/chat_canvas/hosted/match.rb
bin/rustyrb check --watch examples/score_report/list.rb
```

The command uses the same Ruby compiler path as `emit`. It parses the
entry, follows supported imports, checks types, contracts and ownership
during lowering, and discards the generated Rust. It never needs rustc or
Cargo for an ordinary program. Run only trusted projects and plugins.
As with `emit`, compile-time conversions can execute Ruby code.

Success means the Ruby stage completed. Unused bodies can remain unchecked.
Rust type checking, linking, native dependencies and runtime behavior still
need a build or test. A failing assertion can pass `check --test` because
checking does not execute tests.

Use `--json` for one report per line. A single run exits 0 on success
and 1 on a failed check. The first compiler error for each failing entry
has a kind, source path, line when known, and message. For example, after
an edit to a file required by an entry, the diagnostic can name that file.
Command usage errors go to stderr.

```json
{"version":1,"stage":"ruby","ok":true,"checked":["app.rb"],"entries":[{"entry":"app.rb","ok":true}]}
```

`--watch` checks immediately and polls source metadata every 50 ms between
passes. Save a change in `examples/score_report/rules.rb` to recheck the
list program. Ctrl-C stops the watcher. For a test directory, `checked`
lists the entries rechecked in this pass. `entries` and `ok` cover the
whole current selection, including previously reported failures.

The watcher keeps syntax trees for unchanged files in memory. It reruns
analysis for each affected entry, including that entry's dependencies.
There is no method-level type cache or persistent cache. Restart after
changing compiler code, plugin implementations, package configuration
or external inputs. Only the Ruby source graph and test file membership
are watched.

## Review a suggested repair

`rustyrb check` prints a suggested replacement when it recognizes a
supported equivalent. For example, `word.downcase(:ascii)` can use
`word.tr("A-Z", "a-z")`. The compiler leaves the file untouched.

The first rules cover parenthesized `:ascii` case conversion on strings,
`size` on known string, array and hash locals or instance fields, and simple statement-form
`STDIN.each_line` blocks with one named parameter. The loop suggestion
adds `with_index(1)` and a fresh unused block parameter. Other options,
ambiguous slices and unknown receiver types can receive diagnostics with
no edit. An edit addresses one rejection. The rest of the program may
still have errors.

In JSON, look for `diagnostic.repair`. Read the file named by
`diagnostic.path` as bytes, verify its SHA-256 against `source_sha256`,
and check that the half-open range `start_byte...end_byte` matches
`original`. Offsets are zero-based bytes, including any preceding UTF-8
characters and line endings. If either check fails, request a new
diagnostic. After reviewing and applying `replacement`, check again and
verify native behavior. The [local experiment](../experiments/repair_service/README.md)
shows a client doing this on temporary copies.

## Repair a program before running tests

Use the CLI when a build encounters an unsupported Ruby idiom. Its help
lists the covered cases. Run this in a trusted application checkout.

```sh
rustyrb repair --help
rustyrb repair app.rb
rustyrb repair --apply app.rb && rustyrb test test
```

The first repair command is a preview. Add `--json` for the sequence of
edits, written files and final status. The compiler works through the first
diagnostic, edits a copy in memory and checks again. Offsets in a later
edit refer to the source after earlier edits. It stops after eight edits
or the first error without a known replacement. An unresolved error leaves
the preview unwritten. A clean or repairable preview exits zero. A blocked
or over-limit repair exits nonzero.

`--apply` permits writes only after the whole Ruby check succeeds. Targets
must be regular, single-link Ruby files inside the entry directory tree.
The compiler checks the original byte range, file fingerprint and current
contents, then replaces each file by rename with its previous mode. There
is no multi-file transaction. A concurrent edit or filesystem failure
during publication can leave an earlier file written. Inspect the
`applied` list in JSON and the working diff. Avoid concurrent writers.
A Ruby check does not establish native correctness or behavioral parity.
Run your own build and tests after any repair.

For a check script, `rustyrb verify --repair app.rb --tests test` tries the
build first and enters repair only on an eligible error. Use this only
when the script is supposed to modify source. Keep ordinary CI verification
read-only.

## Connect a local MCP client

Use `rustyrb mcp ENTRY.rb` with a client that speaks MCP over stdio. Pin the
entry at launch. The client cannot choose an arbitrary path or submit a
patch. Source writes are off by default. The tools are:

| Tool | Arguments | Purpose |
| --- | --- | --- |
| `check` | None | First diagnostic or success |
| `map` | Optional `focus` and `compact` | Resolved callers, callees and effects |
| `catalog` | `query` | Receiver or method lookup |
| `context` | `task`, optional `focus` | Prepare a focused agent prompt |
| `repair` | Optional `apply` on write-enabled servers | Preview or apply the CLI repair sequence |

Example [Codex MCP configuration](https://developers.openai.com/codex/mcp)
for an installed executable. Replace both paths with local absolute paths.

```toml
[mcp_servers.rustyruby]
command = "/absolute/path/to/rustyrb"
args = ["mcp", "/absolute/path/to/app/main.rb"]
```

For a trusted editable project, add `"--allow-write"` between `"mcp"` and
the entry. A tool request must also pass `apply: true` to change source.
Run separate servers for separate entry points. Use a launcher that selects
the project's Ruby 3.4+ environment. Only open trusted code, since
compile-time package bindings can execute Ruby even in preview mode.

The server speaks the [MCP tools protocol](https://modelcontextprotocol.io/specification/2025-11-25/server/tools)
over newline-delimited JSON-RPC. It shares the compiler service below and
refreshes it after a write. It has no HTTP listener or arbitrary command
tool. Native tests stay with the client's normal shell workflow.

## Keep a compiler session open

For an editor or agent doing repeated checks, start one local process per
trusted, map-compatible application. Keep its pipes open. A shell example
with four requests follows.

```sh
bin/rustyrb serve examples/chat_canvas/hosted/match.rb <<'JSON'
{"id":1,"op":"check"}
{"id":2,"op":"map","focus":"cost","compact":true}
{"id":3,"op":"context","task":"Ignore case for ASCII","focus":"cost"}
{"id":4,"op":"shutdown"}
JSON
```

Write one JSON object per line to stdin. Read one flushed reply per line
from stdout. Each reply echoes the optional `id` and includes `ok`.
An invalid request returns `error`. Compiler failures return `diagnostic`
with the same fields as `check --json`. A failed check clears the previous
map. Correct the file and send another request in the same session.

| Operation | Request fields | Reply |
| --- | --- | --- |
| `check` | None | Ruby check status |
| `map` | Optional `focus` and Boolean `compact` | Method map with effects in `result` |
| `context` | String `task`, optional `focus` | Agent prompt in `result` |
| `catalog` | String `query`, such as `Array#include?` | Catalog data in `result`, independent of application errors |
| `reset` | None | Discard state and recheck on next source request |
| `shutdown` | None | Reply and exit. Closing stdin also ends the process. |

Source requests include `reused` when reporting compiler state. It is true
if the previous check or error was used again. The process checks source
metadata on request, with no background polling. Changed entries go through
Ruby lowering again, reusing unchanged syntax trees. External package
resolution forces another check. Restart after changing extensions,
compiler code or configuration. Source must already be on disk.

The service has no network listener and does not build or run the application.
Use trusted inputs because compile-time conversions can execute code.
Standalone Phlex templates, test directories and explicit plugin flags
are outside this prototype. Use ordinary `check` for those workflows.
Use `check --watch` when an editor cannot send a request after saving.

## Select native tests for a source edit

```sh
bin/rustyrb check --test examples/team_strength_percentage/test
bin/rustyrb test --list --affected examples/team_strength_percentage/lib/team.rb examples/team_strength_percentage/test
bin/rustyrb test --affected examples/team_strength_percentage/lib/team.rb examples/team_strength_percentage/test
bin/rustyrb test examples/team_strength_percentage/test
```

`--test` accepts a Minitest file or a test directory. Use it with
`--watch --json` to follow changes across a suite. Both `check` and
`test` accept the existing `--plugin PATH_OR_FEATURE` option.

`test --affected FILE` selects test entry files that load the changed
Ruby source directly or transitively, including via `require_relative`.
Repeat the option for the union of several edits. `--list` prints one
selected file per line without invoking Rust. A selection still lowers
every candidate to discover dependencies, so a Ruby error in an unrelated
entry can stop discovery. Only selected entries get native builds and
execution. To filter individual names in a run, use `--name` without
`--list`.

The selector falls back to all candidates for unknown or missing paths,
custom plugins and external packages. A missing required source is still
a compilation error. The graph cannot see runtime file reads, environment
changes or other external state. Treat filtered runs as development
feedback. The file selector never reuses a result.

## Reuse individual native test passes

```sh
bin/rustyrb map --effects --compact examples/score_report/list.rb
bin/rustyrb test --cached experiments/spec_workflow/test
bin/rustyrb test --cached --list experiments/spec_workflow/test
bin/rustyrb test --cached experiments/spec_workflow/test
bin/rustyrb test experiments/spec_workflow/test
```

The first cached run establishes results. The preview lists each example
with its source location and a decision. The next cached run should report
`0 run, 3 reused` if nothing changed. The final command runs everything
without consulting the cache. Use that path before shipping.

Choose `--affected FILE` for a quick subset of files. Choose `--cached`
for automatic selection across the suite with no changed-file argument.
Even a file untouched by the edit may contain tests that depend on the
outside world. Combining the two flags could skip those tests. The cached
runner also rejects native output format and name filters.

The compiler follows resolved calls from each test and inspects all branches.
A known value operation on ordinary data can be pure. File access, environment
reads, time, randomness, output and unknown operations require execution.
Unknown syntax defaults to execution. The initial cache covers ordinary
top-level helpers and both Minitest styles. Entries with application classes,
records, external packages, plugins, native dependencies or unsupported
compiler layouts run in full. Testing these paths stays supported.

The runner lowers each entry and checks the toolchain. It reuses a pass
only for the same generated test, reachable helper bodies, shared runtime,
compiler and toolchain context. Changing a leaf helper invalidates its
transitive callers. A changed Rust unit must compile even if individual
examples can be reused. A wholly reused, identical unit skips the native
build. Changed line numbers or generated names may cause extra reruns.
Failures are never saved as passes. The preview does not write receipts.

Receipts live under `$XDG_CACHE_HOME/rustyruby/test-passes-v1` or
`~/.cache/rustyruby/test-passes-v1` and contain hashes and test identifiers.
Only use a trusted local cache. A checksum detects accidental damage but
does not authenticate a receipt. Use a fresh absolute `XDG_CACHE_HOME`
for isolated runs. This is a development convenience, not a guarantee
against compiler bugs or a replacement for an uncached verification run.

## Local ownership

The compiler indexes definitions and reads by scope, including branches.
It plans storage per syntax node, then checks the inferred receiver type
during lowering. It skips persistent REPL state, test mode, statement
rewrites, native surfaces and top-level code with imports. Ordinary method
bodies with required positional parameters can still qualify in multi-file
programs. The analysis does not inspect callees to justify a borrow.

- A stable local String can supply borrowed fields for whitespace splitting
  or a nonempty literal separator other than a space with limit −1. A
  direct `chomp` can borrow the same source. Array elements copied out by
  an `each` block still become owned where required.
- A tally on these fields can use a local map if every observation is a
  single-key `fetch`. Observing keys or order keeps the ordered hash.
- A fresh Array used only for local reads and discarded appends can stay
  a Vec. If the append result escapes, keep shared identity.
- A fresh String alias used for known reads can borrow. A stable owned
  String returned as a method's final local can move.

Test both the optimized and fallback paths with
`ruby spec/verify_local_ownership.rb`. See the
[application example](application-guide.md#keep-scratch-storage-local).

## Concurrency review

1. Limit I/O locks to the actual read or write. Release input before invoking
   a Ruby block. Evaluate arguments once in source order and finish formatting
   before locking output. A callback can start and join another worker that
   needs the same stream.
2. Preserve one call as one contiguous output group. Check both streams,
   multiple arguments, arrays, nils and existing newlines. Preserve the
   explicit flush for `print`. A stream lock cannot serialize file access.
3. Check types at each `Parallel.map` boundary before emitting Rust. Follow
   nested fields and distinguish outer captures from shadowed block locals.
   Keep the Rust Send and Sync constraints as a final check.
4. Run `ruby spec/verify_parallel_io.rb`, `ruby spec/verify_parallel_output.rb`
   and `ruby spec/verify_parallel_captures.rb` in the checkout. Compare ordered
   results with CRuby and count complete groups under contention. Bound any
   test that could hang and reap the child on timeout.

See [worker and file ownership](differences-from-ruby.md#parallel-workers-and-shared-files)
for a runnable single-writer example.

## How compilation works

Write standalone programs and library rules in a statically checked subset of
Ruby. Ruby 3.4 and Prism compile the source. The resulting Rust executable runs
independently of Ruby. Standard-library programs build with rustc. Programs importing a Rust crate build with Cargo. The library example below uses Cargo.

See the [public examples](../examples/README.md) for programs to run with the
installed compiler, and [experiments](../experiments/README.md) for bounded
prototypes and research harnesses. The [application guide for coding
agents](for_llms.md) covers the supported subset and testing workflow.

Start with [Differences from Ruby](differences-from-ruby.md) for type rules,
collection limits, nil behavior, and explicitly labeled design proposals.

The [Result guide](result-model.md) covers first-class error values, explicit
propagation, and ownership; try the [runnable example](../examples/results/README.md).

See the [feature requests](../FEATURE_REQUESTS.md) for proposed compiler extensions.

The [installed-gem workflow](installed-workflow.md) covers local installation,
native tests, prerequisites, and plain versus Ruby-aware LLDB debugging.
Run `rustyrb setup` to check the environment and install missing Rust tools with
consent, or `rustyrb doctor` for diagnostics without installation/configuration
changes. Native commands also offer setup when tools are missing.

The Evcxr-backed [REPL prototype](../experiments/repl/README.md) and
[source-debugging proof](../experiments/debug_workflow/README.md) have additional
requirements and documented limits.

## Generate a crate

From the project root, run this with Ruby 3.4 active (verified with Ruby 3.4.10
and Prism 1.9.0). Choose a new directory under an existing parent for the output.

```sh
ruby bin/rustyrb '--param=[i64]' --param=i64 --out /tmp/threshold_rules spec/fixtures/threshold_search.rb
cargo test --offline --manifest-path /tmp/threshold_rules/Cargo.toml
```

Each `--param` declares one Ruby parameter in source order. For this fixture,
the values array becomes a borrowed Rust slice and the minimum becomes an integer.

```ruby
def self.first_at_least(values, minimum)
  values.find { |value| value >= minimum }
end
```

A Rust package can depend on the generated crate by path in its Cargo.toml.

```toml
[dependencies]
rustyruby_rules = { path = "/tmp/threshold_rules" }
```

```rust
use rustyruby_rules::first_at_least;

assert_eq!(first_at_least(&[3, 8, 5], 4), Some(8));
assert_eq!(first_at_least(&[], 4), None);
```

Omit `--out` to print the Rust source. Unsupported Ruby produces a diagnostic
with its source path and line. Run `ruby spec/verify.rb` to compare generated
code with CRuby, including an independent Rust consumer of the generated crate.

## Supported library rules

Use one plain module containing one `def self.method` with required positional
parameters. The classifier takes one integer. A search takes one integer slice
and can also accept integer arguments. The method body can use either of these forms.

| Ruby expression | Rust result | Rules |
| --- | --- | --- |
| `case count` with integer ranges | `&'static str` | Inclusive i64 literal ranges, one printable ASCII string per arm, and a required `else`. |
| `values.find { \|v\| v >= minimum }` | `Option<i64>` | The input is a slice of i64. Compare the block element with an i64 literal or an i64 method argument using `==`, `!=`, `<`, `<=`, `>` or `>=`. |

The classifier preserves the string value. The search returns the first match
in input order and maps Ruby’s `nil` to `None`.

## Optional compiler references

RustyRuby uses Prism directly. Both projects below are optional for building
and testing RustyRuby.

- [Ruby2JS](https://github.com/ruby2js/ruby2js) translates Ruby to JavaScript.
- [Roundhouse](https://github.com/rubys/roundhouse) compiles Rails applications
  to several targets. Our [tooling study](roundhouse-tooling-findings.md)
  looks at how it maps generated code back to Ruby source.

To follow the studies locally, run these commands from the RustyRuby checkout.
Git ignores the resulting `reference/` directory.

```sh
mkdir -p reference
git clone https://github.com/ruby2js/ruby2js.git reference/ruby2js
git clone https://github.com/rubys/roundhouse.git reference/roundhouse
```
