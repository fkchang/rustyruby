# Writing applications with ruby2rust

Use Ruby 3.4+, rustc (edition 2021) and Cargo for crate-backed libraries. Start with an ordinary Ruby entry point. Use the installed ruby2rust executable from the application directory. The source checkout uses bin/ruby2rust.

```sh
ruby2rust setup
ruby2rust doctor
ruby main.rb
ruby2rust main.rb -- arg1 arg2
./main arg1 arg2
ruby2rust run main.rb -- arg1 arg2
ruby2rust build --release main.rb --out program
ruby2rust emit main.rb
ruby2rust explain main.rb lib/rules.rb:3
ruby2rust debug-build main.rb --out .ruby2rust/debug-session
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
reveal intent. Run `ruby test/rules_spec.rb` and `ruby2rust test`; documentation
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
  behavior and requires the local's type to remain consistent. String/array `+=`,
  attribute `+=`, and other local compound operators are not implied by this support.

- Use literal require_relative statements, top-level methods, ordinary classes with initialize, instance fields initialized in the constructor, attr_reader, instance methods, and static module includes. Use required positional parameters. The compiler infers one signature per method. Pass changed state as arguments or return new values. Field setters and general inheritance are incomplete.
- Prefer signed 64-bit integers, booleans, strings, interpolation, checked +, - and *, if/elsif/else, early returns, and while/until. Float literals use f64. Use to_f on strings or integers, / with at least one Float operand, and Float#round with a literal precision of 1 through 15. String#to_f accepts decimal prefixes and returns 0.0 for invalid input. Float output can differ from Ruby for scientific notation and infinities. Use Integer(text, 10, exception: false) and guard the result with nil? before arithmetic.
- Use homogeneous arrays and hashes. Try length, empty?, each, map, select, reject, find, sort_by, group_by, include?, all?, fetch, keys, values, Hash.new(0), local array append, and local hash indexed assignment. Use explicit blocks with simple parameters and a single expression for map/filter. Prefer fetch(index, default) for arrays. Hash lookups without a default return optional values. Local array aliases share storage. Mutable hash aliases and mutations through borrowed arguments are limited.
- For text I/O use puts, warn, ARGV, STDIN.gets.to_s.chomp, File.read(path).lines.map { |line| line.chomp }, File.join and __dir__. String#rjust(width) pads with spaces. split(",", -1) preserves empty fields. Use a Ruby source location to isolate unsupported calls.
- A nonempty literal separator other than exactly one space works with `String#split(separator, -1)`. `String#chars` returns one-character Strings. `start_with?`, `end_with?`, `delete_prefix`, and `delete_suffix` accept one String argument. `format("%.2f", float)` formats a two-decimal duration. Dynamic `Array#fetch(index)` accepts a nonnegative Integer and checks bounds; negative indices remain outside this subset.
- A boolean `attr_reader` from an ordinary class can be used directly as an `if`, ternary, or loop condition; the referenced field is read once for the condition.
- `Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)` returns a process-relative monotonic millisecond count in native code. Its epoch differs from CRuby's platform clock; subtract readings from the same process to measure elapsed time.
- Known imports include open3 (Open3.capture2 with separate arguments), parallel (Parallel.map with literal in_threads), json (JSON.parse and fetch), net/http (GET request construction and headers) and phlex (HTML rendering). A method-level single hash fetch can rescue KeyError with a fallback expression. General exception handling and HTTP transport are incomplete.
- With `require "json"`, a parsed JSON value supports `is_a?(Array/Hash/String/Integer/Float)`, object `key?`, `fetch`, and `length` on arrays, objects, and strings. After a type check, `to_s` extracts a JSON string and `to_i` extracts a signed integer. Invalid JSON and invalid extraction fail rather than returning a default. General rescue of `JSON::ParserError` is not yet supported; parse offline files before entering a native terminal.
- Bundler selects wrappers through the Gemfile. Use require for features declared by a gem's ruby2rust.features metadata. Raw rust_import needs a binding. A gem working under CRuby alone does not imply native support. Commit Gemfile.lock and generated ruby2rust-locks for packaged apps.
- For a standalone SQLite app, the installed `ruby2rust-seaorm` gem supplies `require "ruby2rust/sqlite"`. Put static model declarations in `schema.rb` beside the application's Gemfile, then use `Store.run(url) { |db| ... }` and explicit `.await` on database operations. See [the contacts example](../examples/sqlite/README.md). The application needs no schema gem or binding file.
- A trusted native surface binding can register namespaced Rust helper items with `rust_items(source)` before its feature source imports the surface. They are emitted once per surface path. An additional crate dependency may declare `features: ["name"]` alongside `version:`; requirements for a shared crate must currently match exactly rather than merging feature sets. The process-stream package shows this pattern without an application-specific compiler entry point.

## Reporting a gap

Try the simplest natural Ruby version first. Keep a small failing Ruby example, the command, the diagnostic, the expected CRuby behavior, and any workaround. Mark behavioral differences explicitly. Application acceptance tests should run with an installed compiler. Keep compiler edits, custom plugins and generated Rust patches out of the application. If a workaround changes behavior, report the gap so it can be fixed in the compiler.
