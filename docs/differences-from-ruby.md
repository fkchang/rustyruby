# Differences from Ruby

This guide is for people and coding agents moving Ruby code to rustyruby.
Ruby syntax does not imply Ruby runtime semantics: rustyruby compiles a supported,
statically checked subset into Rust. Unsupported Ruby does not fall back to CRuby.

**Status matters:** “Current” describes implemented behavior; “limitation” describes
something the compiler does not yet handle; “proposal” is a recommendation, not
available syntax or an accepted implementation commitment. Examples marked **PROPOSED**, including `Value.wrap`, must not be used in
application code yet. `Hash.of(...).new` and typed nesting are implemented.

For the supported application surface, see [the application guide](for_llms.md).
The [REPL inventory](../experiments/repl/README.md#ruby-feature-inventory) separately
records interactive limits. Bindings may support features absent from the REPL.

## The differences you are most likely to encounter

| Area | Ruby expectation | rustyruby today | Status / action |
| --- | --- | --- | --- |
| Conditions | Everything except `false` and `nil` is truthy. | Ordinary conditions require booleans; an older optional-local `if`/`unless` exception remains. | Boolean-only is the intended direction. Use explicit comparisons/predicates; see the legacy exception below. |
| Local types | A local can hold an integer, then a string or nil. | A named local retains its inferred type. | Static typing. Return or bind a separately named value when its type differs. REPL `_` is a special, versioned result binding. |
| Integers | Ruby integers grow beyond machine-word size. | Ordinary integers are signed 64-bit; supported arithmetic checks overflow. | Representation difference. Do not assume arbitrary precision. |
| Arrays | Elements can mix unrelated types. | Elements have one inferred type. | Static typing; implicit dynamic boxing is not implemented. |
| Hashes | Keys and values can mix unrelated types and contain objects. | One key type and one value type. Keys: String, Symbol, or Integer. Values: String, Symbol, Boolean, Integer, Float, or recursively typed hashes. | Array/object-valued literals remain a compiler limitation, not a Rust restriction. |
| Nested hashes | Ordinary hash values can themselves be hashes. | Hash-valued entries work with consistent recursive types; array/object-valued entries remain restricted. | Use literals or `Hash.of` for hash nesting. |
| Empty REPL collections | Create now; decide contents later. | Types must be established before the submission is committed. | Use `Hash.of(KeyType, ValueType).new` when inference has no entries. |
| Missing values | `nil` is an ordinary Ruby object accepted in many contexts. | Bare nil lowers to Rust unit; potentially missing lookups use `Option<T>`. | No general nil/value union or full NilClass API; see below. |
| Aliasing and mutation | Assigning a collection usually creates another reference to the same object. | Hashes share storage through assignments, nested fetches, helpers, and class fields. Direct local array aliases share storage, but array/helper/field identity has separate limits. | Hash identity is preserved; this does not imply general Ruby object identity or cyclic/heterogeneous graphs. |
| Inline contracts | CRuby ignores the comments. | [Inline RBS and borrow checks](application-guide.md#design-types-and-ownership) constrain positional methods. | Optional rbs 4.x gem. |
| Methods | A method can accept many unrelated argument types at different calls. | One inferred argument signature per method. | Current limitation; dynamic dispatch and overloading are not implied. |
| Ordinary classes | Reopening, inheritance, and field setters are normal. | Ordinary classes support typed fields, readers, writers and [memoization](#mutable-objects-and-memoization). Reopening and general inheritance remain unsupported. | Current limitation. REPL class changes require a reset. |
| Symbols | Full Symbol API, interning, dynamic creation, and object identity. | A distinct Rust wrapper over static text. Literals, supported hash keys, `to_s`, `==` and `!=` between Symbols work. | Conversion from String with `to_sym` and ordering comparisons remain unsupported. |
| Result values | Failures commonly raise exceptions; assignment leaves both names usable. | Results are ordinary Ok/Err values. Assignment/matching/value! consume them; predicates and display borrow. | Major departure: see the [Result guide](result-model.md). General rescue is deferred. |
| Exceptions | Many failures can be rescued dynamically. | General Ruby exception handling is incomplete; native panics are possible. | Do not assume `rescue` catches every native failure. A native REPL failure resets the session. |
| Libraries | A gem installed for CRuby can generally be required. | A library needs supported Ruby source, a declared rustyruby feature, or a native binding. | Installed does not mean compilable. The current REPL rejects imports. |

Operators are not uniformly missing: String `+`, string interpolation, numeric
arithmetic, integer `%`, and bounded integer range `each` are implemented.
Integer division rounds down, and `%` follows the divisor's sign, as in Ruby.
Local String `+=`, `upcase`/`downcase`/`strip`, String `include?`, and bounded
Array<String> `join` are implemented. Float `%` and the full Range/Enumerable APIs
remain incomplete.

## Look up a method

```sh
rustyrb catalog
rustyrb catalog Array
rustyrb catalog 'Array#include?'
rustyrb catalog --json 'Hash#[]'
rustyrb catalog 'String#[]'
```

The index takes method names from the REPL completion tables for common
receiver types and adds indexing and assignment operators. It is a subset.
For example, some operations on an integer array do not work on an array
of records. A detailed lookup can give one signature, limits and a runnable
example. JSON version 1 uses null for missing details. An explicitly
unsupported form has `supported: false`. An unindexed name gives a diagnostic
and a nonzero exit. Plugin and application methods are outside this index.
Use `rustyrb check` to verify your own calls.

### Empty arrays and hashes

```ruby
seen = []
scores = {}
["Ada", "Cy", "Ada"].each do |name|
  next if seen.include?(name)
  seen << name
  previous = scores[name]
  scores[name] = 1 if previous.nil?
end
puts seen.length
puts scores.fetch("Cy")
```

The compiler can learn the element type from the argument to `include?`
or a later append in the same scope. A later assignment can also establish
the value type of an earlier hash lookup. An empty local hash with
`fetch(key, default)` can use a simple typed fallback. A hash can hold
consistent Data records with scalar fields. A missing key still returns
nil for an ordinary hash without a default.

The compiler examines literals, known local values and direct record fields.
It never runs or moves the later write. Rebinding the collection and entering
another method or block limit this analysis. Conflicting element types
are rejected. For ambiguous cases, use an inline RBS parameter contract
or a supported typed hash constructor such as `Hash.of(String, Integer).new`.
The REPL still needs a type within the current submission.

`first` and `last` can return nil. Guard the result before reading a field.
The compiler also handles `rows.empty? || rows.last.name != row.name` in
an if condition and a simple field comparison in the immediate elsif.
An unguarded `rows.last.name` remains invalid.

## Numeric helpers

The [dial example](../examples/programs/safe_dial.rb) uses `abs` to measure
a distance, `between?` to check it and `clamp` to limit a turn.

```ruby
distance = (39 - 42).abs             # 3
distance.between?(0, 3)              # true
[-4, 3, 27].map { |n| n.clamp(-10, 10) }  # [-4, 3, 10]
(-2.4).floor                         # -3
(-2.4).ceil                          # -2
```

Use two inclusive bounds of the same type as the receiver, all Integer
or all Float. Reversed bounds make `between?` false and cause `clamp` to
fail. No-argument `floor` and `ceil` return Integers. The result must fit
in a signed 64-bit Integer, including when taking the absolute value of
the most negative Integer.

## Times and calendar dates

The [shift clock](../examples/programs/shift_clock.rb) uses two units.
Adding an Integer to a Time advances it by that many seconds. Adding one
to a Date advances it by one calendar day.

```ruby
require "date"

start = Time.now
deadline = start + 90
puts deadline - start           # 90.0
puts Date.new(2024, 2, 28) + 1  # 2024-02-29
```

Use `Time.at(seconds)` for a Unix timestamp and `time.to_i` for whole
seconds since the epoch. Subtracting two times gives a Float in seconds.
For measuring how long code takes to run, use
`Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)` so changes
to the system clock do not affect the measurement.

Compiled programs can use `Time.utc(year, month, day, hour, minute, second)`
with trailing time components omitted. Add `require "date"` to use
`Date.new(year, month, day)`, `Date.today` and `Date.yesterday`. The latter
is a RustyRuby convenience equivalent to `Date.today - 1` in plain Ruby.
Subtracting two dates returns an Integer day count here. CRuby returns a
Rational. Date calculations follow the Gregorian calendar.

Use a Date for the next calendar day. Advancing a timestamp by 86,400
seconds always adds 24 elapsed hours, even when daylight saving changes
the length of the local day. Calendar operations and `Time.utc` use the
Chrono crate and require Cargo. `Time.now` and `Time.at` work in the REPL
without importing a crate.

## Removing missing array entries

Array literals can combine one underlying type with nil and optional values
of that type. A missing index and a stored nil both read back as nil.

```ruby
doors = [true, nil, false]
p doors.compact                        # [true, false]
p doors.filter_map { |open| open }     # [true]
p doors.compact!                       # [true, false]
p doors.compact!                       # nil

p [0, 1, 2].filter_map { |n| n * 2 if n.even? }  # [0, 4]
```

- `compact` builds a new Array without nil entries. Its element type no longer
  needs an optional wrapper, so `[1, nil, 2].compact.sum` works.
- `compact!` mutates a local Array and its direct aliases. It returns nil if
  nothing changed. The changed result is a snapshot, so use the original
  local for later mutations. The local retains its original element type.
- `filter_map` evaluates the block once per entry in order, skipping nil
  and false results. Zero and empty strings survive. Use one expression,
  optionally guarded with `if` or `unless`, or supported `&:method` shorthand.

Try [Crew roll call](../examples/programs/crew_roll_call.rb) for a nested
lookup that skips records without a profile.

## Mutating arrays

```ruby
queue = ["Grace", "Ada"]
waiting = queue.push("Matz", "Nora")
waiting.unshift("Rusty")
queue[-1] = "Linus"
p waiting.shift    # "Rusty"
p queue.pop(2)     # ["Matz", "Linus"]
p waiting          # ["Grace", "Ada"]
```

Direct local aliases see the same changes. `push` and `unshift` take zero
or more compatible values. They return the receiver, as do `<<` and `clear`.
`pop` and `shift` return one item or nil. With a nonnegative Integer count,
they return an Array containing up to that many items in their original order.

`delete_at` takes a single Integer index, including negative indices, and
returns nil for an absent position. `delete` removes every matching scalar
and returns the last removed value. If no value matched, it returns nil
or evaluates a supplied zero-parameter fallback block.

Single-index assignment returns the assigned value. It can replace an item
or append at the current length. A write past the end needs an Array whose
element type can already represent nil, such as `[1, nil]`. Leaving a gap
in an Integer array or writing before the start raises a checked error.
Slice assignment and arbitrary mutation through borrowed arrays are unsupported.

Try [Manage the crew queue](../examples/programs/crew_queue.rb).

## Array enumerators and pipelines

```ruby
hours = [12, 45, 7, 42]
teams = hours.each_slice(2)
teams.next                         # [12, 45]
teams.map(&:sum)                   # [57, 49]
teams.next                         # [7, 42]
teams.rewind
hours.each_cons(2).map(&:sum)      # [57, 52, 49]
hours.map.with_index(1) { |h, i| "#{i}. #{h}" }
```

On a typed Array, `each`, `each_with_index`, `each_slice(n)`, `each_cons(n)`,
`map` and `collect` can return an Enumerator without a block. Try `to_enum`
or `enum_for(:each_slice, 2)`. Sizes must be positive. Slices do not overlap
and the last one can be short. Consecutive windows overlap and must be full.
Use `with_index(offset)` to number items, starting at zero by default.

Aliases share a cursor for `next` and `rewind`. The Enumerator retains its
original Array and sees changes to that Array. Rebinding the source local
does not move the cursor to the new Array. `to_a`, `entries`, `each` with a
block and collection pipelines traverse from the beginning without consuming
the external cursor. Calling `next` past the end reports `StopIteration`.
This is a native runtime failure and resets a live REPL session.

```ruby
Shift = Data.define(:department, :hours)
shifts = [Shift.new("Operations", 45), Shift.new("Operations", 42)]
teams = shifts.group_by(&:department)
teams.transform_values { |team| team.sum(&:hours) }  # {"Operations" => 87}
shifts.max_by(&:hours)&.hours                         # 45
```

Arrays and Enumerators yielding one item at a time support `flat_map`
(`collect_concat`), `min_by`, `max_by`, `group_by` and `sum` with a block.
`flat_map` expands one Array level into a homogeneous result. The single-result
extrema use Integer, Float, String or Symbol keys, keep the first tie and
return nil when empty. Indexed Enumerators can use `map`, `collect`,
`select`, `filter`, `reject` and `filter_map` with explicit blocks.
Array-producing operations are eager. General `Enumerator.new`, `lazy`,
and arbitrary blockless Enumerable methods remain unsupported.

See [Plan crew pickups](../examples/programs/crew_batches.rb) and
[Report by department](../examples/programs/crew_totals.rb).

## Ranking and selecting array elements

The [top scores example](../examples/programs/top_scores.rb) keeps only
positive scores and takes the five highest distinct values.

```ruby
scores = [42, 0, 91, 17, 42, -3, 88, 73, 65, 91]
top_scores = scores.filter(&:positive?).uniq.sort.reverse.take(5)
# [91, 88, 73, 65, 42]
```

Each step runs eagerly. `uniq` keeps the first occurrence of each value,
`sort` orders ascending, and `reverse` flips the order. The original array
keeps its values and order. `take(0)` returns an empty array, a count larger
than the array returns all its elements, and a negative count fails.

`filter` and `detect` are aliases for `select` and `find`. An empty typed
array has no first, last, minimum or maximum element. Handle those results
as [optional values](#what-nil-does-and-does-not-imply), just as you would
handle a failed `find`.

| Array method | Supported form |
| --- | --- |
| `first`, `last`, `reverse` | No arguments or block. Use `take(n)` for a prefix. |
| `take(n)` | One Integer count, no block. |
| `min`, `max`, `sort` | Integer or String elements, no arguments or comparator block. |
| `uniq` | Integer, String, Boolean or unsigned 64-bit elements, no block. |

## Symbol shorthand

Use `&:method` when a block just calls one supported method on its argument.
For example, `names.map(&:strip)` means `names.map { |name| name.strip }`.
The compiler checks the method against the element type.

```ruby
names = [" Rusty ", "", "Linus", " Danny", "Basher "]
badges = names.map(&:strip).reject(&:empty?).map(&:upcase)
# ["RUSTY", "LINUS", "DANNY", "BASHER"]
```

The enclosing method still determines the required result. A String's
`length` works as a sort key, but `select(&:length)` is invalid because
selection requires a Boolean. Use an explicit block for arguments or
multiple calls, as in `names.map { |name| name.strip.upcase }`.

| Element type | Supported methods after `&:` |
| --- | --- |
| String | `upcase`, `downcase`, `capitalize`, `squeeze`, `split`, `strip`, `chomp`, `chars`, `lines`, `length`, `empty?`, `to_f`, `to_i`, `to_s` |
| Integer | `even?`, `odd?`, `zero?`, `positive?`, `abs`, `floor`, `ceil`, `to_f`, `to_s` |
| Float | `abs`, `floor`, `ceil`, `to_f`, `to_s` |
| Boolean | `to_s` |
| Symbol | `to_s` |
| Array | `length`, `empty?`, numeric `sum` |
| Data, Struct, ordinary instances | Declared record fields and attribute readers |

Arrays accept this shorthand with `map`, `collect`, `flat_map`, `collect_concat`,
`group_by`, `min_by`, `max_by`, `sum`, `sort_by`, `select`/`filter`,
`reject`, `find`/`detect`, `count`, `any?`, `all?`, `none?` and `partition`.
Bounded Integer ranges accept it with `map`, `select`/`filter`, `reject`,
`find`/`detect` and `count`. The method name must be a literal symbol.

## Counting, grouping and accumulating

In the [crew report](../examples/programs/crew_report.rb), a name appears
once per shift. `tally` counts those appearances, and `partition` splits
the crew into people working multiple shifts and everyone else.

```ruby
crew = ["Rusty", "Linus", "Rusty", "Danny", "Basher"]
shifts = crew.tally
groups = crew.uniq.partition { |name| shifts.fetch(name) > 1 }
hours = shifts.values.reduce(0) { |total, count| total + count * 4 }
```

- `tally` takes no arguments and returns a hash in first-seen key order.
  The supported keys are Integer, String and Symbol.
- `partition` takes a one-parameter block with one Boolean expression.
  The first array holds matches and the second holds the rest.
  Both keep the original order, including
  duplicates. An empty typed array produces two empty groups.
- `reduce` and its alias `inject` require an explicit Integer, Float,
  String or Boolean initial value. The block takes the accumulator and
  element and returns one expression of the initial value's type. An empty
  typed array returns the initial value. The initializer-free and symbol
  forms of `reduce` are unsupported.

With `each_with_object`, the element comes **first** and the object you're
building comes **second**. The result is the object, regardless of the
last expression in the block.

```ruby
badges = crew.uniq.each_with_object({}) do |name, labels|
  labels[name] = name.upcase
end
```

Use `[]` or `{}` to build a collection. The compiler infers its element
types from an append or indexed assignment in the block, even when the
receiver is empty. You can also pass a local variable holding an existing
typed Hash. Changes through the result are visible through the original
Hash. Existing Array accumulators and reassignment of the accumulator
parameter are unsupported.

These operations traverse a snapshot of the receiver. Avoid changing the
source array inside the block if you want the same behavior as CRuby.

## Aggregation and Boolean predicates

Array `sum` handles Integer/Float elements with zero/one numeric initializer.
An Integer sum checks every addition; unlike Ruby's arbitrary-precision sum, even
an intermediate overflow fails. Float sums use ordinary left-to-right Rust f64
arithmetic, not Ruby's compensated/exact-integer accumulation strategy. For
example, `[1.0e16, 1.0, -1.0e16].sum` is `0.0` here and `1.0` in CRuby. A typed empty
Float array sums to `0.0`; Ruby's empty array with the default initializer returns
Integer `0`. Pass `0.0` explicitly when comparing that empty case with CRuby.

Array `count` without a block returns the checked length. Literal `[].count` is
zero; an untyped empty local still needs element-type information. Predicate
`count`, `any?`, `all?`, and `none?` require actual Boolean block results. No-block
any?/all?/none? accept Boolean arrays only, without Ruby truthiness or pattern
arguments. Empty count is zero, any? false, and all?/none? true. Any/all/none
short-circuit; count visits all elements. Shared-array block traversal releases
each item borrow before user code, so alias appends are safe and visited.

The first block surface accepts zero/one simple parameter and statements followed
by a Boolean expression. Return/next/break inside the predicate,
count(item), pattern arguments, and Hash aggregation remain unsupported.
Nested Array items retain read-only snapshot restrictions; wider identity rules
are not implied. Integer even?/odd?/zero?/positive? support signed 64-bit values,
including negatives; Float/native unsigned receiver variants remain separate work.

## Bounded Integer ranges

```ruby
total = (1..100).select(&:even?).map { |n| n * n }.sum
# 171700
```

The range includes 100. `select` produces an Array of 50 even numbers,
`map` squares them, and Array `sum` adds the squares. Each operation
finishes before the next starts. The [runnable example](../examples/programs/range_scores.rb)
also reuses a range after mapping it.

Both endpoints must be signed 64-bit integers. RustyRuby evaluates them
once when it creates the range. `..` includes the end and `...` excludes it.
Ordinary traversal of a descending range visits no elements.

| Range method | Supported form |
| --- | --- |
| `map` | One parameter and one expression. Returns an Array. |
| `select` / `filter`, `reject` | A Boolean predicate. Returns the matching or rejected values in range order. |
| `find` / `detect` | Stops at the first match. Returns an optional Integer. |
| `count` | Counts the whole range or the values matching a predicate. |
| `sum` | No block. Accepts an optional Integer starting value. |

The predicate methods accept a one-parameter Boolean expression or
`&:even?`, `&:odd?`, `&:zero?` or `&:positive?`. Direct `sum` and blockless
`count` compute the answer from the endpoints without building an Array
or visiting each number. The compiler uses wider intermediate arithmetic
and checks that the final answer fits a signed 64-bit integer.

Range `each_with_index` takes a block with two parameters, the value and
its zero-based index. Range `step` requires an Integer step and a block
with one parameter. `(5..1).step(-2) { |n| puts n }` prints
5, 3 and 1, while `(5...1)` with the same step prints only 5 and 3. A step
pointing away from the end visits nothing. A step of zero is an error.

## Combining arrays and numbering hash entries

The [crew manifest](../examples/programs/crew_manifest.rb) has three vaults
and only two lookouts. Keeping the unstaffed vault visible matters.

```ruby
routes = [[7, 12], [21]]
vaults = routes.flatten
puts vaults.join(" -> ")      # 7 -> 12 -> 21
p vaults.zip(["Rusty", "Linus"])
# [[7, "Rusty"], [12, "Linus"], [21, nil]]
```

`flatten` walks nested arrays in order and leaves the original collection
intact. A literal depth limits how many levels to remove. Zero keeps the
original shape and a negative depth flattens all levels.

`zip` takes one other typed Array and returns one pair per element in
the receiver. Extra elements in the second array are ignored. The second
value of each pair is optional because that array can be shorter.
Use `vaults.zip(crew).each { |vault, name| ... }` to visit the pairs.
Passing a block directly to `zip` or flattening into a pair is unsupported.
Both methods need known element types. For an empty input, use a typed
result such as `crew.select { |name| name.empty? }` instead of a bare `[]`.

For a Hash, `each_with_index` yields entries in insertion order. Put the
key and value in parentheses to unpack the entry. The index starts at zero.

```ruby
checkpoints = {"Lobby" => 7, "Gallery" => 12, "Roof" => 21}
checkpoints.each_with_index do |(place, vault), index|
  puts "#{index + 1}. #{place} / vault #{vault}"
end
```

## Iteration helpers

Array, Hash and bounded Integer Range `each_with_index`, Integer `times`, and Integer `upto` are implemented with
blocks and return their original receiver. The index starts at zero; upto includes
its limit. Numeric receivers/bounds are evaluated once and remain signed 64-bit.
Zero/negative times and descending upto perform no iterations.

On shared local Arrays, `each` and `each_with_index` copy one item before
running the block. The block can change the array directly or through an alias.
Appended items are visited. Deleting an earlier item shifts the remaining items
left while the iteration index advances. A local receiver rebind does not change the active
iteration's array. Direct assignment of its return value preserves the array
alias; helper/deep-expression array-copy limitations remain. Nested Array items
retain borrowed-array mutation restrictions rather than silently modifying a
detached snapshot. This is a deliberate
runtime cost, not a zero-cost iterator claim.

Array `each_with_index`, `times` and `upto` allow omitted trailing block
parameters. [Array Enumerators](#array-enumerators-and-pipelines) also support
window destructuring such as `hours.each_cons(2) { |left, right| puts left + right }`.
Integer `times` and `upto` still require blocks. General block parameter
destructuring, defaults and `break` in iterator blocks remain gaps.

## Destructuring local variables

```ruby
pilot, scout, hours = "Grace", "Ada", 42
pilot, scout = scout, pilot
route = ["Lobby", "Gallery", "Terrace", "Vault"]
first, *stops, last = route
puts stops.join(", ")   # Gallery, Terrace
```

Multiple assignment evaluates the right side in order before writing any
targets. Use local names, nested targets and a single rest target per level.
A bare `*` discards the middle. Missing positions yield nil. Extra values
are evaluated even if no target uses them.

A comma list or directly unpacked literal can contain different types. A
stored Array and the entries gathered by a rest target still need compatible
element types. When unpacking an Array of unknown length, individual positions
are optional. The rest is an independent Array. Existing locals keep their
types. Right-side splats, setter targets, indexed targets, custom `to_ary`
and destructuring typed pairs such as `zip` entries are unsupported.
Multiple assignment is a statement. Its REPL submission displays nil and the
new local names are available in following submissions.

## Matching structured values

```ruby
signal = ["ready", "Grace", "Ada"]
case signal
in ["ready", lead, *team]
  puts "#{lead} leads #{team.join(", ")}"
in ["hold", reason]
  puts reason
else
  puts "Unknown signal"
end

shift = {hours: 45, doors: 3}
overtime = (shift in {hours: 41..})  # true
```

`case/in` tests patterns in order. The subject runs once. An `if` or
`unless` guard runs only after the structure matches. A guard that fails
lets the next arm try. Use `else` to handle unknown inputs. An unmatched
case without `else` reports `NoMatchingPatternError`. When the case produces
a value, its branches must agree on the type.

- Arrays support literal entries, nested patterns, `_`, a rest and trailing
  entries. Hash patterns use Symbol keys. `{hours:}` captures a value,
  `**rest` captures extra entries and `**nil` rejects extra entries.
- A pattern can test literal Integer ranges. Use `=> name` within a pattern
  to keep a matched value or `^name` to compare against a scalar local.
  Captures are local to their arm and cannot overwrite a variable from
  the surrounding scope. An Array captured as a whole is read-only.
  Named rest captures create independent collections that can be mutated.
- A Boolean `value in pattern` test supports wildcards but cannot introduce
  named captures. Ordinary Array and Hash typing restrictions still apply.
  General object deconstruction, find patterns and rightward assignment
  are outside this subset.
- Matching a Result still requires both `Ok` and `Err` with no `else`.

Try [Hand over the controls](../examples/programs/crew_handoff.rb) and
[Decode a crew signal](../examples/programs/crew_signals.rb).

## Choosing a branch and leaving a loop

The [crew badges example](../examples/programs/crew_badges.rb) uses the
badge index to choose a role. The compiler evaluates the subject once
and takes the first matching branch.

```ruby
index = 0
loop do
  break if index >= badges.length
  role = case index
  when 0
    "Lead"
  when 1..2
    "Crew"
  else
    "Reserve"
  end
  puts "#{role}: #{badges.fetch(index)}"
  index += 1
end
```

The subject can be an Integer, String, Symbol or Boolean. Match it with
literals of the same type, such as `when "quit", "exit"`, or use literal
Integer ranges such as `when 1...5`. A `case` used as a value needs an
`else` and compatible branch types. Keep using `case/in` to match
`Ok` and `Err`.

`break` leaves the innermost `loop`, `while` or `until`. A modifier such as
`break if finished` still needs a Boolean condition. Only `loop` accepts
a break value. For example, `answer = loop { break 42 }` assigns 42.
All exits from that loop must agree on the result type. A bare `break`
returns `nil`. Iterator callbacks such as `each` cannot use `break`.

## Method arguments and records

In the [badge example](../examples/programs/method_arguments.rb), the caller
can omit the role and the active flag, but must supply the vault number.

```ruby
def badge(name, role = "Crew", vault:, active: true)
  status = active ? "cleared" : "waiting"
  "#{name} / #{role} / vault #{vault} / #{status}"
end

puts badge("Rusty", vault: 7)
puts badge("Linus", "Scout", active: false, vault: 9)
```

Defaults are scalar literals (Integer, Float, String, Symbol or Boolean).
The compiler evaluates supplied arguments in source order and binds keywords
by name. All calls must agree on the inferred parameter types. Splats,
keyword splats and computed defaults are unsupported.

[Struct records](../examples/programs/struct_records.rb) use a constant
and a list of field symbols:

```ruby
Agent = Struct.new(:name, :role)
driver = Agent.new("Rusty", "Driver")
puts driver.name
```

`Struct` and `Data.define` constructors bind arguments as CRuby does:

```ruby
Badge = Data.define(:label, :level)
gold = Badge.new(level: 3, label: "Gold")

scout = Agent.new(role: "Scout", name: "Linus")
partner = scout
partner.role = "Lead"
puts scout.role # Lead
```

A Data record takes every field, positionally or by keyword, and is
immutable. An invalid call is rejected at compile time with CRuby's
message, such as `missing keyword: :level`.

A Struct is mutable and shared by reference: a write through one name,
array element, argument or field is visible through every other. `+=`
and the other binary operators work on fields. Omitted fields are `nil`,
and keywords after positional arguments are stored as a Hash.

An Array or Set field changes in place when the call is made on the field,
as in `bag.items << 3`. A copy taken first, as in `items = bag.items`, is
separate: changing it leaves the Struct unchanged. The arguments run
before the field changes, so a change they make to the field, even inside
a method, is kept. An argument cannot assign the same field, directly or
through a method it calls. This includes `Record.new(...)` and `Record[...]`
when the initializer can replace that field. Ruby would mutate the original
Array while the field still points to its replacement. Separate the operations
and make the intended target explicit. Methods are matched by name, so a
method sharing a name with one that assigns the field can be refused too.
Two Structs that refer to each other compare with `==` as they do in Ruby.

The first construction fixes the field types. A field that is omitted or
given a literal `nil` in any constructor call is Optional, so a record
can hold another of its own type:

```ruby
Person = Data.define(:name, :mom) do
  def to_s = "#{name}, child of #{mom.name}"
end

mother = Person.new("Jane", nil)
puts Person.new("Jo", mother) # Jo, child of Jane
```

Assigning a literal `nil` to a Struct field, or passing one to `with` for a
Data field, makes that record's field Optional. The compiler must know the
record before it infers types, so it reads it from the receiver: a local
first assigned from a constructor or from `with`, `self` in the record's
methods, or a constructor call. When the receiver is anything else, such as
a method parameter, a block parameter or an Array element, the field of
that name becomes Optional in every Struct (for an assignment) or every Data
record (for `with`) that has it. In the REPL, making a field Optional after instances
exist requires `\reset`. So does giving a first value to a field that was
`nil` in every earlier input. A field that has only held `nil` has no type
yet: it can be printed and assigned, but not passed to or returned from
a method.

A `do ... end` block defines instance methods. They read fields by name,
call each other, and may use `self`. A `to_s` or `inspect` defined there
replaces the default text, as in Ruby. Each method has one inferred
signature, cannot call itself, and cannot replace a field accessor.

Records also have `==`, `!=`, `eql?`, `members`, `inspect`, `to_s` and
the `Point[...]` constructor. Data has `with`, which copies a record with
the given fields replaced:

```ruby
silver = gold.with(label: "Silver", level: 2)
```

`==` compares field by field. It is unavailable for a record holding a
Hash, Set, class instance or native value.

A Data record can be a Hash key, a Set member or a `uniq` item, and has
`hash`, when every field is an Integer, String, Symbol, Boolean, Date, nil,
or an Array, Optional or Data record of those. Floats and Structs are
excluded. The number `hash` returns differs from CRuby's; equal records
have equal hashes.

A custom `initialize` supplies defaults and adjusts values. It must end
by calling `super`, and `with` passes every field through it again:

```ruby
Money = Data.define(:amount, :currency) do
  def initialize(amount:, currency: "USD")
    super(amount: amount * 100, currency: currency)
  end
end

Money.new(5) # #<data Money amount=500, currency="USD">
```

Try [Data records](../examples/programs/data_records.rb) for these together.

A Data `initialize` takes keyword parameters, as in Ruby; a Struct one
takes positional parameters. Defaults are scalar literals, so a `nil`
default is unsupported. Each parameter has one type, so it cannot be
`nil` in one call and a value in another.

`to_h`, pattern matching, `dup`, `frozen?`, `&:field` blocks,
`keyword_init:`, keyword splats, `||=` on a field and the Enumerable
methods are unsupported. A Struct cannot enter a `Parallel.map` block.
Use Data whose fields are all safe to [share across threads](#parallel-workers-and-shared-files).

## Mutable objects and memoization

```ruby
class Shift
  attr_accessor :hours

  def initialize(name, hours)
    @name = name
    @hours = hours
  end

  def badge
    @badge ||= @name.upcase
  end
end

shift = Shift.new("Grace", 39)
other = shift.tap { |member| member.hours = 45 }
puts shift.hours                         # 45
puts other.badge                         # GRACE
puts shift.hours.then { |n| n - 40 }     # 5
```

Use `attr_reader` for reads, `attr_writer` for writes and `attr_accessor`
for both. Aliases of a mutable instance see each other's writes. A setter
expression returns its assigned value. Within a method, use `self.hours = n`
or `@hours = n`. Bare `hours = n` assigns a local.

Fields keep one inferred type. An instance variable first assigned by a
memoizing method can start unset. Give the compiler a typed assignment
before reading that field. As in Ruby, `||=` evaluates again for nil and
false, while zero and empty strings are cached. Updating another field
does not invalidate a cached value. Calculate a value on each read if it
must reflect edits, as the [Crew Roster](../examples/crew_roster/) does.

## Yielding and forwarding blocks

A method can call the supplied block with `yield`. Each call passes positional
values to the block and returns its last expression. The block can read and
update variables from its caller.

```ruby
def twice(value)
  yield value
  yield value + 1
end

total = 0
last = twice(4) { |number| total += number }
puts last   # 9
puts total  # 9
```

Name the block with `&block` to call it explicitly or forward it. A direct
`block_given?` check lets a method handle calls without a block.

```ruby
def badge(name, &formatter)
  if block_given?
    formatter.call(name.strip)
  else
    name
  end
end

def check_in(name, &formatter)
  badge(name, &formatter)
end

puts check_in(" Grace ") { |name| name.upcase }  # GRACE
puts badge("Ada")                               # Ada
```

The compiler generates a typed Rust callback for each call site. A given
callback must receive a consistent number of arguments with consistent types
across invocations. Use explicit block parameters. A named block can also
be forwarded to Array `map`, and supported single-argument symbol shorthand
works with helpers, for example `badge("Grace", &:upcase)`.

These are synchronous method blocks. You cannot store the block for later,
return it as a Proc, or use nonlocal `return`, `break` or `next` inside it.
Use an explicit parameter and unpack its value inside the block instead of
relying on automatic destructuring. A call that reaches `yield` without
a supplied block is rejected.

Try [Walk the route](../examples/programs/crew_rounds.rb) and
[Pass the badge formatter](../examples/programs/crew_pass.rb).

## Passing a value through a block

`tap` evaluates the block and returns the original receiver. `then` and
`yield_self` return the block's last value. The receiver is evaluated
once. Reassigning the block parameter leaves the original binding intact.

```ruby
names = ["Grace"].tap { |crew| crew << "Ada" }
label = names.then { |crew| crew.sort.join(", ") }
puts label   # Ada, Grace
```

Use one explicit, simple block parameter. Enumerator forms, symbol
shorthand, destructuring and nonlocal control transfers in these blocks
are outside this subset. Use local arrays for mutations that need to
preserve array identity across a chain. Borrowed array parameters and
owned Results have additional restrictions.

## String operations

In a standalone `text.chars.each` or `text.chars.each_with_index` loop,
the compiler walks UTF-8 directly. Each block value behaves as a
one-character String. The optional index counts Unicode scalar values,
so 🍵 occupies one index and a combining mark has its own index.

```ruby
"é茶🍵".chars.each_with_index do |letter, index|
  puts "#{index} #{letter}"
end
```

The receiver is evaluated once. Reassigning it during iteration leaves
the original scan intact. Retaining a character gives you an owned String.
When you need random access, `letters = text.chars` still behaves like an
Array of Strings. For a fresh local used only through `length`, `empty?`,
`fetch` and `[]`, the compiler can borrow ASCII bytes or pack Unicode
scalars into a single vector. This requires a stable literal or local source.
Returning the array, aliasing it, changing it or reassigning the source
keeps ordinary array storage. Using the result of `each_with_index` still
materializes the original array. See the [indexed character study](../examples/chat_canvas/scale/matcher/indexed.md).

The [vault labels example](../examples/programs/vault_labels.rb) uses
`sub` to replace the first separator and `gsub` to replace the rest.

```ruby
"Vault_007_North_Wing".sub("_", " ").gsub("_", "-")  # "Vault 007-North-Wing"
"Crew".center(10, "=")                               # "===Crew==="
"Vault".ljust(8, ".") + "007 doors".to_i.to_s        # "Vault...7"
[7, 12, 21].map(&:to_s).join(" / ")                  # "7 / 12 / 21"
```

`sub` and `gsub` take a String replacement. A String pattern matches literal
text. Compiled programs also accept [regex literals](#regular-expressions).
In replacement strings, `\&` and `\0` insert the matched text. Named
captures are unsupported. An empty pattern matches before the first
character for `sub` and at every character boundary for `gsub`.

`center` and `ljust` count characters, not terminal columns. They default
to spaces and repeat a supplied nonempty pad string as needed. When an
odd number of characters is needed, `center` adds the extra one on the
right. Padded output is limited to 16 MiB.

`String#to_i` reads a leading integer and returns zero if no digits match.
For example, `"12 crates".to_i` returns 12, while `"crates".to_i` returns 0.
Use `Integer(text, 10, exception: false)` when invalid input needs to be
distinguished from zero. Values outside the signed 64-bit range fail.

The default base is 10. A literal base from 2 through 36 selects another
radix, as in `"ff".to_i(16)`. Base 0 recognizes prefixes such as `0x` for
hexadecimal and a leading zero for octal.

No-argument `to_s` supports String, Integer, Float, Boolean, Symbol and
optional String values. Float conversion uses the same formatting as
interpolation. To join numbers, use `[7, 12, 21].join(" / ")` directly.

String `upcase`, `downcase`, and `strip` return new strings. Default downcasing uses
context-independent character mappings to match Ruby's treatment of Greek sigma,
rather than Rust's whole-string final-sigma behavior. `strip` removes NUL plus
ASCII whitespace at the ends; NBSP and em-space remain. Case mapping tables come
from the selected Rust toolchain, so exact parity for newly added Unicode characters
can depend on the Ruby/Rust Unicode versions. Locale/options arguments and bang
variants are not supported.

Local String `+=` rebinds the value and leaves earlier aliases unchanged. It
supports expression results, helper parameters, and ordinary String block/pattern
bindings. A right-hand side that reassigns the same local uses its original left
value: `s = "a"; s += (s += "b")` produces `"aab"`. Instance-field/hash-entry String
compound assignment and rebinding a narrowed borrowed optional String are not
included; copy a borrowed value to an owned local where needed.

`String#include?` accepts a String and is case-sensitive. `Array#join`
accepts one String separator or defaults to `""`. It formats Strings,
Integers, Floats, Booleans and Symbols, and uses an empty string for a
missing optional value. Nested arrays reuse the separator at every level,
so `[[7, 12], [21]].join("-")` returns `"7-12-21"`. An empty array literal
can infer its element type from join. See the
[text-processing example](../examples/programs/text_processing.rb).

Try [task intake](../examples/programs/task_intake.rb) to combine these operations.
The compiler works with valid UTF-8. Unicode tables may differ across toolchains.

| Call | Supported behavior | Comparison with CRuby |
| --- | --- | --- |
| `"aDA".capitalize` | Titlecase the first character and lowercase the rest. No casing options. | [String idioms](../spec/verify_string_idioms.rb) |
| `"a_b".tr("_", " ")` | Translate or delete characters, including ranges and negated sets. | [String idioms](../spec/verify_string_idioms.rb) |
| `"gooo!!".squeeze("o")` | Collapse runs of matching characters. Multiple sets intersect. Omit sets to squeeze all characters. | [String idioms](../spec/verify_string_idioms.rb) |
| `"  Ada  Grace ".split()` | Return `["Ada", "Grace"]`. Separator and limit rules follow below. | [Split](../spec/verify_split.rb) |

`String#split` returns an array of Strings. Omitting the separator or passing
`nil` or `" "` splits on runs of ASCII whitespace and skips leading whitespace.
Other String separators match literally and can be computed at runtime. `""`
splits at Unicode character boundaries. An empty receiver returns `[]`.

```ruby
"  Ada\tMatz  ".split                   # ["Ada", "Matz"]
"::vault::::".split("::")              # ["", "vault"]
"::vault::::".split("::", -1)          # ["", "vault", "", ""]
"north::east::west".split("::", 2)     # ["north", "east::west"]
"é😊".split("")                        # ["é", "😊"]
"alpha, beta; gamma".split(/[,;] +/)   # ["alpha", "beta", "gamma"]
```

The default limit of zero drops trailing empty fields. A negative limit keeps
them. A positive limit bounds the number of fields and leaves the remainder in
the last field. The limit takes an Integer in the signed 32-bit range. Compiled
programs also accept supported [regex literals](#regular-expressions). Participating
captures appear between fields and can make the returned array longer than a
positive limit. `split` blocks and Ruby's `$;` field separator are unsupported.

## Regular expressions

Compiled programs can use static regex literals. Try [Scan crew badges](../examples/programs/crew_badge_scan.rb)
in either examples browser, or run it with `rustyrb run`. Cargo builds the
Rust `regex` dependency for programs that use these operations.

```ruby
log = "Ada ENG-012, Grace OPS-002"
log.match?(/ops-\d+/i)            # true
log =~ /ENG/                      # 4
log !~ /DES/                      # true
log.scan(/[A-Z]{3}-\d+/)          # ["ENG-012", "OPS-002"]
log.scan(/([A-Z]{3})-(\d+)/)      # [["ENG", "012"], ["OPS", "002"]]
log.sub(/Ada/, "Ada Lovelace")    # "Ada Lovelace ENG-012, Grace OPS-002"
log.gsub(/([A-Z]{3})-\d+/, '\1-***')  # "Ada ENG-***, Grace OPS-***"
```

- `=~` accepts the regex on either side and returns the first character
  offset or nil. A match at zero succeeds in a condition. Use `match?` or
  `!~` for a Boolean.
- `scan` returns matched Strings without captures. With captures it returns
  one array per match, with nil for unmatched optional groups.
- `sub` replaces the first match and `gsub` replaces all matches. Use a
  String replacement. Use single quotes around numbered references such
  as `'\1'` to pass the backslash through Ruby.
- Use `/i` for case-insensitive matching and `/m` to let a dot match a
  newline. `^` and `$` refer to lines. Place `^` at the start of the
  pattern and group alternatives after it, as in `/^(?:ENG|OPS)-/`.
  Use `\A` and `\z` for the entire string.
- Case-insensitive Unicode matching uses simple folding. With `/i`, a
  character class containing `\w` or `\W` cannot include other members.
- This subset omits dynamic patterns, lookaround, pattern backreferences,
  named captures, POSIX classes, `\Z`, inline flags, replacement blocks,
  match globals and `MatchData`.
  The current REPL cannot load the Cargo dependency.

## Parallel workers and shared files

`Parallel.map` returns results in input order. Workers can finish in any
order. If order matters, let workers return data and write once after the
map. Run this example in a scratch directory because it replaces `jobs.txt`.

```ruby
require "parallel"

# @rbs (String) -> String
def report(name)
  "Ready #{name}\n"
end

names = ["billing", "marketing"]
reports = Parallel.map(names, in_threads: 2) { |name| report(name) }
File.write("jobs.txt", reports.join(""))
```

With the rbs 4.x gem installed, run the saved example under `rustyrb run`.
For a CRuby comparison install the parallel gem as well. Both files should
list billing before marketing, even if the marketing worker finished first.

- Pass scalars or immutable Data records. Build mutable scratch state inside
  a worker and return a shareable result. Avoid assigning to outer locals.
- The compiler checks input elements, captures (including implicit `self`)
  and worker results. Hashes, Sets, aliased arrays backed by shared storage,
  Enumerators, Random instances, Structs and mutable objects use thread-confined
  storage. Wrapping a Hash in Data or adding a borrow directive does not make
  it safe to share. An ownership diagnostic identifies the value and role.
  Rust still checks native binding types and generated thread bounds.
- `File.write` can truncate the destination before writing it. Concurrent
  readers can see empty or partial contents, and two writers can mix data.
  Use a single writer or distinct paths. Coordinate other processes too.
  If readers need a complete snapshot, use a host or native helper that
  stages a file beside the destination and atomically renames it. A rename
  alone cannot prevent lost updates from competing writers.

## Text files and terminal input

Within one compiled process, each `print`, `puts` or `warn` call keeps its
output together on its stream, including multiple arguments and array lines.
`puts` and `warn` preserve existing line endings. Bare `puts` emits a blank
line and bare `warn` is silent. Separate calls can interleave. There is no
ordering guarantee between stdout and stderr or across child processes.

Formatting runs before the stream lock is acquired. If a custom `to_s`
prints, its output precedes the enclosing call, which can differ from CRuby.
Multi-line calls may buffer the whole message. For large exports, have one
writer emit smaller batches.

`STDIN.each_line.with_index(1)` releases its lock before the block runs.
A nested `STDIN.gets` can consume the next line. Concurrent readers still
compete for input. Use one reader to distribute work when line ownership
matters.

The [vault log](../examples/programs/vault_log.rb) finds its own source
with `Dir.glob`, reads the first line and asks for a lookout's name.

```ruby
print "Lookout: "
name = gets.to_s.chomp
puts name.empty? ? "unassigned" : name
```

`print` writes one or more arguments without separators or an added newline
and returns `nil`. The argument-free form that uses Ruby's `$_` is unsupported.
Bare `gets` reads one line from standard input, including its
line ending, or returns an optional String with no value at EOF. Unlike
CRuby's ARGF, it does not open files named in `ARGV`. The interactive
REPL reserves stdin for commands, so run programs using `gets` as scripts.

```ruby
path = "shift.txt"
bytes = File.write(path, "North\nRoof\n")
puts bytes                                  # 11
puts File.exist?(path)                      # true
p File.readlines(path, chomp: true)          # ["North", "Roof"]
```

`File.write(path, text)` creates or replaces a file and returns the UTF-8
byte count. `File.readlines(path)` keeps line endings by default. Supply
`chomp: true` to remove them. Paths are relative to the current working
directory unless you provide an absolute path. Use `File.join(__dir__, name)`
to resolve a file beside the Ruby source.

`Dir.glob("logs/*.txt")` returns sorted matching paths. Use `*` for any
number of characters and `?` for one character within a path segment.
To include a hidden name, start its segment with a literal dot. Recursive
`**`, brace expansion, character classes, escapes and patterns ending in
a slash are unsupported.

## Random draws

The [crew draw](../examples/programs/crew_draw.rb) passes one generator
through several operations. Each call advances its state.

```ruby
rng = Random.new(11)
crew = ["Rusty", "Danny", "Linus", "Basher"]
lookouts = crew.sample(2, random: rng)
order = crew.shuffle(random: rng)
door = rng.rand(6) + 1
```

Use `rand` for a Float from zero up to but excluding one. With a positive
Integer bound, `rand(n)` returns an Integer from zero up to but excluding
`n`. `Random.new` creates an independent generator. A seed lets you replay
a sequence in RustyRuby. CRuby uses a different generator.

`sample` returns an optional element. For an empty typed array it returns
`nil`. `sample(n)` chooses up to `n` positions without replacement, so equal
values can appear twice if they occupy different positions. `shuffle`
returns a new array. Neither changes the source.

## Sets

The [guest list](../examples/programs/guest_list.rb) uses `require "set"`
and `Set.new(names)` to keep each guest once. `add` and `delete` update
the same set. `include?` checks membership and `to_a` returns the members
in insertion order.

You can also use `names.to_set`. Both constructors accept a typed array
of Integers, Strings, Symbols or Booleans. Assigning a set to another
variable shares its membership. Union (`|`), intersection (`&`) and
difference (`-`) return new sets of the same element type.

## Environment settings and JSON

The [dispatch note](../examples/programs/dispatch_note.rb) combines a runtime
setting with a typed hash:

```ruby
require "json"
city = ENV.fetch("RUSTYRB_CREW_CITY", "Las Vegas")
puts JSON.generate({city: city, meeting: "Lobby"})
```

`ENV.fetch` reads a String key at runtime. A missing key uses the supplied
String fallback or raises a runtime error if there is no fallback. An
empty environment value is present. As in Ruby, the fallback argument is
evaluated even if the key exists.

`JSON.generate` accepts Strings, Symbols, Integers, finite Floats, Booleans,
`nil`, typed arrays, hashes keyed by Strings or Symbols, and parsed JSON.
Missing optional values become `null`. Keys keep their insertion order.
The usual homogeneous element and value type rules still apply to Ruby
collection literals. JSON generation and random draws require compiled
programs with Cargo dependencies.

## Current hashes: familiar syntax, narrower types

This works and preserves insertion order:

```ruby
counts = {apples: 2, pears: 1}
counts[:apples] += 1
counts[:plums] = 4
puts counts.fetch(:apples)
```

The type is Symbol keys and Integer values. A later String value or Integer key
is rejected; it does not silently turn the hash into a dynamic container.
`Hash.new` now behaves like `{}`. `Hash.new(0)` supplies a scalar default, but
that default establishes only the value type, not the key type.

Rust can also store user-defined structs as keys and values; suitable key types
need equality and hashing. Our restricted key vocabulary and remaining array/object hash
value restrictions are compiler limits, not proof that Rust cannot represent those objects.

The current Rust runtime combines an ordered entries vector with an index map;
using Rust underneath does **not** discard Ruby's insertion-order behavior.

### Starting empty in the REPL

In a whole program, later insertions can supply the types of an initially empty
hash. In the REPL, use a type declaration to create an empty hash now and add
entries in later submissions:

```ruby
h = Hash.of(Symbol, String).new  # => {}
# A later submission:
h[:a] = "one"
```

`h = Hash.new; h[:a] = "one"` in one submission still works by inference.
An unseeded, untyped `h = {}` submission is still rejected. The old seed-and-rebind
workaround is no longer necessary when you declare the types.

## What nil does and does not imply

`nil` itself, and the return value of `puts`, use a distinct compiler type that
lowers to Rust `()`, the unit value. This introduces no null pointer.

A lookup that may be missing instead has a type such as `Option<String>`:
`Some(text)` or `None`. The REPL displays the text or `nil`, hiding the wrapper.
It is still optional when passed to subsequent expressions. Use supported nil
checks where appropriate, or `fetch` for a definite value; a failed `fetch` is an
error, not a way to eliminate missing-data risk.

```ruby
crew = {driver: {name: " Rusty "}}
puts crew.dig(:driver, :name)&.strip&.upcase || "Unassigned"  # RUSTY
puts crew.dig(:scout, :name)&.strip&.upcase || "Unassigned"   # Unassigned
```

- `Hash#dig` evaluates the keys in order. Each step requires a Hash with a
  matching key type. A missing path returns nil. A leaf Hash can supply a
  scalar default. Array indices and intermediate defaults are unsupported.
- `&.` skips the call and its arguments only for nil. A present `false`
  still receives the call. Use supported methods without blocks or setters.
- For an optional value, `||` evaluates the fallback only for nil or false.
  Zero and empty strings survive. The fallback must have the same underlying
  type and can itself be optional.
- Test a local with `nil?`, `== nil` or `!= nil` to narrow it in the branch
  where it is present. Bare `nil.nil?` also works. Optional scalars support
  `to_s`, which returns an empty string for a missing value.

A call on a record field that may be nil needs no check first, as in
`child.mom.name`. As in Ruby, it fails only if the field is nil when the
call runs, with `undefined method 'name' for nil`. This applies to methods
nil does not have; the nil methods above keep their meaning. A method that
changes a String, Array, Hash or Set in place still needs a present value.
Other optional values, such as Hash lookups and `Array#first`, must be
checked before the call.

An Integer local cannot later become nil. Arbitrary nil/value unions, general
Ruby truthiness, and the full NilClass API are not implemented.

### Short-circuit expressions and assignment

```ruby
crew = {driver: " Grace ", lookout: nil}
crew[:lookout] ||= "Linus"
driver = crew[:driver]
driver &&= driver.strip
driver && puts("Driver: #{driver}")
backup = crew[:backup]
backup ||= "Unassigned"
puts backup.upcase
```

- `||` evaluates its right operand only for nil or false. `&&` evaluates
  it only for a truthy left operand. Zero and empty strings are truthy.
- `||=` and `&&=` apply those tests to locals and single-key Hash entries.
  The Hash receiver and key are evaluated once. A skipped write leaves a
  missing key absent, even when the Hash has a default.
- A standalone `name ||= "Guest"` can initialize a local. Outside conditional
  branches and loops it can narrow an optional String to a String. Inside
  `name && name.upcase`, the right side sees a present value.
- A value-producing expression must have a representable result. For example,
  `enabled && "on" || "off"` can return a String. A Boolean variable combined
  with `&& "on"` alone would need to return either false or a String. Use a
  fallback or an explicit conditional for that case.

Initialize a local separately before using conditional assignment inside
a larger expression. Conditional writes also work on instance variables and generated
read/write accessors. Array indices remain outside this subset. Ordinary conditions
still require Booleans apart from the optional-local behavior below.

### Legacy optional condition exception

The compiler still accepts a bare optional local in `if`, `unless`, and a ternary
condition, with presence-based narrowing. For Optional<Boolean>, both a missing
value and a present false select the false branch; for other optional types, a
present value (including zero) selects the true branch. This does not extend to
ordinary Integer/String conditions or to optional loop conditions.

This older behavior is inconsistent with the desired Boolean-only rule. It is
preserved during the diagnostics change to avoid silently breaking existing
programs and the optional-values koan. Migrating those callers to explicit nil
checks and then removing the exception is separate work. Agents should use explicit
nil checks in new code and must not expand this exception into general truthiness.

## Diagnostics

Type mismatches show expected and received Ruby-facing types. An optional argument or
operand that needs a present value receives a missing-value diagnostic. Unsupported
syntax/calls are labeled separately from parse errors and type mismatches. File
compilation retains original paths and lines; REPL diagnostics show original
submission numbers, line numbers, and source excerpts, including deferred helper
bodies. See [the REPL diagnostic guide](../experiments/repl/README.md#reading-diagnostics).
These improvements do not add missing language features. Native panics now use
concise runtime messages, with Ruby locations for tagged checks and an opt-in
`--rust-backtrace`. They still reset the REPL; this is not general rescue support.
See [runtime errors](runtime-errors-and-recovery.md) and the revised
[Result guide](result-model.md). Core Results are implemented with explicit
propagation and owned moves; binding-specific outcomes still follow their own APIs.

## Interpolation and display

`p` and `pp` accept zero/one value and return it. `pp` adds width-aware formatting
and terminal colors; piped output stays plain. Inspection statements and REPL peeks
borrow Results, but assigning/returning an inspected Result follows normal moves.
Multiple arguments and custom inspect/pretty_print overrides are not implemented.

Interpolation works with symbols and nested collections as well as scalars:
`stats.each {|k, v| puts "key: #{k} val: #{v}"}` is supported. A symbol becomes its
name; nil and missing optional values become empty text. Arrays/hashes use the
existing inspection formatter, so their contents are shown without executing
custom Ruby `to_s` or `inspect` methods. Formatting can differ from CRuby: symbol
hash keys currently use `{:wins => 3}` rather than Ruby 3.4's `{wins: 3}`. Do not
use display strings as a serialization format or assume byte-for-byte inspection
compatibility for every supported type.

## Typed hashes and nested data

### 1. Current: infer typed nesting from ordinary Ruby literals

Nested value types use ordinary literal syntax:

```ruby
stats = {
  "alice" => {"wins" => 3, "losses" => 1},
  "bob"   => {"wins" => 5, "losses" => 2}
}
puts stats.fetch("alice").fetch("wins")
```

This infers an ordered hash from String to an ordered hash from String to Integer.
The runtime preserves insertion order at each level.
Each level has a consistent type. Different numbers of entries and different
key names are fine; differing value types or nesting depths are not automatically
compatible. Access keeps Ruby's `[]` and `fetch` spelling, with optional
lookup types checked by the compiler.

Hash references preserve identity. This updates the nested value in `stats`:

```ruby
row = stats.fetch("alice")
row["wins"] += 1
stats.fetch("alice")["losses"] = 2
```

The same identity is preserved when the inner hash is passed to a helper, stored
in a class field, or obtained through `values`. Rebinding `row` to a new hash does
not redirect existing aliases. `stats["alice"]` is optional; use `fetch` or a
supported nil guard before treating it as a hash.

Iteration reads entries in insertion order. Updating an existing entry during
`each` is supported, including via an alias; later entries observe updated values.
Adding a new key to the hash being iterated raises a native error, as Ruby rejects
that operation. The REPL resets on that native error. Iterating an outer hash and
adding keys to a distinct inner hash is permitted.

The shared hash runtime is currently single-threaded (`Rc`/`RefCell`), not a
`Send`/`Sync` map. Do not assume these hash values can cross native thread boundaries.
This is not a general Ruby GC/object graph implementation.

#### Transforming and combining hashes

```ruby
defaults = {"Name" => " Ada ", "Role" => "Engineer", "Access" => "Vault"}
changes = {"Name" => " Grace ", "Role" => "Captain", "Access" => nil}
settings = defaults.merge(changes).transform_keys(&:downcase).compact
badge = settings.transform_values(&:strip).slice("role", "name", "access")
puts badge.values.join(" · ")  # Captain · Grace
```

These operations create new ordered hashes. Nested hashes keep their identity.

- `merge` accepts zero or more compatible hashes. Later entries win without
  moving an existing key. A block such as `a.merge(b) { |key, old, new_value| old + new_value }`
  runs only for collisions. Arguments are evaluated before the first collision.
- `transform_keys` and `transform_values` take a single-expression block or
  supported symbol shorthand. The new keys must be Strings, Symbols or Integers.
  When transformed keys collide, the last value wins.
- `slice` returns the requested keys in argument order. It skips missing keys.
- `compact` removes entries whose value is nil, preserving false, zero and
  empty strings. A literal can mix nil with one scalar type. Use `key?` to
  distinguish a stored nil from an absent key. A standalone literal with
  only nil values lacks a scalar type to infer.

`merge` and `compact` preserve the receiver's default. The other three methods
return hashes without a default. A merge cannot introduce optional values
into a receiver with a default. Replacement maps for `transform_keys` and
blockless transformation enumerators remain unsupported.

#### Mutating hashes

```ruby
hours = {grace: 39, ada: 12}
roster = hours
hours.merge!({grace: 6}) { |key, old, extra| old + extra }
p roster.fetch(:grace)      # 45
p hours.delete(:ada)        # 12
p roster.fetch(:ada) { 0 }  # 0
```

- `merge!` and its alias `update` modify the original Hash. Like `merge`,
  they accept multiple compatible hashes and a conflict block. Their result
  shares storage with the receiver. In-place writes must preserve its type.
- `store(key, value)` returns the assigned value. `delete(key)` returns the
  removed value or nil, ignoring the Hash default. Both `delete` and `fetch`
  accept a lazy block that can take the missing key. A stored nil counts as
  present. A positional `fetch` fallback is evaluated eagerly.
- `delete_if` and `keep_if` evaluate a block in insertion order and return
  the modified receiver. Removing a key during iteration skips that entry
  if it has yet to be visited. New keys cannot be added during iteration.
- `clear` removes all entries and keeps the default. `replace` copies another
  Hash’s entries and default. Both return the receiver. Replacement requires
  compatible key and value types and matching default presence.

Try [Update shift hours](../examples/programs/crew_changes.rb).

### 2. Current: declare types when inference has no information

```ruby
names = Hash.of(Symbol, String).new
names[:alice] = "Alice"

stats = Hash.of(String, Hash.of(String, Integer)).new
stats["alice"] = {"wins" => 3}
stats["bob"] = {}  # inner types are inferred from the declared outer value type
stats.fetch("bob")["wins"] = 1
```

Use `Hash.of(KeyType, ValueType).new` directly at construction. Normal nonempty
literals still need no annotation. Supported key types are `String`, `Symbol`,
and `Integer`. Values can be `String`, `Symbol`, `Integer`, `Float`, `Boolean`, or
another `Hash.of(...)`. `Boolean` is a rustyruby type marker covering both true
and false, not an ordinary CRuby constant.

Typed `.new` currently accepts no default or block. Plain `Hash.new(default)`
continues to work. Default-bearing and defaultless hash types remain distinct;
a nested descriptor denotes a defaultless inner hash. Array, object, optional,
and dynamic value descriptors, stored type aliases, and arbitrary class type
parameters are not implemented.

This uses Ruby method-call syntax, while making the static choice visible. These
calls do not work under ordinary CRuby without a compatibility library. Ruby's `Hash[...]` construction spelling is not repurposed for type declarations.

### 3. Proposed: make arbitrarily nested, mixed data an explicit choice

**Suggested syntax, not yet accepted or implemented:**

```ruby
# PROPOSED
payload = Value.wrap({
  users: [{name: "Alice", age: 42}],
  enabled: true,
  note: nil
})

age = payload.fetch(:users).fetch(0).fetch(:age)
if age.is_a?(Integer)
  puts age + 1
else
  puts "age must be an Integer"
end
```

For a fixed record such as a person with known name and age fields, prefer an
ordinary class with typed fields; differing field types do not require a dynamic
hash. This wrapper is for data whose branches or shapes genuinely vary.

`Value.wrap` would explicitly build a recursive data value containing supported
scalars, nil, arrays, and ordered maps. Different branches can have different
types and depths. This is a data tree, not arbitrary Ruby objects, executable
objects, cyclic graphs, or unrestricted object keys.

The recommended map-key vocabulary starts with today's String, Symbol, and
Integer keys, preserving their distinctions using an explicit key representation.
That requires a rustyruby data type; a JSON-only map is not a drop-in substitute.
JSON conversion must have its own key-conversion rules. Existing JSON import
support is separate and does not make this proposed API available today.

Retain familiar `[]`, `fetch`, `each`, and `is_a?` spelling where supported. A
literal `is_a?(Integer)` check would narrow the value to Integer in that branch,
similar to the existing typed JSON direction. Without a suitable check, numeric
operations on an unknown variant should be rejected. Wrong container shapes or
missing `fetch` entries can still fail at runtime; boxing is not a promise of
static validation for every path.

Do not silently box every hash. Dynamic values require tags and runtime checks,
and may require allocations or copies depending on representation. Keep ordinary
hashes statically typed; make the dynamic boundary explicit once at construction.
The same rule applies to truthiness: a wrapped value does not become an implicit
boolean condition.

### Remaining direction

Typed empty hashes and typed hash nesting are implemented. `Value.wrap` remains
deferred until a concrete data-processing example needs mixed recursive values.
That design needs its own mutation and sharing contract; typed nesting does not
imply that arbitrary dynamic or cyclic graphs are now supported.

## Rules for agents and maintainers

- Read this guide and the relevant application/REPL guide before assuming a Ruby idiom compiles.
- Treat every **PROPOSED** example above as unavailable until implemented and tested. Never invent a compatibility shim silently.
- Distinguish a Rust type-system constraint from a rustyruby compiler gap and from a deliberate language decision.
- Preserve the user's boolean-only condition decision; do not add truthiness as an incidental compatibility fix.
- When adding an idiom, update this guide, the feature inventory, and the supported API documentation together. Move a proposal into current behavior only after verification.
- For semantic changes, compare a small program with CRuby and separately check REPL persistence and failure behavior when relevant. A successful compile alone does not establish Ruby parity.

## Implementation and verification references

These are repository references; verification scripts are not shipped in the gem.

- [Hash operations and type checks](../lib/rustyruby/app_hashes.rb)
- [Typed hash declarations](../lib/rustyruby/app_hash_types.rb)
- [Ordered shared hash runtime](../lib/rustyruby/app_hash_runtime.rb)
- [Typed and nested hash verification](../spec/verify_typed_hashes.rb)
- [Compiler types and expression handling](../lib/rustyruby/application.rb)
- [Optional lookups and collection operations](../lib/rustyruby/app_data.rb)
- [REPL commit and type-inference boundaries](../lib/rustyruby/repl_compiler.rb)
- [Live collection checks](../spec/verify_repl_collections.rb)
- [Operator and range parity checks](../spec/verify_ruby_idioms.rb)
- [Assignment/return checks](../spec/verify_assignment_returns.rb)
