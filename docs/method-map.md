# Find callers before changing a method

Run the compiler on the same entry file you would pass to `rustyrb run`. It
reads the application's sources and lowers them to Rust in memory. It does
not invoke rustc or run the application. As with `emit`, use trusted projects
because the compiler can load package conversions.

```sh
bin/rustyrb map examples/chat_canvas/hosted/match.rb
bin/rustyrb map --json examples/chat_canvas/hosted/match.rb
```

For example, these two rows show how Red Leader scores a search query.

```text
cost (String, String) -> Integer  match.rb:25
  callers: match_lines  callees: word_cost
match_lines () -> Integer  match.rb:51
  callers: <entry>  callees: cost, topics
```

Start with `cost` to see its immediate callers. Follow `word_cost` to see how
one word is scored. Use `bin/rustyrb explain examples/chat_canvas/hosted/match.rb:25`
to inspect the Rust for the definition.

## Reading JSON version 1

The object has `version`, `entry` (the entry basename), `coverage`, `callees`
(direct calls from top-level code) and `methods`. Each method has this shape.

```json
{
  "id": "cost",
  "file": "match.rb",
  "line": 25,
  "signatures": ["(String, String) -> Integer"],
  "callers": ["match_lines"],
  "callees": ["word_cost"]
}
```

* Paths are relative to the real entry directory. Definition lines start at 1.
  The compiler follows supported literal `require_relative` paths.
* Helpers use bare names. Instance methods use `Owner#method` with the
  resolved receiver type, including methods supplied by a mixin. All
  top-level statements share the caller `<entry>`.
* Methods sort by ID. The three string arrays are sorted and deduplicated.
  Signatures describe argument and result types in compiler diagnostic
  notation. They omit parameter names, keyword labels and block types.
  A declaration can have an inline RBS signature even if its body was never
  compiled. An empty array means the signature is unknown.
* Links cover explicit helper and instance dispatch during lowering. A block
  belongs to its lexical caller. Repeated calls produce one link. No link
  means the compiler observed none. Unused bodies can remain unchecked.
  Implicit operations, inlined constructors, generated accessors, built-ins,
  native implementations and framework callbacks can be absent. This is
  not a dead-code detector or a runtime trace.
* Use a supported script, not a test suite or standalone Phlex template.
  Unsupported calls encountered during compilation, including dynamic
  dispatch, give the normal error on stderr and no partial JSON. The map
  never fills in a target from a matching name alone.

See the [Red Leader checks and replay instructions](engineering/method-map-checks.md).
