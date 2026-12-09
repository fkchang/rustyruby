# Compile, test, and debug a Ruby program

**Question:** Can LLDB stop at Ruby source lines and show scalar locals in a
compiled binary? **Status:** Synchronous proof preserved; further IDE work is
paused. **Reproduce:** Use the commands and isolated verifier below.
**Limits:** The source-map and stepping boundaries are listed at the end.

The working proof is preserved; further IDE integration is on hold by user
decision. See the [resume checkpoint](NEXT_STEPS.md).

This is a synchronous source-debugging prototype, verified with LLDB on macOS
arm64. It uses ordinary Ruby source and a native Rust executable. Ruby 3.4+,
rustc, and LLDB with Python scripting support must be available.

From the repository root:

```sh
ruby experiments/debug_workflow/main.rb
bin/ruby2rust run experiments/debug_workflow/main.rb
ruby experiments/debug_workflow/test/rules_test.rb
bin/ruby2rust test experiments/debug_workflow/test
```

Both programs print `30`; both test runs pass two tests.

## Build and launch the debugger

Choose a new output directory for each build. Existing directories are refused
so a running debug session cannot silently acquire a different executable/map.

```sh
bin/ruby2rust debug-build experiments/debug_workflow/main.rb --out .ruby2rust/debug-example
lldb -s .ruby2rust/debug-example/debug.lldb
```

At the LLDB prompt:

```text
rb-break rules.rb:7
rb-run
rb-locals score
rb-step
rb-locals score
rb-next
rb-next
rb-locals adjusted
rb-continue
```

The breakpoint stops at `adjusted = bonus_for(score)`, and `score` is `12`.
`rb-step` enters `bonus_for` at Ruby line 2. The two `rb-next` commands return
to the caller and advance past its assignment; `adjusted` is then `15`. Continuing
prints `30` and exits. A Ruby line may require no native instructions, so not
every line is a stoppable location.

## Debug one test, including a failure

```sh
bin/ruby2rust debug-build --test experiments/debug_workflow/test/rules_test.rb --out .ruby2rust/debug-test
lldb -s .ruby2rust/debug-test/debug.lldb
```

```text
rb-break rules_test.rb:6
rb-run RulesTest__test_adjusted_score --exact --nocapture
rb-step
rb-locals score
breakpoint disable
rb-continue
```

The native test filter selects one test. Its assertion calls the same compiled
helper as the application. To try a failure, change the expected `30` to `99`,
then build into another new directory. The failure prints the Ruby assertion
location and the native test process exits nonzero. Restore `30` afterward.

For an automated, isolated reproduction of the passing and failing paths:

```sh
ruby experiments/debug_workflow/verify.rb
```

The verifier copies the example into a temporary directory and never changes
this checked-in sample.

## Commands and boundaries

| Command | Behavior |
| --- | --- |
| `rb-break FILE:LINE` | Creates native breakpoints only at locations mapped to that exact Ruby line. Use a quoted absolute path if basenames are ambiguous. |
| `rb-run [ARGS...]` | Launches the executable; arguments also support native test filters. Uses the debugger's working directory. |
| `rb-step` | Steps into a mapped helper, skipping unmapped native callees when possible. |
| `rb-next` | Steps over toward a different mapped location. Returning from a helper can stop on its caller's call line. |
| `rb-where` | Shows the current mapped Ruby line, or identifies an unmapped native stop. |
| `rb-locals [NAME...]` | Shows native locals, removing the compiler's `v_` name prefix. Scalar values are the verified case. |
| `rb-continue` | Continues and reports the next stop or process exit. |

Ordinary LLDB commands remain available: `bt`, `frame select`, `frame variable`,
`breakpoint list`, `breakpoint disable`, `kill`, and `quit`. Native commands do
not perform the adapter's stale-source checks. This is an LLDB command adapter,
not DWARF rewritten to Ruby and not a Debug Adapter Protocol/IDE extension.
Native backtraces still name Rust functions and files. `rb-where` maps the selected
frame; stepping operates on the top frame of the selected stopped thread.

The build retains generated Rust, a versioned line map, source/executable hashes,
the adapter, and LLDB startup commands. On macOS it also retains debug symbols.
The `rb-*` commands refuse changed source or build artifacts; rebuild instead of
debugging mismatched files. Artifacts currently contain absolute paths and are
not relocatable. Keep sources stable while generating a debug build.

This first interface accepts one entry file or one test file, without plugin
flags. Built-in native imports can use Cargo. It preserves the existing compiler's
line-level origins, not expression ranges, source variable lifetimes, or complete
generated-code provenance. It skips generated brace-only lines. It has a bounded
stepping loop and stops at other breakpoints/signals rather than silently
continuing past them. Async stepping, optimized builds, Ruby expression evaluation,
collection pretty-printing, and mixed CRuby/native-extension debugging are not
established by this proof. All native threads are paused during each source step.
