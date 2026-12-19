# Ruby idioms: coverage and next increments

This reconciles the [submitted list](studies/ruby-idioms-submitted.md) with the
current compiler. It is a planning inventory, not a measured ranking of Ruby
method usage or a commitment to ship the entire proposed Tier 1 in one release.
Receiver type and execution mode matter: an Array method is not automatically a
Range method, and a native binding's API is not necessarily part of the core.

## Coverage snapshot

| Area | Current bounded core support | Remaining work from the list |
| --- | --- | --- |
| Iteration | Array/Hash `each`, Array, Hash and Range `each_with_index`, Integer `times`/`upto`, bounded Integer Range `each` and `step`. Compiled scripts also have a specialized `STDIN.each_line.with_index`. | Additional sources, general lazy evaluation and wider Range operations. |
| Enumerators and pipelines | [Array cursors, indexing, batches, sliding windows, flat_map, min_by, max_by, grouping and block sums](differences-from-ruby.md#array-enumerators-and-pipelines). | Arbitrary generators, lazy chains, multi-result extrema. |
| Transform | Array and bounded Integer Range `map`, `select`/`filter`, `reject`, `find`/`detect`, `sum` and `count`. Arrays also support `flatten`, `sort_by` and [ranking and selection](differences-from-ruby.md#ranking-and-selecting-array-elements). Hash `sort_by` returns ordered pairs. | Broader element types and argument forms, Range `sort_by`. |
| Accumulate | Array `group_by`, `zip`, [`reduce`/`inject`, `each_with_object`, `tally` and `partition`](differences-from-ruby.md#counting-grouping-and-accumulating) with bounded types and block forms. | Multi-array and block forms of `zip`. |
| Predicates | `empty?` on strings/arrays/hashes; Hash `key?`; Array `include?` for supported scalar types; Boolean-block `any?`/`all?`/`none?`, their Boolean-array no-block forms, Integer `even?`/`odd?`/`zero?`/`positive?`, and `nil?` on optional values and nil. | Wider receiver types and pattern-argument forms. |
| Hash operations | [`merge`, `slice`, `compact`, `transform_keys` and `transform_values`](differences-from-ruby.md#transforming-and-combining-hashes) | In-place key/value transformations and replacement maps for `transform_keys`. |
| Collection mutation | [Array queue operations, deletion, indexed writes and clear](differences-from-ruby.md#mutating-arrays). [Hash merge!, update, deletion, filtering, replacement and store](differences-from-ruby.md#mutating-hashes). | Array slice assignment and wider identity support across helper boundaries. |
| Array cleanup | [`compact`, `compact!`, `filter_map` and optional elements](differences-from-ruby.md#removing-missing-array-entries) | Wider Enumerable receivers and block forms. |
| Missing values | [Typed Hash paths, safe calls, lazy defaults, nil comparisons and scalar display](differences-from-ruby.md#what-nil-does-and-does-not-imply). | Mixed Hash/Array paths and safe calls with blocks. |
| Short-circuiting | [Logical expressions and conditional assignment](differences-from-ruby.md#short-circuit-expressions-and-assignment) on locals, Hash entries, instance variables and accessors. | Array indices. |
| Strings | Interpolation, String `+`/local `+=`, `upcase`/`downcase`/`strip`, String `include?`, Array `join`, `length`, `empty?`, `chars`, `lines`, `chomp`, `to_f`, `rjust`, prefix/suffix tests and removal. `capitalize`, `tr`, `squeeze`, and `split` with whitespace, String or compiled regex separators and optional limits. [String operations](differences-from-ruby.md#string-operations) include literal `sub`/`gsub`, `center`, `ljust`, `to_i` and scalar `to_s`. | Replacement blocks and the block form of `split`. |
| Regex | [Static literals in compiled programs](differences-from-ruby.md#regular-expressions) for `match?`, `=~`, `!~`, `scan`, `sub` and `gsub`. | Dynamic patterns, named captures, replacement blocks and REPL support. |
| Block chains | [`tap`, `then`, `yield_self`](differences-from-ruby.md#passing-a-value-through-a-block) with an explicit parameter. | Enumerator forms and broader block parameter forms. |
| Method blocks | [`yield`, `block_given?`, named block calls and forwarding](differences-from-ruby.md#yielding-and-forwarding-blocks). | Escaping Procs and nonlocal control flow. |
| Control flow | Boolean conditions, if/elsif/else/unless, modifiers, while/until, no-value `next`, helper returns, [subject `case/when`, `loop` and `break`](differences-from-ruby.md#choosing-a-branch-and-leaving-a-loop). [Typed `case/in` and Boolean patterns](differences-from-ruby.md#matching-structured-values), exhaustive Result matching, and [local destructuring](differences-from-ruby.md#destructuring-local-variables). | Subjectless case, object deconstruction and breaks in iterator callbacks. Value-producing conditionals have extra limits. |
| Definitions | [Positional defaults and keyword arguments](differences-from-ruby.md#method-arguments-and-records), [mutable classes and memoization](differences-from-ruby.md#mutable-objects-and-memoization), static module includes, immutable Data and mutable Struct records with keyword constructors. | Computed defaults, splats and general module namespaces. |
| I/O/inspection | `puts`, `warn`, `p`, `pp`; compiled scripts support ARGV, [`print`, bare `gets`, File.write, File.exist?, File.readlines and Dir.glob](differences-from-ruby.md#text-files-and-terminal-input), explicit STDIN reads and File.read/join. File.read_result returns a native Result. | ARGF, recursive globs and broader file APIs. `p`/`pp` currently accept zero or one value. |
| Numbers | [Integer and Float helpers](differences-from-ruby.md#numeric-helpers): `abs`, `clamp`, `between?`, `floor`, `ceil`. | Mixed-type bounds, `divmod` and more rounding modes. |
| Time and other libraries | [Time and Date arithmetic](differences-from-ruby.md#times-and-calendar-dates), monotonic timing, [random draws](differences-from-ruby.md#random-draws), [sets](differences-from-ruby.md#sets), [ENV.fetch and JSON generation](differences-from-ruby.md#environment-settings-and-json), parsing and typed JSON access. | Duration helpers, range-based random draws and broader library APIs. |

Consult the [REPL inventory](../experiments/repl/README.md#ruby-feature-inventory)
and [application guide](for_llms.md) for exact argument/type restrictions. Some
compiled-program forms remain outside the REPL's accepted nodes/constants/imports.

## Changes since the submitted list

- Bounded integer ranges, String `+`, integer modulo, typed empty hashes, and typed
  nested hashes work. The text-processing batch (local String `+=`, transforms,
  substring testing, and String-array join) now works. Broader Enumerable chains remain gaps.
- Result values, exhaustive Ok/Err matching, explicit `.value!` propagation, and
  native IO errors work. Broad rescue remains deferred; do not replace this model
  with implicit propagation or generic exception boxing.
- `p`/`pp` now support inspected returns, pretty nesting, and terminal colors, with
  plain deterministic piped output. Inspection uses the compiler's formatter,
  not arbitrary Ruby `inspect` or `pretty_print` overrides.
- Completion, source-facing diagnostics, and concise runtime failures are implemented.
  Submitted-source syntax highlighting remains a separate REPL polish item.

## Recommended next batches

The text, iteration, aggregation and initial Array ranking batches are implemented.
Remaining items are proposals, not release commitments.

1. **Text work shipped:** local String `+=`, `upcase`, `downcase`, `strip`, String
   `include?`, and `Array<String>#join`. See [vault labels](../examples/programs/vault_labels.rb) for substitution, padding and conversions.
2. **Iteration shipped:** Array `each_with_index`, Integer `times`, and `upto`.
   Verified direct/alias appends, empty/negative bounds, endpoint overflow avoidance,
   binding behavior, evaluation order, and return values. Bounded Integer ranges also support signed `step` and
   [Enumerable chains](differences-from-ruby.md#bounded-integer-ranges).
3. **Aggregation and predicates shipped:** numeric `sum`, `count`, Boolean-block
   `any?`/`all?`/`none?`, and the four Integer predicates. Empty/overflow/float
   differences are documented. The [top scores example](../examples/programs/top_scores.rb) combines
   `filter`, `uniq`, `sort`, `reverse`, and `take`. `first`, `last`, `min`, and `max` return optional values.
4. **Accumulators:** The [crew report](../examples/programs/crew_report.rb)
   uses `tally`, `partition`, `reduce` and `each_with_object`. The [crew manifest](../examples/programs/crew_manifest.rb)
   uses `zip` with an optional second value when the other array is shorter.
5. **Wider surface:** [Crew badges](../examples/programs/crew_badges.rb) combines
   typed `&:method` shorthand, `case/when` and `loop`. Further Range methods,
   filesystem operations and data libraries remain open.

Small runnable applications should determine priorities within these batches.
The submitted Tier 1 is several compiler/stdlib increments, not one small patch.

## Semantics to settle rather than translate mechanically

- Rust iterators can eliminate adapter overhead, but mapping may allocate a Vec,
  sorting does work, grouping allocates, and hash sharing has a runtime cost.
  Do not describe these operations as universally “no runtime cost.” Fusing eager
  Ruby chains into lazy iterators can also change observable side-effect order.
- Define Ruby-compatible whitespace and Unicode behavior before mapping `strip`
  or case conversion directly to a Rust method. Keep literal substitution
  separate from regular-expression matching and capture groups.
- Permissive `to_i` parsing uses checked signed 64-bit arithmetic.
  Checked parsing/Result alternatives must remain distinguishable.
- Wall-clock `Time.now` is useful for timestamps. Elapsed durations should use a
  monotonic clock; that does not require imitating every Ruby Time behavior.
- Keep Boolean-only conditions as the intended direction. The existing legacy
  optional-local truthiness exception is documented migration work, not approval
  to add assignment-based truthiness or `or`-based unwrapping.
- Preserve the distinction between `&.` (skips nil) and `||` (falls back on nil or false).
- `Hash.of(...)` already parses as Ruby method-call syntax. Running it under CRuby
  requires a compatibility implementation. Moving a type hint into a comment does
  not, by itself, make runtime semantics compatible.
- Dynamic class reopening, method_missing/eval/send, arbitrary heterogeneous values,
  full Symbol APIs, and arbitrary-precision integers remain separate decisions.

The Ruby2JS comparisons in the submitted note are research leads, not claims this
roadmap independently verified. RustyRuby already has conversion/native-binding
extension mechanisms; inspect those before introducing another filter system.

## Acceptance rule for each increment

Specify receiver types, argument/block forms, empty/missing/error behavior, mutation
and ownership, and evaluation order. Compare with CRuby where semantics are intended
to match. Exercise REPL persistence separately, add completion entries, and update
[Differences from Ruby](differences-from-ruby.md) when behavior deliberately differs.
