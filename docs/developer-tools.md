# Four compiler workflows for everyday development

Use the project's pinned compiler. In the checkout, replace `rustyrb` with
`bin/rustyrb`. Each command has `--help`. Pick the tool that answers the
current question. No server or agent account is required.

| Question | First command |
|---|---|
| Will this app build? | `rustyrb verify app.rb` |
| Does it agree with Ruby? | `rustyrb parity --input rows.txt app.rb` |
| Did a change introduce a heap allocation? | `rustyrb test --max-allocs 0 test/math_test.rb` |
| Who calls this method in ordinary Ruby? | `rustyrb map --source --focus 'Shop#total' lib` |

## Choose how much to read

Start with the edit if you already know where it belongs. When searching,
ask for one piece of information at a time.

```sh
bin/rustyrb find fetch
bin/rustyrb show 'Hash#fetch' --example
bin/rustyrb find compile_native lib/rustyruby
bin/rustyrb show RustyRuby::Commands.compile_native lib/rustyruby --sig
bin/rustyrb show RustyRuby::Commands.compile_native lib/rustyruby --callers
bin/rustyrb --format=compact map --source --focus RustyRuby::Commands.compile_native lib/rustyruby
bin/rustyrb guide checks
```

**find** matches literal text in names without regard to case. It searches
the built-in catalog and, with a file or directory, local definitions first.
Use a narrower query or add --all for more than 20 results. **show** defaults
to a signature. For a built-in, --example requests a curated example when
available. Supply a path for local Ruby. Choose --sig for declared parameters,
--body for the definition or --callers for candidate callers. Parsing uses
Prism and never runs the source. Dynamic dispatch can be missed. Narrow the
path if an ID is ambiguous. For inferred types on a supported app use
`rustyrb --format=human map --focus METHOD app.rb`. **guide** lists recipe
topics without reading a project.

### Output formats

Put --format=auto, --format=human, --format=compact or --format=json before
the command. The flag overrides RUSTYRB_FORMAT. Auto chooses compact for a
nonempty CODEX_THREAD_ID, CODEX_CI, CLAUDECODE, OPENCODE, CURSOR_AGENT or
GEMINI_CLI other than 0 or false. Other environments keep human output.
Redirection alone leaves the choice unchanged. Set a format explicitly
for scripts or an unrecognized client.

Compact shortens the overview and long help, keeps locations and suggested
edits, and prints failed examples and totals. Use `test --format documentation`
to see passing names or `test --format native` for the Rust runner.
A focused compact map marks the target with =, callers with <, callees with >
and mutual calls with <>. Explicit `map --compact` still gives the old bare
index. Use --format=human for verbose links and unresolved calls.

For map, catalog, check, parity, find, show and guide, --format=json selects
the command's --json data. Existing --json calls retain their schemas.
Build, test and verify return one buffered JSON report with version, command,
ok, status, stdout and stderr. The command's exit status still applies.
Help is text. Use human or compact mode for run, emit and streaming protocols.
Program output, generated source and server messages keep their own formats.

## Build once, repair on rejection

```sh
rustyrb verify app.rb
rustyrb verify --repair app.rb --tests test
rustyrb verify --release app.rb --out ./program
```

`verify` performs the normal native build and removes the temporary
executable. Use a fresh output path with `--out` to keep it. The application
does not run. `--tests` runs the selected native tests **after** the build.
Add `--cached` with `--tests` for local iteration. Run the uncached suite
before shipping.

Without `--repair`, verify leaves sources alone. When edits are authorized,
`--repair` first tries the same build. Only a Ruby rejection with an
eligible edit invokes [the bounded repair loop](compiler-guide.md#repair-a-program-before-running-tests).
It reports edits on stderr and retries the build once. A clean build
skips repair. A rustc, linker or test failure never starts repair.
Edits can remain on disk after native failure. An explicitly requested
output can remain after failed tests. Check exit status and review the diff.
Use `rustyrb repair app.rb` for a preview. Trusted `--plugin PATH` bindings
work without repair and are passed through to tests.

## Find a smaller failing input

For a deterministic line processor, use the same Ruby entry as the
reference or keep a known-good reference separately. The candidate
compiles once. Both executables receive the same batch on stdin, one
newline-terminated row per case. Each must emit exactly one UTF-8 line
per row, exit successfully and leave stderr empty.

```sh
bin/rustyrb parity --seed 4512 --cases 512 examples/agent_tools/normalize.rb
bin/rustyrb parity --generator words --cases 100 word_filter.rb
bin/rustyrb parity --json --oracle reference.rb candidate.rb
bin/rustyrb parity --input rows.txt candidate.rb
```

The default generator supplies comma-separated integers with empty,
single-element, duplicate and boundary cases. The word generator uses
space-separated ASCII and Unicode terms. A UTF-8 input file replaces
generation and uses one row per line. Use synthetic or reviewed inputs.
The first mismatch exits nonzero, reports its one-based row and tries
to reproduce it in isolation. For independent cases the reducer removes
chunks of integers, words or individual characters, then tries zeroes
for integers. It checks the final witness again. A batch-only mismatch
can have no isolated witness. Reductions are bounded and need not be
globally minimal. Crashes are errors, never accepted as a smaller
output mismatch.

To see a real reduction without editing the checkout, from its root run

```sh
dir=$(mktemp -d)
source=examples/agent_tools/normalize.rb
sed 's/uniq.sort/sort/' "$source" > "$dir/candidate.rb"
bin/rustyrb parity --json --oracle "$source" "$dir/candidate.rb"
```

This command intentionally fails. For seed 4512 the reduced row is
`0,0`. The reference emits one zero and the candidate emits two. Keep
the witness with the regression and replay it via `--input`.

Only run trusted programs. Each process has a temporary working directory
and inherits the caller's environment. It can still access the system.
Use paths relative to the script for dependencies. Keep programs free of
external effects because the reducer may run them repeatedly. The
limits are 10,000 rows, 4 MiB per file input or captured output and ten
seconds per program invocation. The timeout excludes compilation.

## Set a native allocation budget

```sh
bin/rustyrb test --max-allocs 0 experiments/spec_workflow/test/rules_spec.rb
bin/rustyrb test examples/agent_tools/lookup_test.rb
```

The CLI limit applies to each entire test body, including setup. For a
hot operation, put setup outside an explicit measured block instead.

```ruby
def present(table, key)
  !table.fetch(key, "").empty?
end

describe "lookup" do
  it "borrows the stored value" do
    table = {1 => "entry"}
    assert_allocations(0) do
      assert present(table, 1)
      refute present(table, 2)
    end
  end
end
```

This is a RustyRuby test assertion. Place it directly in an example or
test method. Use a nonnegative integer literal and a block with no
parameters. It bounds successful-path calls to allocate, allocate zeroed
memory or reallocate. The meter counts requests, not bytes, peak memory
or time. The process-wide counter can include worker allocations.
Avoid background work in tests with tight budgets.

The test runner builds a separate Rust allocator wrapper only when a
budget is present. Generated applications keep their unsafe-code ban.
Use standalone tests without Cargo dependencies. The default reporter
runs examples in separate processes. Native output uses a serial test
runner. Entries with a budget bypass pass reuse. Do not combine the CLI
limit with a block budget, `--cached`, `--list` or `--affected`. Keep
performance measurements separate from these instrumented tests.

## Navigate the compiler itself

```sh
bin/rustyrb map --source --compact lib/rustyruby
bin/rustyrb map --source --compact --focus RustyRuby::Commands.compile_native lib/rustyruby
bin/rustyrb map --source --json --focus 'RustyRuby::Application#call_expr' lib/rustyruby
```

The source mode reads one Ruby file or the `.rb` files in a directory
using Prism. It executes no application code, loads no bindings and does
not follow imports outside that input. Paths are relative to the selected
directory. Use `Owner#method` for instance methods, `Owner.method` for
class methods and bare names for top-level helpers.

These are **lexical candidates**. The index inspects explicit definitions,
simple includes, ordinary singleton methods and bare `module_function`.
It can miss calls through variables, callbacks, dynamic dispatch, generated
methods, load order, inheritance and refinements. Ambiguous declarations
cannot be focused. Full output includes unresolved call names and lines.
Compact mode shows locations only. JSON marks the mode as `source`.

For a supported application, [the normal compiler map](method-map.md)
can resolve typed receivers. Only that mode accepts `--effects`.
Never use a missing source-index edge to skip a test or delete code.
