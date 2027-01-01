# Find callers before changing a method

For ordinary Ruby or the compiler itself, use
[`map --source`](developer-tools.md#navigate-the-compiler-itself).
It returns lexical candidates with explicit uncertainty. The default
mode below checks a RustyRuby application and resolves calls during lowering.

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

## Limit the output

Start with `--compact` for a sorted index. Each line has a method ID and
its definition location. Use JSON for file names containing spaces.

```sh
bin/rustyrb map --compact examples/chat_canvas/hosted/match.rb
bin/rustyrb map --focus cost examples/chat_canvas/hosted/match.rb
bin/rustyrb map --compact --focus cost examples/chat_canvas/hosted/match.rb
```

The last command prints the method, its direct caller and its direct callee.

```text
cost match.rb:25
match_lines match.rb:51
word_cost match.rb:3
```

`topics` is a sibling of `cost`, so it is outside this view. Focus filters
the output after lowering the full application. It keeps only links between
the selected methods and links from top-level code to those methods. Drop
`--compact` for the signatures and links. Omit `--focus` before treating a
neighbor's caller list as complete.

Use exact, case-sensitive IDs, including the receiver for instance methods.

```sh
bin/rustyrb map --json --focus 'Team#available_hours' examples/team_strength_percentage/team.rb
```

An unknown ID fails with a diagnostic and empty stdout. A bare name refers
only to a top-level helper. The flags can appear in any order before the file.

## Prepare a short agent prompt

Pipe the request into `context`. The command writes the prompt to stdout.
It makes no model calls and does not run the application. As with the
method map, use trusted projects and compile-time conversions.

```sh
printf '%s\n' 'Ignore case in ASCII searches and handle a leading minus.' |
  bin/rustyrb context --focus cost examples/chat_canvas/hosted/match.rb
```

The instructions at the start stay identical across tasks. The entry path,
optional focus ID, request, compact method locations and catalog notes
follow them. Use a consistent relative path from your application root.
Without a focus the index includes all supported definitions. To inspect
a neighborhood with signatures and links use `map --focus`.

The selector reads the request text. It gives explicit detailed IDs such
as `Hash#fetch` priority, then looks for operations such as deduplication,
a missing key, a substring or a case-insensitive comparison. At most two
distinct notes appear. No match adds no notes. This is a small set of
English cues. It can miss a relevant method or suggest one you do not need.
Check the exact call with `rustyrb check`.

A stable prefix can help a client reuse input. Other instructions, the
working directory and the provider's cache policy can affect cache hits.
The command does not control those layers.

## Inspect inferred effects

```sh
bin/rustyrb map --effects --compact examples/score_report/list.rb
bin/rustyrb map --json --effects --focus classify examples/score_report/list.rb
```

Each row gains an `effects` array in JSON or a bracketed label in text.
An empty array displays as `pure`. The compiler follows resolved helpers
transitively, including calls outside the focused display. Both branches
of a conditional count. For example, `classify` and `qualifies?` use
ordinary values, while `read_scores` can read stdin and emit warnings.
Effects name broad categories, not access permissions. Unknown syntax,
unresolved operations and the separate search-only lowering can show
`unknown`. A method label alone cannot authorize reuse. See
[the test cache](compiler-guide.md#reuse-individual-native-test-passes).

## Reading JSON version 1

With `--focus` the JSON object includes the selected ID in `focus`.
With `--compact` it is minified and contains `version`, `entry`, `compact: true`,
optional `focus`, and `methods` with just `id`, `file` and `line`.

The default object has `version`, `entry` (the entry basename), `coverage`, `callees`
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
