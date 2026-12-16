# Persistent Ruby prompt over Evcxr

**Question:** Can Evcxr retain native values and class instances across Ruby submissions?
**Status:** Optional-backend prototype. **Reproduce:** Install the specified
Evcxr and Rust components, then run the command below. **Limits:** This prompt
supports scalars, homogeneous arrays/hashes, and one-time ordinary class definitions, and resets state after native failure.

This is the small feasibility prototype: rustyruby compiles Ruby submissions,
while an Evcxr process retains the resulting native values. Earlier statements
are re-analyzed as compiler input, but are not executed again.

It is verified with Evcxr **0.23.0**, Rust **1.98.1**, and Ruby **3.4.10** on
macOS arm64. This process wrapper requires a POSIX environment. It is not an
IRB replacement or a complete interactive implementation of rustyruby.

## Start it

From this checkout, with Ruby 3.4+ active:

```sh
bin/rustyrb repl
```

The installed command is `rustyrb repl`; `ruby2rust repl` remains compatible.
The launcher searches for Evcxr 0.23.x on PATH (including Cargo's bin directory),
then RustyRuby's managed installation under Cargo home, then the development
checkout's `reference/evcxr-tools` directory for a
matching host binary. The ignored research binary is not shipped in the gem.

It first tries the selected Rust toolchain with its matching rust-src component.
Without an explicit selection, it can use another compatible installed toolchain,
preferring the tested 1.98.1 toolchain when a fallback is needed. This selection
applies only to the REPL subprocess: discovery installs nothing, writes no
preferences, and does not change the global Rust default.

Explicit `RUSTUP_TOOLCHAIN`, project toolchain files, and rustup directory overrides
are honored. An incompatible explicit selection produces an actionable error;
it is not silently replaced. The REPL needs Rust 1.98+ and rust-src.

`--evcxr PATH` overrides backend discovery. `RUSTYRB_EVCXR` (or the older
`RUSTYRUBY_EVCXR`) can also select a backend; the flag takes precedence. Use
`--rust-backtrace` when native panic details are needed.

On a machine without the REPL prerequisites, setup offers to install them:

```sh
rustyrb setup
rustyrb repl
```

Setup installs missing Rust sources and builds a pinned Evcxr in its own
directory, preserving other Evcxr installations and global Rust defaults.
Use `--yes` to approve installation unattended, or `--no-repl` for compile-only
setup. See the [installation guide](../../docs/installed-workflow.md). A
[prebuilt Evcxr release](https://github.com/evcxr/evcxr/releases/tag/v0.23.0) is another
option. The launcher validates the backend's reported version before starting it.

## A session

```text
rustyrb> 1 + 1
=> 2
rustyrb> _ * 3
=> 6
rustyrb> puts _
6
=> nil
rustyrb> 2 / 3
=> 0
rustyrb> 2.0 / 3
=> 0.6666666666666666
```

Each successful submission displays its last value after `=>`. `_` refers to the
previous successful result; it begins as `nil` and resets to `nil` with `\reset`.
A frontend rejection preserves it. `puts` works in methods, helpers, and blocks,
including as their last expression, and returns `nil`. Supported values have
Ruby-style inspection; objects display their class and fields. Custom `inspect`
and `to_s` overrides are not dispatched. Integer division rounds down as in Ruby.

The terminal frontend uses **Reline** with Emacs editing: Ctrl-A/Ctrl-E move to
line boundaries, Ctrl-K deletes to the end, and Ctrl-P/Ctrl-N recall history.
History persists across restarts in `$XDG_STATE_HOME/rustyruby/repl-history.jsonl`
(or `~/.local/state/rustyruby/repl-history.jsonl`), retaining 1,000 submissions.
Multiline definitions and collections are stored as whole submissions. Commands
such as `\quit` are excluded. Piped input works without terminal editing.

## Tab completion

Press Tab after a prefix to complete a name from the current session:

```text
rustyrb> score = 12
=> 12
rustyrb> def triple(value)
 ...   value * 3
 ... end
=> :triple
rustyrb> tri<Tab>(sco<Tab>)
```

The last line becomes `triple(score)`. `<Tab>` means pressing the key, not typing
those characters. Class names complete too, e.g. `Wid<Tab>.new` after defining
`Widget`. Supported built-ins currently offered are `puts`, `warn`, `format`,
`Hash`, `Result`, `File`, `IOError`, `p`, `pp`, and `_`; command prefixes such as `\res<Tab>` complete to `\reset`.
Ambiguous prefixes are handled by Reline's normal completion UI.

Only successfully submitted top-level methods, classes, and local assignments
contribute session names. Rejected submissions do not add suggestions. Reset
(including a native-error reset) clears session names; persisted input history
does not restore definitions. Compiler-internal names, method parameters, and
instance methods are excluded from global suggestions. Completion never executes
user expressions, and skips string text and comments.

Receiver completion uses the last committed types:

```text
names.fe<Tab>       # names.fetch, when names is a Hash
numbers.ma<Tab>     # numbers.map, when numbers is an Array
text.ch<Tab>        # chars/chomp choices for a String
counter.va<Tab>     # a declared value reader on your instance
Counter.ne<Tab>     # Counter.new
Hash.o<Tab>         # Hash.of
_.len<Tab>         # _.length, when the last result is a String or Array
```

Pressing Tab directly after `names.` offers the supported hash methods. Built-in
candidates come from a bounded [catalog](../../lib/rustyruby/receiver_methods.rb),
not CRuby introspection. The catalog respects element types: `all?` is offered
only for Boolean arrays; an optional String offers `nil?` and `to_s`, not all
String methods. Type `name&.up` to complete `upcase` on an optional String. Arguments and block restrictions still apply to suggested methods.
Declared instance methods and readers are offered before their first call;
`initialize` is excluded. Suggesting a user-defined method does not validate its
deferred body or supply its required arguments.

This version handles known local variables, `_`, and named class constructors.
It does not infer chained expressions such as `names.fetch(:key).`, literal
receivers, new locals in the submission being edited, or branch-local type
narrowing while you type. Assign an expression to a local and submit it to expose
its inferred type to completion. Native failure/reset clears the receiver types;
a frontend rejection preserves the previous suggestions.

## Inline inspection with p and pp

```ruby
p "hello"       # prints "hello", including quotes; returns the String
p :hello        # prints :hello; returns the Symbol
pp nested_hash  # wraps long nested values with indentation
```

The REPL still echoes the returned value after `=>`, so a `p`/`pp` call can display
both its explicit output and the normal result echo. Use `pp(value); nil` if you
want the final echoed result to be nil instead of another long value.

`pp` uses restrained type colors on an interactive terminal; `NO_COLOR` or
`TERM=dumb` disables them. Terminal width uses a valid `COLUMNS` setting (20–240),
otherwise 80. Piped output is always plain and uses width 80 for deterministic
layout. Long indivisible scalar values can exceed that soft width.

Both functions currently accept **zero or one argument**, with no block. With
no arguments they print nothing and return nil; use separate calls to inspect
several values. No `require "pp"` or awesome-print dependency is needed. Formatting
uses RustyRuby's existing inspection representation, including its documented
limits; custom Ruby inspect/pretty_print overrides are not dispatched.

Inspection as a standalone statement or REPL peek borrows Results:

```ruby
result = Result.of(Integer, String).err("not ready")
p result
pp result
result.err? # still usable
```

Using an inspected Result as an owned expression follows the normal move rules:
`other = p(result)` transfers it to `other`. Direct local assignments such as
`other = p(array)` preserve the existing array alias; helper-boundary/deep identity
still has the ordinary collection limitations. See the
[idiom roadmap](../../docs/ruby-idioms-roadmap.md) for the broader feature list.

## Collections

```text
rustyrb> numbers = [1, 2]
=> [1, 2]
rustyrb> numbers << 3
=> [1, 2, 3]
rustyrb> numbers.map { |n| n * 2 }
=> [2, 4, 6]
rustyrb> _[-1]
=> 6
rustyrb> counts = {apples: 2, pears: 1}
=> {:apples => 2, :pears => 1}
rustyrb> counts[:apples] += 1
=> 3
rustyrb> counts[:missing]
=> nil
```

Arrays and hashes require consistent element, key, and value types. Direct local
aliases share mutations (`other = numbers; other << 4` changes `numbers`). This
does not promise general array identity across helper arguments or class fields.
Hashes now preserve identity through those boundaries, including nested hashes.
Array indexing supports negative indices and returns `nil` when missing; `fetch`
is the definite-value lookup for arithmetic. Defaultless hash lookup is likewise
optional: use `counts.fetch(:apples)` when a numeric result is required.
`Hash.new` is equivalent to `{}`; `Hash.new(0)` supplies a numeric default. Untyped empty collections must be
populated in the same submission, e.g. `items = []; items << 1`. Already typed
locals can be rebound to empty collections. Single-index assignment can
replace an element or append at the end. Gaps require optional elements. Collection transformations and iteration use the existing compiler's
supported operations; arbitrary Ruby collection APIs are not implied.

### Building a hash across submissions

Use an explicit type to start empty and populate later:

```ruby
h = Hash.of(Symbol, String).new  # => {}
h[:a] = "one"                 # later submission
h[:b] = "two"

stats = Hash.of(String, Hash.of(Symbol, Integer)).new
stats["alice"] = {}            # inner types come from the outer declaration
stats.fetch("alice")[:wins] = 3
row = stats.fetch("alice")
row[:wins] += 1                # updates the inner hash in stats
```

Ordinary nested literals also work: `{alice: {wins: 3, losses: 1}}`. Keys and
values must have consistent types at each level. Keys can be String, Symbol, or
Integer; declared values can be String, Symbol, Integer, Float, Boolean, or nested
`Hash.of(...)`. `Boolean` is a type marker, not a CRuby constant. Typed constructors
currently take no default or block. Arrays and arbitrary objects as hash values
remain outside this extension; `Value.wrap` remains a proposal.

Use `fetch` or a nil guard before mutating an optional inner lookup. Hash aliases
share mutation through helpers and class fields too. Rebinding a variable does
not redirect its old aliases. Hash iteration permits updating existing keys but
rejects adding new keys to the hash being iterated; that native error resets the
REPL. The current shared hash storage is single-threaded.

Untyped `h = {}` or `h = Hash.new` still needs enough data within its submission to
infer types; `h = Hash.new; h[:a] = "one"` works. See the
[language differences guide](../../docs/differences-from-ruby.md) for the full contract.

### Interpolating entries during iteration

```ruby
stats = {alice: {wins: 3}}
stats.each {|k, v| puts "key: #{k} val: #{v}"}
# key: alice val: {:wins => 3}
```

Symbols interpolate as their names, nil/missing optional values as empty text,
and hashes/arrays using the existing REPL inspection format. `each` still returns
the receiver at the prompt. Formatting is not byte-identical to every Ruby
version: Ruby 3.4 uses `{wins: 3}` where our formatter uses `{:wins => 3}`.

## Aggregation and predicates

```ruby
scores = [72, 91, 85]
scores.sum                                  # => 248
scores.count { |score| score >= 80 }          # => 2
scores.any? { |score| score >= 90 }           # => true
scores.all? { |score| score.positive? }       # => true
scores.none? { |score| score.zero? }          # => true
```

`sum` supports Integer/Float arrays and an optional numeric initializer. Integer
addition is checked; overflow is a native failure and resets the REPL. Float sums
use ordinary left-to-right f64 addition, not Ruby's compensated summation. Typed
Float arrays return `0.0` when empty; Integer arrays return `0`. `[].sum` infers
Integer elements by default, or Float from a Float initializer.

`count` without a block returns the array length; `[].count` is `0`. `count` with
a block evaluates every visited element and requires Boolean results. `any?`,
`all?`, and `none?` short-circuit and also require Boolean block results. Their
blockless forms accept Boolean arrays only. Empty any? is false; empty all? and
none? are true; empty predicate count is zero. Typed empty arrays can use blocks;
an untyped empty local still needs an element type.

Predicate blocks accept zero/one simple parameter and can contain statements
before a final Boolean expression. Appends through an alias are visible to later
iterations; item borrows end before the block runs. Result ownership rules remain
in force. Block return/next/break and pattern/item arguments remain unsupported.
Use `words.sum(&:length)` or `scores.sum(10) { |n| n * 2 }` for a block sum. See [bounded Integer ranges](../../docs/differences-from-ruby.md#bounded-integer-ranges)
for Range-specific forms.

Integer `even?`, `odd?`, `zero?`, and `positive?` take no arguments and return
Boolean, including for negative values. They currently target signed Integers,
not Float/native unsigned values. All new methods are in receiver completion.

## Iteration helpers

```ruby
names = ["Alice", "Bob"]
names.each_with_index { |name, index| puts "#{index}: #{name}" }
3.times { |index| puts index }  # 0, 1, 2; returns 3
2.upto(4) { |number| puts number }  # 2, 3, 4; returns 2
```

On Arrays, `each_with_index` starts at zero and returns the receiver. Direct local assignments and the REPL result preserve its array alias.
The loop releases the item borrow before the body: appending to the same Array,
including through an alias, is supported and later iterations visit appended
items. Rebinding the receiver's local name does not redirect an active iteration.
Shared arrays snapshot one item at a time; nested Array items remain read-only
through that iteration binding. Normal helper/deep-array copy limits
still apply outside direct local aliasing.

`times` and `upto` require signed Integer receivers; `upto` also requires an Integer
limit. Zero/negative times counts and descending upto bounds run no iterations.
The receiver and bound are evaluated once. Inclusive upto safely handles the
largest representable Integer endpoint.

Blocks may omit trailing parameters: zero/one for times/upto and zero/one/two for
Array each_with_index. Range each_with_index requires both parameters.
Simple positional parameters, empty blocks, supported statements,
`next`, and helper returns work. Hash iteration accepts `entries.each_with_index { |(key, value), i| puts "#{i} #{key} #{value}" }`.
[Array Enumerators](../../docs/differences-from-ruby.md#array-enumerators-and-pipelines)
support `next`, `rewind`, `with_index`, `each_slice` and `each_cons`. Try
`cursor = [1, 2, 3].each`, then `cursor.next`, `cursor.map { |n| n * 2 }` and
`cursor.next`. The second call to `next` returns 2. Exhaustion resets the
session. General destructuring, default block parameters and `break` inside
iterator callbacks are unsupported.
Result propagation/move rules remain in force inside the loop.

Try the [crew manifest](../../examples/programs/crew_manifest.rb) one line at a time:

```ruby
vaults = [[7, 12], [21]].flatten
vaults.join(" -> ")
vaults.zip(["Rusty", "Linus"])
```

## Text-processing chains

```ruby
names = [" alice ", "BOB", " carol "]
clean = names.map { |name| name.strip.downcase }
badges = names.map(&:strip).reject(&:empty?).map(&:upcase)
selected = clean.select { |name| name.include?("a") }
message = "Selected: "
message += selected.join(", ")
# => "Selected: alice, carol"
```

Try `"007 doors".to_i`, `"Crew".center(10, "=")` or
`[7, 12, 21].map(&:to_s).join(" / ")`. The
[vault labels example](../../examples/programs/vault_labels.rb) also uses
`sub`, `gsub` and `ljust`.

String transformations are nonmutating; `+=` preserves earlier aliases when the
local is rebound. `upcase`/`downcase`/`strip` take no options; `include?` takes one
String. Join accepts a String separator or
no argument for `""`. `[].join` works through contextual String-element inference.
The [differences guide](../../docs/differences-from-ruby.md#string-operations)
records Unicode, whitespace, borrowed-binding, and compound-assignment limits.

## Numbers and timestamps

```ruby
[-4, 3, 27].map { |n| n.clamp(-10, 10) }  # [-4, 3, 10]
(-2.4).floor                              # -3
(-2.4).ceil                               # -2
start = Time.now
deadline = start + 90
deadline - start                          # 90.0
Time.at(-1).to_i                          # -1
```

`Time.now` reads the wall clock. Use compiled scripts for `Time.utc` and
`require "date"`, which need a Cargo dependency. The
[shift clock example](../../examples/programs/shift_clock.rb) shows the
difference between seconds and calendar days.

## Terminal and file I/O

Use `ENV.fetch("RUSTYRB_CREW_CITY", "Las Vegas")` to read a String setting
with a fallback. An empty value stays empty. Try the
[dispatch note](../../examples/programs/dispatch_note.rb) as a compiled
script to serialize the result with `JSON.generate`.

Use `Set.new(["Rusty", "Linus", "Rusty"])` or `[7, 12, 7].to_set` directly
in the REPL. Run the [crew draw](../../examples/programs/crew_draw.rb) as
a compiled script for `rand`, `sample` and `shuffle`.

`print("Vault ", 7)` writes `Vault 7` without a newline, so the REPL's
`=> nil` can appear on the same line. Run scripts that call `gets` from
the command line. The REPL reserves stdin for your next submission.

Try `Dir.glob("*.rb")` to list Ruby files in the current directory.
`File.exist?(path)` tests a path and `File.readlines(path, chomp: true)`
returns the lines without their endings. `File.write(path, text)` replaces
the file and returns the byte count. See the [vault log example](../../examples/programs/vault_log.rb).

## Result values

```ruby
outcome = Result.of(Integer, String).err("not ready")
outcome.err? # => true; borrows
outcome      # => Err("not ready"); display borrows

case outcome
in Ok(value)
  puts value
in Err(error)
  puts error
end
```

The match consumes `outcome`; using it again is a frontend ownership error. Err is
ordinary data and does not reset the session. Assigning a Result to another local
moves it. `_` names the same stored Result without requiring Clone; rebinding a
named variable does not redirect the old `_` during the current submission.

`File.read_result(path)` returns `Result.of(String, IOError)` with a native Rust
error payload. `error.message` borrows that payload inside an Err arm. Helpers and
instance methods declare `returns Result.of(T, E)` as their first statement, then
use `Ok(...)`, `Err(...)`, and explicit `.value!` to propagate a matching error type.
Top-level `.value!` is rejected; match the Result or use a declared helper.
`.expect("reason")` deliberately panics on Err and therefore resets the REPL.

See [the Result guide](../../docs/result-model.md) for working examples, supported
types, conservative move checks, arm-local bindings, callback restrictions, and
what remains deferred. General rescue is not implemented.

## Ruby feature inventory

See [Differences from Ruby](../../docs/differences-from-ruby.md) for the language
contract, current collection restrictions, and proposed nested-data APIs.

This is the **REPL** surface, not a claim of full Ruby compatibility. The broader
application compiler also supports imports, native bindings, and other features
listed in [the compiler guide](../../docs/for_llms.md). Status below reflects the
current implementation; individual methods retain their type/argument limits.

| Ruby idiom | REPL status and limits |
| --- | --- |
| Integers, floats, strings, booleans, `nil` | Supported; integers are signed 64-bit, floats are Rust `f64`. |
| `"hello #{name}"` | Supports scalars, symbols, nil, arrays, hashes, ranges, and optional values. Collections use REPL inspection formatting; custom `to_s` is not dispatched. |
| `"hello " + name` | Supported for two Strings; operands are evaluated once, left to right, and neither is mutated. |
| Numeric `+`, `-`, `*`, `/`, local `+=`; integer `%` | Supported; integer arithmetic checks overflow, integer division rounds down, and modulo follows the divisor’s sign. Float `%` and string/array `+=` are not supported. |
| Symbol literals and symbol hash keys | Supported as a distinct type; `:a.to_s` returns `"a"`. See representation below. |
| `:a == :a`, `:a != :b` | Equality between Symbols is supported. Dynamic symbols and `"a".to_sym` remain unsupported. |
| Result values | `Result.of(T, E).ok/err`, `returns`, contextual `Ok`/`Err`, exhaustive matching, `.ok?`/`.err?`, `.value!` in declared helpers, and `.expect`. Owned moves differ from ordinary Ruby assignment. |
| [Short-circuit expressions](../../docs/differences-from-ruby.md#short-circuit-expressions-and-assignment) | Try `name = crew[:driver]`, then `name &&= name.strip` and `name ||= "Unassigned"`. Hash entries support both assignments too. |
| [Multiple assignment](../../docs/differences-from-ruby.md#destructuring-local-variables) | Try `pilot, scout = "Grace", "Ada"` and then `pilot, scout = scout, pilot`. A multiple assignment prints nil. Inspect each name separately. |
| [Pattern matching](../../docs/differences-from-ruby.md#matching-structured-values) | Try `[1, 2, 3] in [1, _, *]`. Use `case/in` for named captures and guards. Captures are scoped to the arm. |
| Local variables | Persist across submissions; each named local retains its inferred type. `_` can change type between results. |
| Arrays: literals, `<<`, `[]`, `fetch`, `length`, `empty?` | Supported with homogeneous elements. `[]` handles negative/missing indices; `fetch` requires nonnegative indices. See [indexed writes, push, pop, shift, unshift, delete, delete_at and clear](../../docs/differences-from-ruby.md#mutating-arrays). |
| [Hash mutation](../../docs/differences-from-ruby.md#mutating-hashes) | Try `hours = {grace: 39}`, `hours.merge!(grace: 45)`, then `hours.delete(:grace)`. Also supports `store`, `update`, `replace`, `clear`, `delete_if`, `keep_if` and lazy missing-key blocks. |
| Hash `merge`, `transform_keys`, `transform_values`, `slice`, `compact` | Try `{a: 2, b: nil}.compact.merge(c: 3).transform_keys(&:to_s).slice("c", "a")`. See [ordered Hash operations](../../docs/differences-from-ruby.md#transforming-and-combining-hashes). |
| Hashes: literals, `[]`, `[]=`, `fetch`, `keys`, `values`, `Hash.new`, `Hash.new(0)`, `Hash.of(...).new` | Supported with consistent String/Symbol/Integer keys and scalar or recursively typed hash values. Missing/default lookups and direct aliases are described above. |
| `each`, Array `each_with_index`, Integer `times`/`upto`, `map`, `select`/`filter`, `reject`, `find`/`detect`, `sort_by`, `group_by`, `include?`, `all?` | Implemented for supported collection types. Explicit map/filter blocks use simple parameters and a single expression. |
| Array `compact`, `compact!`, `filter_map` | Try `[1, nil, 2].compact.sum` or `[1, 2, 3].filter_map(&:even?)`. See [nil and false handling](../../docs/differences-from-ruby.md#removing-missing-array-entries). |
| Array `first`, `last`, `min`, `max`, `take`, `reverse`, `sort`, `uniq` | Try `scores.filter(&:positive?).uniq.sort.reverse.take(5)` with an Integer array. See [supported types and optional results](../../docs/differences-from-ruby.md#ranking-and-selecting-array-elements). |
| Array `reduce`/`inject`, `tally`, `partition`, `each_with_object` | Try `scores.tally` or `scores.reduce(0) { \|total, score\| total + score }`. See [supported accumulator forms](../../docs/differences-from-ruby.md#counting-grouping-and-accumulating). |
| Strings: `upcase`, `downcase`, `strip`, `include?`, `length`, `empty?`, `chars`, `lines`, `chomp`, `capitalize`, `tr`, `squeeze`, `split`, `sub`, `gsub`, `center`, `ljust`, `to_i`, `to_s`, prefix/suffix operations; Array `join` | See [supported arguments](../../docs/differences-from-ruby.md#string-operations). Substitution here uses String patterns. `split()` uses whitespace. `split` also accepts `nil` or a String separator and an optional Integer limit. [Regex literals](../../docs/differences-from-ruby.md#regular-expressions) require a compiled program and Cargo. |
| Bounded Integer ranges | Use `..` to include the end or `...` to exclude it. Range variables are reusable. See [Range examples](#ranges-and-modulo). String, Float, beginless and endless ranges are unsupported. |
| [Symbol shorthand](../../docs/differences-from-ruby.md#symbol-shorthand) | Try `names.map(&:strip).reject(&:empty?).map(&:upcase)` with a String array. |
| [Control flow](../../docs/differences-from-ruby.md#choosing-a-branch-and-leaving-a-loop) | Subject `case/when` accepts literal alternatives and bounded Integer ranges. Use `break` in `loop`, `while` and `until`. |
| `if`/`elsif`/`else`, `unless`, `while`/`until`, early helper returns | Implemented with boolean conditions and consistent result types. A conditional used as a value currently requires an `else`; arbitrary Ruby truthiness is not implied. |
| Top-level `def`, ordinary classes, `initialize`, attribute readers and writers, instance methods | [Mutable fields and memoization](../../docs/differences-from-ruby.md#mutable-objects-and-memoization) preserve identity between submissions. Class reopening and inheritance remain unsupported. |
| [Method blocks](../../docs/differences-from-ruby.md#yielding-and-forwarding-blocks) | Try `def apply(x, &fn); fn.call(x); end`, then `apply(4) { \|n\| n * 2 }`. Helpers can also use `yield`, `block_given?` and named block forwarding. |
| `tap`, `then`, `yield_self` | Try `[1].tap { \|a\| a << 2 }.then { \|a\| a.sum }`. |
| `p`, `pp` | Zero/one-value inspection; pp adds nesting and terminal colors. Statements/REPL peeks borrow Results; owned return contexts follow move rules. |
| `puts`, `warn` | Supported in method/block bodies and as nil-valued tail expressions. |
| `require`, native bindings, async | Outside the current REPL surface, even where available in compiled applications. |
| Reflection, dynamic dispatch/metaprogramming, full exception handling | Not implemented as general Ruby mechanisms. |

### Ranges and modulo

```ruby
(0..10).each { |i| puts i }   # 0 through 10
(0...10).each { |i| puts i }  # 0 through 9
(1..100).select(&:even?).map { |n| n * n }.sum  # 171700
(5..1).step(-2) { |i| puts i }  # 5, 3, 1

def divisible_by_3(i)
  i % 3 == 0
end
```

Ranges compile to Rust `RangeInclusive<i64>` or `Range<i64>` values, not arrays.
Endpoints are evaluated once when the range is created. Each iteration uses a
clone of the compact range so it does not consume the original. The REPL displays
the range after iteration and `_` can hold it. `%` uses Ruby's sign rule:
`-5 % 3` is `1`, and `5 % -3` is `-1`. A zero divisor causes a native panic and
therefore resets this prototype's REPL session.

### What `nil` means here

Standalone `nil`, and the return value of `puts`, have a distinct compiler type
that lowers to Rust `()`: the unit value, with no payload. A potentially missing
lookup instead lowers to `Option<T>`: `Some(value)` or `None`. Inspection displays
`None` as `nil` and a present value normally, so the prompt hides that type wrapper.

Try a nested lookup and a lazy fallback at the prompt.

```ruby
crew = {driver: {name: " Rusty "}}
crew.dig(:driver, :name)&.strip&.upcase || "Unassigned"  # => "RUSTY"
crew.dig(:scout, :name)&.strip&.upcase || "Unassigned"   # => "Unassigned"
```

This does not introduce nullable pointers or make every value optional. Ordinary
locals retain one static type: assigning `nil` to a previously inferred Integer
local is rejected. An optional lookup must be handled before numeric use, or use
`fetch` for a definite result. General Ruby truthiness, arbitrary nil/value unions,
and the full NilClass API are not implemented. In particular, bare nil support
does not promise every Ruby expression involving nil will compile.

### Symbol representation and commands

A symbol literal such as `:a` compiles to `R2rSymbol("a")`, where Rust defines:

```rust
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
struct R2rSymbol(&'static str);
```

The wrapper makes symbols distinct from Strings; the text is immutable and lives
for the native program's lifetime. This is not CRuby's global symbol-interning
system, and it does not implement the entire Symbol API. Use `==` and `!=`
to compare two Symbols. Symbols can contain more than one word (`:"two words"`),
although their current REPL inspection needs better quoting for such names.

```text
rustyrb> :a
=> :a
rustyrb> puts :a
a
=> nil
rustyrb> :a.to_s
=> "a"
```

`puts :a` printing `a` matches Ruby. Commands use a backslash: `\rust`,
`\reset`, `\quit`, and `\exit`. Symbols such as `:reset` and `:quit` now
evaluate normally; there are no colon-command aliases.

## Define a class and keep its instances

Enter this class as a multiline submission, then create and use instances:

```ruby
class Counter
  attr_reader :value

  def initialize(value)
    @value = value
  end

  def score
    @value * 2
  end

  def plus(amount)
    @value + amount
  end
end
```

```text
rustyrb> counter = Counter.new(12)
=> #<Counter @value=12>
rustyrb> puts counter.value
12
=> nil
rustyrb> puts counter.score
24
=> nil
rustyrb> other = Counter.new(5)
=> #<Counter @value=5>
rustyrb> puts other.plus(3)
8
=> nil
rustyrb> puts counter.score
24
=> nil
```

Supported classes are defined at top level with a simple name, no superclass, typed
fields, optional `attr_reader`, `attr_writer` and `attr_accessor` declarations, and ordinary instance methods with
[positional and keyword parameters](../../docs/differences-from-ruby.md#method-arguments-and-records). Classes without an initializer also work.
Instances can be passed to helpers, and methods can call other methods on `self`.
The existing compiler infers field types from construction and one argument
signature per method. Later instances must have consistent field types.

For a small read-only record, try entering these lines separately:

```ruby
Agent = Struct.new(:name, :role)
agent = Agent.new("Rusty", "Driver")
agent.role
```

The constructor establishes the field types. Later instances need the same
number and types of arguments.

The REPL emits each generated type once and sends only newly needed method
functions on later calls. Calling another method or introducing another class
does not redefine the earlier type or recreate its instances. Constructor effects
run only when the corresponding construction statement is actually evaluated.

Class reopening, method replacement and inheritance are unsupported.
Typed instance fields can be updated after construction. Reopening/redefinition is rejected before native
execution, leaving the existing instances usable. Use `\reset` to start over with
a changed class. A class may emit no Rust at declaration time because its concrete
field types are not yet known; the first construction supplies them.

- `\rust` shows the generated Rust for the last accepted submission. Unused definitions defer their native implementation until types are known.
- `\reset` starts a new native session and clears compiler history. Prior effects
  are not undone or replayed.
- `\quit` / `\exit`, or EOF, closes the session.
- Multiline definitions continue until the parser sees complete input. Incomplete
  input at EOF is discarded rather than executed.

## Reading diagnostics

Frontend diagnostics distinguish syntax errors, type mismatches, missing-value
checks, and unsupported features. They show the original submission and line,
not the accumulated/generated REPL source:

```text
session:1 (submission 2): Type mismatch: Expected String for hash value, received Integer.
  1 | names[:alice] = 42
```

A non-Boolean ordinary condition explains the required type, and an optional
lookup used in arithmetic explains how to handle the missing value:

```text
Type mismatch: Condition must be Boolean; received Integer.
Use an explicit comparison, such as count != 0.

Missing-value check: Optional<Integer> may be nil; cannot use + before checking it.
Use fetch for a required entry, or bind the lookup to a local and guard it with nil?.
```

`Optional<T>` and `Array<T>` are diagnostic type descriptions, not new declaration
syntax. Hash types use the existing `Hash.of(...)` notation. Argument mismatches
name the parameter and show expected/received types.

If a helper body is first checked on a later call, its diagnostic points to the
original definition's submission and includes the triggering submission number.
Locations survive multiline receiver extraction, `_` rewriting, and Unicode text.
Successful evaluations advance the submission number. Rejections reuse the pending
number; commands/comments do not advance it, and reset starts a fresh sequence.
A frontend rejection preserves values, `_`, and completion metadata.

Native panics now use concise runtime messages. Checked arithmetic and fetch
failures can show original Ruby locations; other panics omit the location. Add
`--rust-backtrace` to the launch command for native details. The reset policy is
unchanged. Rust compilation errors remain backend diagnostics. See
[runtime errors and recovery](../../docs/runtime-errors-and-recovery.md).
The legacy optional-local condition exception is documented in
[Differences from Ruby](../../docs/differences-from-ruby.md#legacy-optional-condition-exception).

## State and failure contract

Assignments, arithmetic, strings, booleans, helpers, classes, and `puts` use the
existing application compiler. Local types must remain consistent. Records,
imports, native bindings, async, method redefinition, and general chained-expression
completion are outside this surface. Unsupported input is rejected;
it does not silently fall back to Ruby execution.

A frontend syntax/type rejection preserves the existing session. Native execution
errors, including a panic, cause a full reset because some effects or mutations
may already have happened. There is no rollback and no automatic replay. The
frontend commits its source history only after a completed native evaluation.

The compiler re-analyzes accumulated Ruby and checks that previously emitted
executable statements remain an identical prefix. It then submits only the new
statements and definitions not already emitted. Previously accepted definitions
must remain unchanged; this keeps live instance types stable. If earlier generated work changes,
the submission is refused. A future full REPL needs a richer incremental compiler
interface; this proof deliberately avoids rewriting the main compiler architecture.

## Transport limitations

The wrapper launches `evcxr --disable-readline --ide-mode`, using its success/failure
markers plus a unique per-cell completion guard. The guard distinguishes a fully
completed cell from a caught panic; Evcxr's success marker alone does not prove
that execution reached the end of the cell.

It uses a private temporary Evcxr configuration/history directory, so a user's
Evcxr prelude is not executed unexpectedly. stdout/stderr are combined for this
prototype and terminal color escapes are stripped. On native failure captured
user output is preserved; `--rust-backtrace` includes native panic details. Protocol control characters U+0091/U+0092
are rejected in source string literals. This is a controlled prototype interface,
not a general-purpose secure protocol for arbitrary Rust or untrusted code.

Each evaluation has a 120-second timeout and a 1 MiB buffered-output limit. A
timeout/output-limit failure resets the session; it cannot undo side effects.
Ctrl-C ends the session and discards native state. The first evaluation can take
longer while Evcxr initializes its compilation environment. No latency guarantee
or production packaging claim is made.

Frontend errors identify original submission lines and excerpts. Tagged runtime
panics also map to Ruby locations; general Rust compiler/stack mapping is deferred. Replacing terminal transport
with an Evcxr library helper remains an option if this prototype proves valuable.

## Verification

```sh
RUSTUP_TOOLCHAIN=1.98.1 RUSTYRUBY_EVCXR=/absolute/path/to/evcxr \
  ruby spec/verify_repl.rb
ruby spec/verify_repl_completion.rb
RUSTUP_TOOLCHAIN=1.98.1 RUSTYRUBY_EVCXR=/absolute/path/to/evcxr \
  ruby spec/verify_repl_diagnostics.rb
RUSTUP_TOOLCHAIN=1.98.1 RUSTYRUBY_EVCXR=/absolute/path/to/evcxr \
  ruby spec/verify_repl_runtime_errors.rb
RUSTUP_TOOLCHAIN=1.98.1 RUSTYRUBY_EVCXR=/absolute/path/to/evcxr \
  ruby spec/verify_results.rb
RUSTUP_TOOLCHAIN=1.98.1 RUSTYRUBY_EVCXR=/absolute/path/to/evcxr \
  ruby spec/verify_repl_classes.rb
RUSTUP_TOOLCHAIN=1.98.1 RUSTYRUBY_EVCXR=/absolute/path/to/evcxr \
  ruby spec/verify_repl_collections.rb
RUSTUP_TOOLCHAIN=1.98.1 RUSTYRUBY_EVCXR=/absolute/path/to/evcxr \
  ruby spec/verify_typed_hashes.rb
RUSTUP_TOOLCHAIN=1.98.1 RUSTYRUBY_EVCXR=/absolute/path/to/evcxr \
  ruby spec/verify_ruby_idioms.rb
```

The checks exercise compiler deltas, persistent locals and helper definitions,
exactly-once output, type/unsupported-input recovery, Unicode, prompt-like user
output, panic reset, explicit reset, incomplete EOF, and an actual PTY session
with multiline input. `verify_repl.rb` requires a real Evcxr executable; it does
not claim an engine test passed when that optional dependency is missing.
The class checks add multiple instances/classes, readers, methods with arguments,
method-to-method calls, helpers receiving objects, empty/default constructors,
constructor effects exactly once, and recovery after rejected reopening, field
type changes, and inheritance. Reset permits a fresh definition with the same name.

Collection checks cover alias mutation, rebinding, optional/default lookups, iteration,
result inspection, `_`, integer division, method-tail `puts`, and rejection recovery.
The PTY check also verifies Emacs editing and history recall after restarting.
