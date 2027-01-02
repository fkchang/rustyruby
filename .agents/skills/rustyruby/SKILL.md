---
name: rustyruby
description: Write, port, test, or debug an application targeting RustyRuby (rustyrb), including Ruby-to-Rust translation and native bindings. Use for the statically checked Ruby dialect, not ordinary Ruby or Rust projects.
---

# Write RustyRuby applications

Use the app's pinned compiler when available. In the compiler checkout substitute
`bin/rustyrb` for `rustyrb`. Start with `rustyrb --version` and `rustyrb doctor`.
The compiler needs Ruby 3.4+, Rust and a linker. Setup can install tools.
For the matching language guide, locate the installed files with
`gem contents rustyruby | grep '/docs/'`. In the checkout read the relevant
section of `docs/differences-from-ruby.md` or `docs/for_llms.md`.

## Ask the compiler a specific question

Keep the project's usual check command. If the pinned CLI lists these
commands in `--help`, use `rustyrb COMMAND --help` for examples and limits.
See `docs/developer-tools.md` for replay and allocation examples.

- Skip discovery when the edit is clear. Otherwise try `rustyrb find TERM lib`,
  `rustyrb show ID lib --sig` or `--callers`. For a built-in, try
  `rustyrb show 'Hash#fetch' --example`. Use `rustyrb guide` for topic names.
- Locate a method with `rustyrb --format=compact map --focus cost app.rb`.
  Read = as the focus, < as caller, > as callee and <> as both.
  Put --format=human before the command for full text. Omit
  `--focus cost` to discover IDs. Inspect source before editing. No callers
  in the map does not establish dead code. For compiler development use
  `rustyrb --format=compact map --source --focus RustyRuby::Commands.run lib/rustyruby`.
  Source edges are lexical candidates. Keep uncertain calls unresolved.
- Look up an unfamiliar call with `rustyrb catalog 'Array#include?'`.
  For Ruby-level diagnostics use `rustyrb check --json app.rb`. A native
  build already performs that check.
- For authorized application edits, `rustyrb verify --repair app.rb --tests test`
  builds once on clean input and tries fixes only after an eligible rejection.
  Omit `--repair` to keep sources unchanged. Inspect edits and run the app
  separately to check behavior. Preview via `rustyrb repair app.rb` if unsure.
- For deterministic one-row-in, one-row-out filters, use `rustyrb parity
  --input rows.txt app.rb`. Preserve failing input before changing code.
  For a hot native test use `assert_allocations(0) { ... }` around the
  operation after setup. See `docs/developer-tools.md` for limits.
- During iteration choose `rustyrb test --affected lib/rules.rb test` for
  changed source files or `rustyrb test --cached test` for automatic reuse.
  Keep the final suite uncached. See `docs/agent-development.md` for evidence.

## Design the types before writing the body

For new application methods, decide the argument and result types up front,
including collection elements and missing values. Write known contracts as
inline RBS above the method, especially at public boundaries and in hot paths.
Use the rbs 4.x gem for annotated applications (add it to the bundle when
using Bundler). Keep comments directly above the definition. For example,

```ruby
# @rbs (Array[Integer]) -> Integer
# @rustyruby borrow: values
def total(values)
  values.sum
end

puts total([])
```

Prefer required positional parameters. Use Integer, Float, String, Symbol,
bool, Array[T], Hash[K, V] and T? for an actual optional value. Signatures
are checked exactly and can type empty inputs. Leave unsupported methods
unannotated, including keyword, block and constructor signatures. Check
the emitted signature with `rustyrb emit --pretty app.rb` and test edge cases.

Decide which values are read, mutated, shared, returned or stored. Keep
scratch data local and avoid unnecessary copies. Preserve observable aliases.
Use the optional borrow directive for direct, read-only observations such
as array sum or length. It rejects forwarding, storing, returning, mutating
and capturing the parameter. Omit the directive for uses the verifier
cannot prove. Borrowing and local storage optimizations also run without
annotations. See the type and ownership section of `docs/application-guide.md`.

## Plan worker boundaries

For `Parallel.map`, pass plain values or Data whose fields are all safe to
share. Build mutable state inside each worker. Return results and combine
them after the map in input order. When an ownership error names a captured
Hash, extract the needed values before dispatch. A borrow comment cannot
make mutable storage thread-safe.

Use one `print`, `puts` or `warn` call per related group. Distinct calls,
streams and processes can interleave. Give stdin one reader and each file
one writer. Concurrent `File.write` calls can mix or truncate data. See
`docs/differences-from-ruby.md` under Parallel workers and shared files.
For changes to the compiler, follow `docs/compiler-guide.md` under Concurrency
review and run the parallel I/O and capture tests.

## Pick the right layer

- Keep application logic in the supported Ruby dialect. Prefer explicit
  collection types for empty containers and guard optional lookups with
  `nil?`, `&.`, `fetch` or a compatible fallback. Respect the difference
  between missing, false and empty values. Test integer and Unicode boundaries.
- Use the resource generator for a shared CRUD screen. `rustyrb-resource new
  tasks --example projects` creates a CRuby declaration. From that directory
  run `rustyrb-resource generate --ui tui`, `desktop`, `web` or `all`. Edit the
  declaration and regenerate into a fresh `--out` directory. Test each UI.
- If a missing Ruby method fits an existing conversion hook, use the
  rustyruby-feature skill. For a custom desktop control use
  rustyruby-gpui-component. Keep hand-written Rust behind a binding with
  explicit types. Generated Rust is diagnostic output and will be regenerated.

## Verify behavior

1. Write down the expected result, failure case and any side effects before
   changing the implementation. For shared Ruby semantics, run `ruby app.rb`
   and `rustyrb run app.rb` with identical inputs in isolated working data.
   Compare output, exit status and changes to state. For compiler-only DSLs
   use native expectations instead of running the DSL under CRuby.
2. Use `rustyrb test test` for the native tests. A minimal spec is
   `describe "addition" do; it("adds") { _(2 + 3).must_equal 5 }; end`.
3. Narrow a mismatch with `rustyrb explain app.rb:3`. Inspect
   `rustyrb emit --pretty app.rb` when the mapping is ambiguous. Check for
   extra evaluations, clones, overflow and missing-value handling.
4. Build with `rustyrb build --release app.rb --out program` when shipping.
   Report which inputs were compared and what remains untested. A passing
   build alone cannot prove equivalence with CRuby.
