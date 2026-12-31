# Writing applications with rustyruby

Run `rustyrb skills` for the paths to four short guides in the compiler gem.
Use `rustyruby` for application work, `rustyruby-feature` for a local method
binding, `rustyruby-gpui-component` for a desktop component, and
`rustyruby-optimize` for a release benchmark or compiler revisit. In an app,
`rustyrb skills install` copies these into `.agents/skills` on request.

Pipe a task into `rustyrb context --focus METHOD ENTRY.rb` for a reusable
prompt with a compact map and up to two automatically selected catalog notes.
Use a consistent project-relative entry path. [See an example](method-map.md#prepare-a-short-agent-prompt).

Use `rustyrb catalog Array` for method names. Query one method with
`rustyrb catalog --json 'Array#include?'`. Some entries have tested
examples and limits. A missing entry means the catalog has no information.
Check the actual call with the compiler.

When the compiler rejects an idiom, try `rustyrb repair --help`.
Preview with `rustyrb repair ENTRY.rb`. When edits are authorized, run
`rustyrb repair --apply ENTRY.rb` and then verify the diff and native
behavior. An [MCP client](compiler-guide.md#connect-a-local-mcp-client)
can call check, map, catalog, context and repair.

For repeated edits, keep a `rustyrb serve ENTRY.rb` process open and send
one JSON line such as `{"id":1,"op":"check"}` after saving. Review
`diagnostic.repair` only after validating its source hash and original
byte range. [Repair and service protocol](compiler-guide.md#review-a-suggested-repair).

For fast Ruby diagnostics run `rustyrb check --json app.rb` or keep
`rustyrb check --watch --json --test test` open. Preview source-dependent
test files with `rustyrb test --list --affected lib/rules.rb test`. Drop
`--list` to build and run those tests. A Ruby check does not verify native
code or behavior. [Scope and limitations](compiler-guide.md#check-an-edit-before-building).

For repeated edits, `rustyrb test --cached --list test` previews individual
test decisions. Drop `--list` to run changed and uncertain cases, then use
`rustyrb test test` for uncached verification. Use `rustyrb map --effects`
with an entry file to see which dependencies can affect a method.

For a supported application, `rustyrb map --compact ENTRY.rb` lists method IDs
and locations. Use `rustyrb map --focus 'Owner#method' ENTRY.rb` for a
one-hop view with signatures. Neighbors may have additional callers outside
that view. Check the source before editing. See [the map guide](method-map.md).

[Design types and ownership](application-guide.md#design-types-and-ownership)
before implementing a method. Record known signatures with inline RBS, decide
what can escape or mutate, and verify the emitted Rust. Use the rbs 4.x gem for
annotated apps. Place `# @rbs (Array[Integer]) -> Integer` immediately above
a positional helper such as `def total(values)`. Add `# @rustyruby borrow: values`
between them to enforce direct read-only uses such as `values.sum`. Check
empty input and missing values. Keep unsupported signatures unannotated.

[Keep scratch storage local](application-guide.md#keep-scratch-storage-local).
Use normal Ruby split, tally and append operations. Verify storage with
`rustyrb explain`, preserve observable aliases and compare order with CRuby.

Read [Differences from Ruby](differences-from-ruby.md) before assuming a Ruby idiom
is supported. `Hash.of(...).new` and nested typed hashes work; `Value.wrap` remains a proposal.

Use Ruby 3.4+, rustc (edition 2021) and Cargo for crate-backed libraries. Start with an ordinary Ruby entry point. Use the installed rustyrb executable from the application directory. The source checkout uses bin/rustyrb.

```sh
rustyrb setup
rustyrb doctor
ruby main.rb
rustyrb main.rb -- arg1 arg2
./main arg1 arg2
rustyrb run main.rb -- arg1 arg2
rustyrb build --release main.rb --out program
rustyrb emit main.rb
rustyrb explain main.rb lib/rules.rb:3
rustyrb debug-build main.rb --out .rustyruby/debug-session
```

Setup verifies native tools and offers a minimal Rust installation if missing.
`setup --yes` explicitly permits unattended installation; `doctor` never installs
or reconfigures. Native build/run/test commands offer setup on first use in a
terminal, otherwise return actionable instructions. See the
[setup guide](installed-workflow.md) for toolchain selection and platform limits.

`debug-build` requires a new output directory and keeps the executable, Rust
source, source map, and LLDB launcher. Add `--test` for a single Minitest file.
See the [debug workflow](../experiments/debug_workflow/README.md) for Ruby breakpoints,
stepping, scalar locals, stale-source checks, and prototype limitations.

The bare command keeps a binary in the working directory. It refreshes its own output. Use run for a temporary binary. Use build --force only when replacing a known build output.

## A working shape

```ruby
# lib/rules.rb
class Rules
  def initialize(minimum)
    @minimum = minimum
  end

  def passing(scores)
    scores.select { |score| score >= @minimum }
  end
end
```

```ruby
# main.rb
require_relative "lib/rules"
scores = [72, 91, 85]
Rules.new(80).passing(scores).each { |score| puts score }
```

```ruby
# test/rules_spec.rb
require "minitest/autorun"
require_relative "../lib/rules"

describe "Score filtering" do
  describe "at the threshold" do
    it "includes a score equal to the minimum" do
      assert_equal [80], Rules.new(80).passing([79, 80])
    end
  end
end
```

Prefer Minitest::Spec for new tests, using descriptions to organize behavior and
reveal intent. Run `ruby test/rules_spec.rb` and `rustyrb test`; documentation
output is the default. Class-based `Minitest::Test` remains supported. Discovery
includes `*_test.rb`, `test_*.rb`, and `*_spec.rb` under the supplied directory
(default `test`), or explicit paths. Keep setup in each example. Compare both
runtimes with the same working directory, arguments, input, and exit status.
Include boundary values and empty input where meaningful.

Minitest::Spec supports nested literal-string `describe` and `it` blocks, existing
assertions, and `_(value).must_equal expected` / `wont_equal`. Use `test --name TEXT`
to select a literal substring of the full description. Default documentation mode
runs one native process per example; `test --format native` uses the normal Rust
harness. Hooks, `let`, and `subject` are not supported. `test --plugin PATH` enables typed native bindings;
`native_surface` accepts a local Cargo `crate_path:` instead of `version:`.
See [the spec and hand-written Rust examples](../experiments/spec_workflow/README.md).

## Supported starting points

- Local numeric `+=` works at top level, in helpers, and in loops, including as
  a helper's returned expression. It shares ordinary arithmetic's checked integer
  behavior and requires the local's type to remain consistent. Local String `+=`
  also works and preserves rebinding/alias semantics. Array `+=`, attribute `+=`,
  and other local compound operators are not implied by this support.

- Use [typed method blocks](differences-from-ruby.md#yielding-and-forwarding-blocks) with `yield` or a named `&block`. Forward via `other_method(value, &block)`. Keep yield argument types consistent, and guard an optional block with `block_given?`.
- Use literal require_relative statements, top-level methods, ordinary classes with initialize, [typed mutable attributes and memoization](differences-from-ruby.md#mutable-objects-and-memoization), instance methods, and static module includes. Use [positional and keyword parameters](differences-from-ruby.md#method-arguments-and-records) with scalar literal defaults. For an immutable record, use `Badge = Data.define(:label, :level)`; for a mutable one shared by reference, use `Agent = Struct.new(:name, :role)`. Both accept positional or keyword arguments and a `do ... end` block of instance methods. A field that is ever `nil` is Optional; a call on such a field fails at run time only if it is nil. Other Optional values, such as Hash lookups, must be checked before a call. The compiler infers one signature per method. Use `tap` to mutate and keep a receiver, or `then` to return a new value. Use one explicit block parameter. General inheritance is unsupported.
- Interpolation supports scalars, symbols, nil, nested hashes/arrays, ranges, and optional values. Symbols become names, nil/missing values become empty text, and collections use the REPL inspection format. Custom Ruby `to_s`/`inspect` dispatch is not implemented.
- Prefer signed 64-bit integers, booleans, strings, interpolation, checked +, - and *, if/elsif/else, early returns, while/until, and [case/when, loop and break](differences-from-ruby.md#choosing-a-branch-and-leaving-a-loop). Float literals use f64. The application compiler supports String + without mutating operands, [bounded Integer ranges](differences-from-ruby.md#bounded-integer-ranges) with eager map and select, and integer % with Ruby sign semantics. Integer / rounds down; a Float operand selects floating division. Use to_f on strings or integers, and Float#round with a literal precision of 1 through 15. String#to_f accepts decimal prefixes and returns 0.0 for invalid input. Float output can differ from Ruby for scientific notation and infinities. Use Integer(text, 10, exception: false) and guard the result with nil? before arithmetic.
- Use Array, Hash or bounded Integer Range `each_with_index`, Range `step`, Integer `times`, and Integer `upto` with blocks. The index is zero-based; upto includes its limit. Negative/zero times and descending upto are empty. These return their original receiver. Shared-array each_with_index releases item borrows before the body and supports appends through aliases. Use `hash.each_with_index { |(key, value), index| ... }` for ordered entries. Use [local destructuring](differences-from-ruby.md#destructuring-local-variables) for swaps and `first, *rest = values`. Use [typed patterns](differences-from-ruby.md#matching-structured-values) for `case/in` and Boolean `in` tests. Use [Array Enumerators](differences-from-ruby.md#array-enumerators-and-pipelines) for cursors, windows and indexed pipelines. Try `crew.group_by(&:department).transform_values { |members| members.sum(&:hours) }` on typed records. General block parameter destructuring and break in callbacks remain unsupported.
- Arrays support numeric `sum` with an optional numeric initializer, no-block `count`, Boolean-block `count`/`any?`/`all?`/`none?`, and no-block Boolean-array `any?`/`all?`/`none?`. Predicates short-circuit except count. Integer sums/counts check overflow; float sum uses ordinary Rust f64 addition and can differ from Ruby compensated summation. Empty typed Float sums are 0.0, Integer sums/counts 0, any? false, all?/none? true. Predicate blocks must end in Boolean and do not support return/next/break; sum blocks must yield numeric values. Item/pattern arguments are unsupported. Signed Integer predicates even?/odd?/zero?/positive? are available.
- Use [conditional assignments](differences-from-ruby.md#short-circuit-expressions-and-assignment) such as `crew[:driver] ||= "Grace"` or `name &&= name.strip`. Use `&.` when false is meaningful and only nil should skip the call.
- For [optional values](differences-from-ruby.md#what-nil-does-and-does-not-imply), try `crew.dig(:driver, :name)&.strip || "Unassigned"`. Each path step requires a typed Hash. Use `&.to_s` before a String fallback to preserve a recorded false as "false".
- Use `compact` to drop nil readings while preserving false. Use `filter_map` to drop both nil and false block results, as in `crew.filter_map { |person| person.dig(:profile, :name)&.strip }`. See [array cleanup](differences-from-ruby.md#removing-missing-array-entries).
- To mutate shared locals, use [Array queue and index operations](differences-from-ruby.md#mutating-arrays) or [Hash updates](differences-from-ruby.md#mutating-hashes). Use `merge!` to change an existing Hash and `merge` to construct a copy.
- Use [ordered Hash operations](differences-from-ruby.md#transforming-and-combining-hashes) for settings. Try `defaults.merge(changes).transform_keys(&:downcase).compact`, then `settings.transform_values(&:strip).slice("role", "name")`. A missing value can accompany one scalar value type.
- Use homogeneous arrays and hashes. Try length, empty?, each, map, select, reject, find, sort_by, group_by, include?, all?, fetch, keys, values, Hash.new(0), local array append, and local hash indexed assignment. For Array ranking, see [supported types and forms](differences-from-ruby.md#ranking-and-selecting-array-elements). Use simple single-expression blocks or [supported shorthand](differences-from-ruby.md#symbol-shorthand) such as `names.map(&:upcase)` or `scores.filter(&:positive?)`. Prefer fetch(index, default) for arrays. Hash lookups without a default return optional values. Local array aliases share storage. Hash aliases, including nested values and helper arguments, share mutations. Use `Hash.of(Symbol, String).new` for an empty typed hash; values can recursively be `Hash.of(...)`. Other value type markers are String, Symbol, Integer, Float, and Boolean. Typed constructors take no defaults. Nested `[]` lookups remain optional; use fetch or a nil guard before mutation. The shared hash runtime is single-threaded.
- For inspection, `p(value)` prints the inspected value and `pp(value)` adds width-aware nesting and optional terminal colors. Both return the value; zero arguments return nil without printing. Multiple arguments/blocks and custom formatting overrides are unsupported. Standalone/REPL inspection borrows Results, while transferring the returned Result follows move rules.
- Strings support zero-argument `upcase`, `downcase`, and `strip`, plus `include?(String)`. These transformations return new strings. `strip` removes NUL and ASCII whitespace at the ends, not arbitrary Unicode spaces. Case conversion uses locale-independent Unicode mappings; locale/options arguments are unsupported. Use [flatten, zip and join](differences-from-ruby.md#combining-arrays-and-numbering-hash-entries) on typed arrays. A shorter right side of zip yields missing values. Numeric arrays can join directly.
- In compiled programs, use [static regex literals](differences-from-ruby.md#regular-expressions) with `match?`, `=~`, `!~`, `scan`, `sub` and `gsub`. A match offset is optional. The REPL supports String patterns for substitution.
- For [parallel workers](differences-from-ruby.md#parallel-workers-and-shared-files), return plain values in input order. Keep mutable state worker-local. Group related output in one call. Assign one reader to stdin and one writer per shared path. Check [compiler concurrency rules](compiler-guide.md#concurrency-review) when generating Rust.
- For [text I/O](differences-from-ruby.md#text-files-and-terminal-input) use puts, print, warn, ARGV, gets.to_s.chomp, File.readlines(path, chomp: true), File.exist?, File.write, Dir.glob, File.join and __dir__. Bare gets reads stdin in compiled scripts. Use [String operations](differences-from-ruby.md#string-operations) for literal sub/gsub, center/ljust, permissive to_i and scalar to_s. String#rjust(width) pads with spaces. split(",", -1) preserves empty fields. Use a Ruby source location to isolate unsupported calls.
- Use `split()` for whitespace, `split("")` for characters, or `split(separator, limit)` for bounded fields. Compiled programs can also split on supported regex literals. Use `capitalize`, `tr(from, to)` and `squeeze` for UTF-8 text. For a single pass use `text.chars.each` or `text.chars.each_with_index` as a statement. For indexed reads keep `letters = text.chars` local, leave the source stable and use `length`, `empty?`, `fetch` or `[]`. The compiler can avoid allocating every character as a String. `start_with?`, `end_with?`, `delete_prefix`, and `delete_suffix` accept one String argument. `format("%.2f", float)` formats a two-decimal duration. Dynamic `Array#fetch(index)` accepts a nonnegative Integer and checks bounds; negative indices remain outside this subset.
- A boolean `attr_reader` from an ordinary class can be used directly as an `if`, ternary, or loop condition; the referenced field is read once for the condition.
- Use [numeric helpers](differences-from-ruby.md#numeric-helpers) for `abs`, `floor`, `ceil`, `between?` and two-bound `clamp`. Use the same numeric type for both bounds and the receiver.
- Use [Time and Date arithmetic](differences-from-ruby.md#times-and-calendar-dates) for timestamps and calendar days. Time offsets are seconds. Date offsets are days and require `require "date"`.
- `Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)` returns a process-relative monotonic millisecond count in native code. Its epoch differs from CRuby's platform clock; subtract readings from the same process to measure elapsed time.
- Use `ENV.fetch("NAME", "default")` for runtime String settings. For [random draws](differences-from-ruby.md#random-draws), use `rand(n)` with a positive Integer or pass a seeded `Random.new(11)` as `random:` to Array `sample` or `shuffle`. Do not assume CRuby and RustyRuby generate the same sequence.
- Known imports include set (Set.new with a typed array), open3 (Open3.capture2 with separate arguments), parallel (Parallel.map with literal in_threads), json (JSON.parse, fetch and JSON.generate), net/http (GET request construction and headers) and phlex (HTML rendering). A method-level single hash fetch can rescue KeyError with a fallback expression. General exception handling and HTTP transport are incomplete.
- With `require "json"`, a parsed JSON value supports `is_a?(Array/Hash/String/Integer/Float)`, object `key?`, `fetch`, and `length` on arrays, objects, and strings. After a type check, `to_s` extracts a JSON string and `to_i` extracts a signed integer. Invalid JSON and invalid extraction fail rather than returning a default. General rescue of `JSON::ParserError` is not yet supported; parse offline files before entering a native terminal.
- Bundler selects wrappers through the Gemfile. Use require for features declared by a gem's rustyruby.features metadata. Raw rust_import needs a binding. A gem working under CRuby alone does not imply native support. Commit Gemfile.lock and generated rustyruby-locks for packaged apps.
- For a standalone SQLite app, the installed `rustyruby-seaorm` gem supplies `require "rustyruby/sqlite"`. Put static model declarations in `schema.rb` beside the application's Gemfile, then use `Store.run(url) { |db| ... }` and explicit `.await` on database operations. See [the contacts example](../examples/sqlite/README.md). The application needs no schema gem or binding file.
- A trusted native surface binding can register namespaced Rust helper items with `rust_items(source)` before its feature source imports the surface. They are emitted once per surface path. An additional crate dependency may declare `features: ["name"]` alongside `version:`; requirements for a shared crate must currently match exactly rather than merging feature sets. The process-stream package shows this pattern without an application-specific compiler entry point.

## Reporting a gap

REPL frontend errors now include original submission lines/excerpts and explicit
syntax/type/missing-value/unsupported-feature categories. Prefer the expected and
received types to guessing from generated Rust. A deferred helper may point back
to its definition and name the triggering submission. Preserve that context in
bug reports. Native panics use concise runtime messages (source-mapped for tagged checks), with
`--rust-backtrace` for native details. They still reset the REPL. See
[runtime errors and recovery](runtime-errors-and-recovery.md); general rescue
remains deferred. [Core Result](result-model.md) is implemented:
use `Result.of(T, E).ok/err`, a first-statement `returns Result.of(T, E)` declaration,
`Ok`/`Err` constructors in that context, `.value!` inside declared helpers, and
exhaustive `case/in` matching. `File.read_result` returns `Result.of(String, IOError)`
with a concrete native error. Assignment/matching/propagation consume Results;
predicates/display borrow. Consult the guide for move and callback limits.


Try the simplest natural Ruby version first. Keep a small failing Ruby example, the command, the diagnostic, the expected CRuby behavior, and any workaround. Mark behavioral differences explicitly. Application acceptance tests should run with an installed compiler. Keep compiler changes upstream. For a requested app-local extension, generate a checked bundle with `rustyrb new-ruby-feature NAME` or `rustyrb new-gpui-kit-component NAME` and edit its source files. Generated Rust output is disposable. If a workaround changes behavior, report the gap so it can be fixed in the compiler.
