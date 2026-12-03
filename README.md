# ruby2rust

Write standalone programs and library rules in a statically checked subset of
Ruby. Ruby 3.4 and Prism compile the source. The resulting Rust executable runs
independently of Ruby. Standard-library programs build with rustc. Programs importing a Rust crate build with Cargo. The library example below uses Cargo.

See the [feature requests](FEATURE_REQUESTS.md) for proposed compiler extensions.

## Interactive Ratatui tutorials

Build Hello Ratatui, a counter, and a modal JSON editor in two Ruby styles. Each lesson pairs explicit Ratatui calls with a StreamWeaver-style view and key handlers. Start with the [tutorial index](docs/tutorials/README.md).

## Run a program

From the project root with Ruby 3.4 active:

```sh
ruby examples/programs/scores.rb 72 91 85
bin/ruby2rust run examples/programs/scores.rb -- 72 91 85
bin/ruby2rust explain examples/programs/scores.rb:2
bin/ruby2rust build --release examples/programs/scores.rb
./scores 72 91 85
```

CRuby, `ruby2rust run`, and the built executable all print `91`.
Use `--out PATH` to choose the binary path and `--force` to replace a prior build.
The call to `first_at_least(scores, 80)` supplies enough information to infer
the helper’s input types. The generated function borrows the integer slice
and returns an optional integer. `explain` shows the Ruby line, the
corresponding Rust, and the reason for borrowing. To read the full native
program or compile it yourself, run `bin/ruby2rust emit examples/programs/scores.rb > scores.rs`.

Program mode accepts UTF-8 command-line arguments and uses signed 64-bit
integers. Source string literals currently support printable ASCII. CRuby can represent larger integers. The executable reports a range
error when a parsed value exceeds the native type’s bounds. Generated Rust
locations are mapped at line granularity. Invalid ASCII argument diagnostics
are tested against CRuby 3.4.10. Quoting of invalid non-ASCII input can differ
from CRuby under a UTF-8 locale.

See the [program progression](examples/README.md) for the runnable set and the
proposed collection, route and validation examples drawn from Ruby2JS and
Roundhouse. Run `ruby spec/verify.rb` for the program and library checks.

## Render HTML with Ruby methods and blocks

```sh
bin/ruby2rust run examples/phlex/score_card.rb
bin/ruby2rust run examples/phlex/nested_cards.rb -- 'A & B qualified'
bin/ruby2rust explain examples/phlex/score_card.rb:7
```

A user-defined wrapper such as `score_card(title)` compiles into a Rust
method. A synchronous `yield` passes the active HTML buffer to the caller’s
block. Blocks can read surrounding string locals, and wrappers can call
other wrappers. The nested example uses `attr_reader` and a constructor
argument so the same binary renders different messages.

This subset accepts one `Phlex::HTML` subclass per program, `view_template`,
string parameters and locals, and a final `puts` or `print Page.new(...).call`.
The element vocabulary is `article section div span h1 h2 h3 strong em ul li`.
Attributes are string-valued `class:`, `id:` and `title:`. Use `plain`
for explicit text. A final string literal, local, or reader in an element
block is escaped and appended if the block has written no bytes.
Unknown tag/helper calls produce a diagnostic at the Ruby line.

The reference check uses real Phlex (verified with 2.4.1). Make the gem
available to the Ruby running `ruby spec/verify_phlex.rb` or the full suite.
The compiler and generated binary run independently of that gem.

## Build a multi-file score report

```sh
bin/ruby2rust run examples/score_report/classify.rb -- 79 80 95
printf 'Zoe,95\nAda & Bo,80\nbad row\n' | bin/ruby2rust run examples/score_report/list.rb
bin/ruby2rust build --release examples/score_report/report.rb --out ./score-report
printf 'Zoe,95\nAda & Bo,80\nbad row\n' | ./score-report
bin/ruby2rust explain examples/score_report/report.rb examples/score_report/rules.rb:2
```

The third example compiles the entry point and its literal `require_relative`
dependencies into one executable. The list and the HTML report share the same
Ruby parser, immutable `Data.define` records, filtering, alphabetical sort,
and scoring rules. The HTML page borrows its rows and renders a child
component for each. Edit `rules.rb` to change the classification or `views.rb`
to change the row layout. Rebuild with `--force` to replace the executable.

Each UTF-8 input line contains a nonempty name, a comma, and a signed decimal
integer. The sample skips malformed lines, writes their one-based line numbers
to stderr, and continues. Scores of 80 or higher qualify. Names retain their
input spelling. This example accepts a simple delimited format without CSV
quoting. Integer conversion with `exception: false` produces an empty optional
for malformed or out-of-i64 input; CRuby allows integers beyond that range.

Application helpers have one inferred signature each. The subset supports
required positional arguments, early returns, boolean comparisons, checked
integer arithmetic, `if/elsif/else`, `each`, `select`, and `sort_by`.
Read-only collection arguments are borrowed, and filtering materializes an
owned collection of matching records. Recursion and mutable collection
aliasing are outside this subset. See the [example progression](examples/README.md)
and run `ruby spec/verify_score_report.rb` for the focused comparison with CRuby
and Phlex.

## Opt-in conversions

A project can teach the application compiler a Ruby method by loading a trusted Ruby conversion file. Each conversion declares the receiver and result or yielded types. The application stays ordinary Ruby and can run directly under CRuby. Changing a conversion takes effect on the next build with the same compiler installation.

```sh
printf 'Zoe,95\nAda,80\nbad row\n' | ruby bin/ruby2rust run \
  --plugin ./examples/conversions/sum.rb \
  --plugin ./examples/conversions/each_with_index.rb examples/score_report/totals.rb
```

This prints numbered names in input order followed by `Total: 175`. The malformed third row is reported on stderr. The same options work with `emit`, `explain`, and `build`. A gem can put a conversion under its `lib/` directory and users can pass the Ruby feature name to `--plugin` when that gem is available.

The [sum conversion](examples/conversions/sum.rb) takes an integer array and returns a checked integer. The [iteration conversion](examples/conversions/each_with_index.rb) receives a borrowed array, typed block bindings, and the compiled Ruby block body. Its supported form is a statement with two block parameters. Both conversions accept zero method arguments. Registering the same method, receiver type, and call shape twice raises an error. A call matching both a generic array conversion and an integer-array conversion also raises an ambiguity error. Run `ruby spec/verify_conversions.rb` for the focused native checks.

## Import a Rust library

```ruby
rust_import "semver::Version", as: :Version

version = Version.try_parse("2.4.1")
if version
  puts version.major
end
```

The [runnable example](examples/native/versions.rb) accepts versions on the command line. With Ruby 3.4, RBS 4.x and Cargo available:

```sh
bin/ruby2rust run --plugin ./examples/bindings/semver.rb examples/native/versions.rb -- 2.4.1 broken
bin/ruby2rust explain --plugin ./examples/bindings/semver.rb examples/native/versions.rb:4
```

The first command prints `2` on stdout and `invalid version: broken` on stderr. `emit` and `explain` work without fetching the dependency. `build` and `run` use Cargo to resolve the binding’s pinned version and build an executable. Cargo needs access to the crate on first build, then can use its cache offline. The import is a ruby2rust compile-time declaration.

The [RBS file](examples/bindings/semver.rbs) declares the Ruby methods. Its [companion binding](examples/bindings/semver.rb) selects the crate, version, Rust function and field. This first binding API supports two shapes:

| Binding declaration | Ruby semantics | Rust semantics |
| --- | --- | --- |
| `result_optional :try_parse, rust: :parse` | One string argument, returning the imported value or nil | Pass the string by reference and turn the function’s `Result` into `Option`, discarding the error detail |
| `u64_field :major` | A read-only integer on a present value | Read the native unsigned 64-bit field, preserving its full range |

Use `if version` before reading the nullable result. A new binding with the same shapes can live in your project or a gem. Other signatures, retained error values, and mixed signed/unsigned arithmetic need additional compiler support. RBS support here applies to native bindings. The standalone Ruby library export still uses `--param`.

Run `ruby spec/verify_native_import.rb` to compare the generated executable with a hand-written Rust program against the same crate.

## Render the Ratatui welcome screen

Run the [Ruby demo](examples/native/ratatui.rb) from an interactive terminal:

```sh
bin/ruby2rust run --plugin ./examples/bindings/ratatui.rb examples/native/ratatui.rb
```

It draws a yellow, horizontally centered greeting inside a border titled “Welcome”, holds the screen for five seconds, then returns to the shell. To keep the executable, replace `run` with `build --release` and add `--out ./welcome`.

The [binding](examples/bindings/ratatui.rb) exposes a small Ruby API for this demo. `UI.run` and `terminal.draw` accept Ruby blocks and emit Rust closures. Widget operations return values that can be chained, and `frame.render` consumes the finished paragraph. The terminal and frame belong to their callback scopes. The binding pins Ratatui 0.29.0 and handles terminal initialization and restoration explicitly. The [upstream demo](https://ratatui.rs/) uses the newer `ratatui::run` convenience API.

The scoped operations declare their argument and result types in the binding itself. The earlier semver binding uses its RBS sidecar. Both use the same plugin loader, Cargo build path and source mapping.

On macOS or Linux, `ruby spec/verify_ratatui.rb` runs both this demo and a hand-written Rust reference in a fixed-size pseudo-terminal. It compares their frame output, checks the color and greeting, verifies the five-second hold and alternate-screen restoration, and checks the Ruby line for an invalid render argument.

## Write a project-local screen DSL

The [StreamWeaver-style example](examples/native/stream_weaver.rb) uses the receiverless `tui`, `box`, and `text` methods from StreamWeaverCharm's screen vocabulary:

```ruby
tui 'Welcome' do
  box border: :plain do
    text 'Hello, Ratatui! 🐭', style: { fg: :yellow }, align: :center
  end
end.run!(seconds: 5)
```

```sh
bin/ruby2rust run --plugin ./examples/bindings/stream_weaver.rb examples/native/stream_weaver.rb
bin/ruby2rust explain --plugin ./examples/bindings/stream_weaver.rb examples/native/stream_weaver.rb:3
```

The [wrapper plugin](examples/bindings/stream_weaver.rb) recognizes `tui … do … end.run!` and expands it into calls to the existing Ratatui binding. A plugin author registers the outer method and receiver shape with `rewrite_statement(:run!, receiver_call: :tui)`. For each line of ordinary Ruby the wrapper emits, it identifies the DSL node that supplied it. This lets `explain` show the generated widget, styling and rendering at the original `text` line. The compiler checks expanded calls through the same typed binding as the direct example. You can edit or distribute the wrapper independently of ruby2rust.

This static adapter renders one panel. Its border uses the box title when supplied, falling back to the screen title. Text lines in one panel share a style and alignment. Locals and interpolation can supply the content. The native `align:` and `seconds:` options control the greeting’s placement and display time. StreamWeaverCharm also reruns views on input and supports state, events and focus. The [interactive lessons](docs/tutorials/README.md) use the same plugin with persistent Ruby locals, key handlers, modal focus, and redraws.

For this screen the complete application files take **52 tokens with the DSL**, **80 with direct Ruby Ratatui calls**, and **162 in the hand-written Rust reference**, measured with `o200k_base` including whitespace and the final newline. The DSL saves 35% against the direct Ruby screen. The counts exclude the reusable screen adapter and its interactive extensions. An agent writing screens can work from the short interface and example.

## Generate a crate

From the project root, run this with Ruby 3.4 active (verified with Ruby 3.4.10
and Prism 1.9.0). Choose a new directory under an existing parent for the output.

```sh
ruby bin/ruby2rust '--param=[i64]' --param=i64 --out /tmp/threshold_rules spec/fixtures/threshold_search.rb
cargo test --offline --manifest-path /tmp/threshold_rules/Cargo.toml
```

Each `--param` declares one Ruby parameter in source order. For this fixture,
the values array becomes a borrowed Rust slice and the minimum becomes an integer.

```ruby
def self.first_at_least(values, minimum)
  values.find { |value| value >= minimum }
end
```

A Rust package can depend on the generated crate by path in its Cargo.toml.

```toml
[dependencies]
ruby2rust_rules = { path = "/tmp/threshold_rules" }
```

```rust
use ruby2rust_rules::first_at_least;

assert_eq!(first_at_least(&[3, 8, 5], 4), Some(8));
assert_eq!(first_at_least(&[], 4), None);
```

Omit `--out` to print the Rust source. Unsupported Ruby produces a diagnostic
with its source path and line. Run `ruby spec/verify.rb` to compare generated
code with CRuby, including an independent Rust consumer of the generated crate.

## Supported library rules

Use one plain module containing one `def self.method` with required positional
parameters. The classifier takes one integer. A search takes one integer slice
and can also accept integer arguments. The method body can use either of these forms.

| Ruby expression | Rust result | Rules |
| --- | --- | --- |
| `case count` with integer ranges | `&'static str` | Inclusive i64 literal ranges, one printable ASCII string per arm, and a required `else`. |
| `values.find { \|v\| v >= minimum }` | `Option<i64>` | The input is a slice of i64. Compare the block element with an i64 literal or an i64 method argument using `==`, `!=`, `<`, `<=`, `>` or `>=`. |

The classifier preserves the string value. The search returns the first match
in input order and maps Ruby’s `nil` to `None`.

## Upstream references

From the project root, these optional checkouts can live in the ignored reference directory.

    mkdir -p reference
    git clone https://github.com/ruby2js/ruby2js.git reference/ruby2js
    git clone https://github.com/rubys/roundhouse.git reference/roundhouse

The compiler uses Prism directly. Both reference checkouts are optional for building and testing the compiler.
