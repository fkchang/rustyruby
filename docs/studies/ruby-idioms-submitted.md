# Submitted Ruby idiom list

User-supplied planning input, preserved verbatim below. Its rankings and external
comparisons are suggestions, not verified usage measurements or a support claim.
See the [reconciled roadmap](../ruby-idioms-roadmap.md) for current RustyRuby status.

## The 80/20 core

Ruby's most-used surface is the Enumerable chain on Array, Hash and Range, plus string interpolation and a few expressive predicates. `each`, `map` and `select` are widely described as the three most important Ruby methods, and the others are mostly specializations of `each` . Your guide already covers interpolation, hashes, `fetch`, `each` and `%`. The biggest gaps are the Range/Enumerable APIs, `String +=`, and some blocks and class features. I'd tier the work like this.

### Tier 1: ship in v1

| Area | Features | Why it's high value |
| --- | --- | --- |
| Iteration | `each`, `each_with_index`, `times`, `upto`, `step`, `(1..n).each` | These map straight to Rust `for` loops and iterators. |
| Transform | `map`, `select`/`filter`, `reject`, `find`/`detect`, `sum`, `count`, `min`/`max`, `sort`, `sort_by`, `first`, `last`, `take`, `reverse`, `uniq`, `flatten` | They become Rust iterator adapters with no runtime cost. |
| Accumulate | `reduce`/`inject`, `each_with_object`, `group_by`, `tally`, `zip`, `partition` | `each_with_object` is the idiomatic way to build a hash or array from a collection . |
| Predicates | `any?`, `all?`, `none?`, `empty?`, `include?`, `nil?`, `even?`, `odd?`, `zero?`, `positive?` | These read as intent, and they return real booleans, which fits your boolean-only conditions rule. |
| Strings | Interpolation, `upcase`, `downcase`, `strip`, `split`, `join`, `start_with?`, `end_with?`, `include?`, `gsub`/`sub` (literal first), `to_i`, `to_f`, `to_s`, `length`, `chars`, `center`/`ljust` | Most Ruby scripts lean on these. |
| Control flow | `if`/`elsif`/`else`/`unless`, modifier `if`/`unless`, `case/when` (with ranges and literals), `while`, `until`, `loop do`, `break`, `next`, implicit return | Together they make up most of the language's feel. |
| Definitions | `def` with default and keyword arguments, `class` with `attr_reader` and `initialize`, `Struct.new`, `module` as a namespace | Static types fit well here. Keyword arguments become named parameters. |
| I/O | `puts`, `p`, `print`, `gets`, `File.read`, `File.write`, `ARGV` | Needed for CLI tools. |

### Tier 2: the "reads clearly" layer

These are the `Time.now` style features you described.

- `Time.now` and `Time.now - t0` for elapsed time.
- Duration helpers such as `5.seconds` or `3.times`.
- `Integer#clamp`, `between?`, `abs`, `divmod`, `round`, `floor`, `ceil`, `Comparable`.
- `Array#sample`, `shuffle`, `rand`.
- `File.exist?`, `Dir.glob`, `File.readlines`, `Pathname`.
- `JSON.parse` and `JSON.generate`, which you already have in some form.
- `Set`, `ENV.fetch`, and `Random`.

### Tier 3: defer these

- Reopening classes, `method_missing`, `define_method`, `eval` and `send`. ruby2js also rules out these dynamic features and relies on finite, declarative patterns instead .
- Mixed-type arrays and general truthiness, which you've already decided against.
- Full Symbol APIs and arbitrary-precision integers.

## Rust-specific additions to consider

- Safe navigation (`&.`) mapped to `Option`, combined with `fetch` and `dig`. It would mean something precise on typed optionals.
- `x = h[:k] or ...` and `unless h.key?(:k)` as ways to handle `Option`. `if let` could be spelled `if (v = h[:k])`, which is the only truthiness-like exception I'd allow.
- Pattern matching with `case/in` (Ruby 3+). It lines up well with Rust `match` and enums, and it's a strong place to show Rust's strengths.
- `Symbol#to_proc` shorthand, as in `map(&:upcase)`. It's very common in idiomatic Ruby and cheap to compile.
- Type hints as comments or pragmas, the way ruby2js does it. ruby2js uses `# Pragma:` comments instead of new syntax, which keeps the code valid Ruby . Your `Hash.of(...)` could follow that pattern so files still parse under CRuby.
- `Result` and `?` for error handling. You could use `rescue` as sugar, or a `try`-style method.

## Lessons from ruby2js

ruby2js aims for output that looks hand-written, with a near 1:1 correlation between source and output . It handles Ruby-specific behavior through filters, which are AST macros . It also gives up compatibility with real Ruby on some points. Integer and Float both become JS `number`, and String and Symbol both become JS `string` . You're making the opposite trade, with stricter static typing than Ruby, and I think that's the right call for Rust. The same filter idea would work for you. You could ship the Tier 1 core as the default and put the stdlib pieces from Tier 2 behind opt-in filters.

## Suggested order

1. Range plus the Enumerable chain (`map`, `select`, `reduce`, `sum`, `sort_by`).
2. `String +=` and the Tier 1 string methods.
3. `Struct`, keyword arguments and `case/when`.
4. `&.`, `&:sym` and `case/in`.
5. `Time`, `File`, `JSON` and `Set`.

I didn't find a reliable survey ranking individual Ruby methods by usage. This ordering comes from the sources above and general Ruby idiom, so it isn't measured data. If you want something empirical, you could count method calls across a sample of popular gems or your own repos with a short Ruby AST script.
