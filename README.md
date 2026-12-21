# RustyRuby

[Get started](#get-started) · [Examples and University](packages/rustyruby-learn/README.md) ·
[Extend Ruby or GPUI Kit](#add-a-ruby-feature-or-gpui-kit-component) ·
[Agent skills](#agent-skills) · [Ruby compatibility](docs/differences-from-ruby.md)

<p align="center">
  <img src="assets/concepts/rustyruby-mascot-v1.png" alt="Rusty spots a ruby worth keeping" width="160">
</p>

**An elaborate operation. A very short script.**

![The Ruby Job: Rusty opens the vault with a short Ruby script and already has the getaway ready](assets/concepts/rustyruby-heist-v3.png)

You've got good taste.

Ruby. Beautiful syntax. Blocks that say what you mean. A few lines that do a
surprising amount of work. You weren't planning on giving that up.

You also want native executables, static checking, and access to Rust libraries
through Ruby bindings. Something you can build and hand over without installing
Ruby on the other end.

Expensive taste. **We know a guy.**

RustyRuby compiles a statically checked dialect of Ruby into Rust. You write the
plan in clear, expressive code. Rust supplies the native machinery.

**Keep the Ruby. Rusty handles the getaway.**

Written by you or your agents, the code still needs to be understood. Clear intent
and concise programs mean less to generate, less to review, and less to maintain.

## Get started

RustyRuby supports a [statically checked subset of Ruby](docs/differences-from-ruby.md).
Use **Ruby 3.4+** on macOS or Linux with a C compiler and linker. On macOS,
install the Command Line Tools with `xcode-select --install` if needed.

**Preview status.** Until the gems are published, [try the GitHub checkout](#try-rustyruby-from-github)
or [install the local preview archives](docs/preview-install.md).

### Install the RubyGems prerelease

Once the prerelease is on RubyGems, install the compiler and choose your tools.

```sh
gem install rustyruby --pre
rustyrb setup
rustyrb doctor
```

Press Enter to review **[Nobu](docs/nobu.md)**, the full collection.
It includes Examples, University, and tools for building terminal, desktop
and web apps. Pick **The Specialist** for just the compiler, tests and REPL,
or **À la carte** to select add-ons. To install the collection directly,
use `gem install rustyruby-nobu --pre` instead of the first command.

Setup checks the Rust toolchain and offers to install missing tools.
Use `rustyrb setup --no-repl` for compilation alone or
`rustyrb setup --with learn --no-repl` for terminal learning without Evcxr.
The first native build can take several minutes. See
[build caches](docs/installed-workflow.md#native-build-caches) for reuse and cleanup.

### Try RustyRuby from GitHub

```sh
git clone https://github.com/fkchang/rustyruby.git
cd rustyruby
bin/rustyrb setup --no-repl
bin/rustyrb university
```

Use `bin/rustyrb` in place of `rustyrb` from the checkout. The learning
tools are included. Press **h** for a hint, **v** to verify and **q** to quit.

### See the Rust behind the Ruby

Open `rustyrb examples` with the learning tools installed. Choose **Look up
the crew**, press **g** to see generated Rust and **Tab** to edit the Ruby.
Follow the highlighted statement across panes. Remove `&.upcase`, leave
edit mode with **Esc** and refresh with **G**. Which call to `map` disappeared?

For the native browser on macOS, install Rust 1.100.1 with
`rustup toolchain install 1.100.1 --profile minimal` and use
`rustyrb examples --ui desktop` with GPUI installed.

### A missing method or control?

| I want to… | Start in the app | Check the result |
| --- | --- | --- |
| [Add a Ruby method](#teach-the-compiler-a-ruby-method) | `rustyrb new-ruby-feature integer_abs2` | `rustyrb feature check rustyrb_features/integer_abs2` |
| [Build a GPUI Kit control](#build-a-desktop-component) | `rustyrb new-gpui-kit-component priority_picker` | `rustyrb component check components/priority_picker` |
| [Contribute either](#send-the-same-files-upstream) | `rustyrb makepr PATH` | Review the local preview before using `--publish` |

These commands generate editable starters. Their names choose the destination.
You supply the behavior. Inside the compiler checkout add `--local` to the
generator commands to use the app paths above.

## Agent skills

The core gem includes the same guides we use in this repository.
Run `rustyrb skills` to list the files. To copy them into an app, choose
the directory your agent reads. Existing edits are preserved.

```sh
rustyrb skills install                       # .agents/skills
rustyrb skills install --to .claude/skills   # Claude Code
```

| Skill | A request to try |
| --- | --- |
| [rustyruby](.agents/skills/rustyruby/SKILL.md) | “Port this script to RustyRuby. Compare its behavior with CRuby on empty and missing input.” |
| [rustyruby-feature](.agents/skills/rustyruby-feature/SKILL.md) | “Add Integer#abs2 to my app. Test its supported range and preview the contribution.” |
| [rustyruby-gpui-component](.agents/skills/rustyruby-gpui-component/SKILL.md) | “Generate a priority picker, test disabled and reset states, and wire it into my desktop editor.” |

A compiler check, a CRuby comparison and a UI test answer different questions.
Ask the agent to show which cases it checked. Example comparisons cover the
inputs exercised. They do not prove equivalence for all Ruby programs.

## Know the vault

Write standalone programs and library rules in a statically checked subset of
Ruby. Ruby 3.4 and Prism compile the source. The resulting Rust executable runs
independently of Ruby. Standard-library programs build with rustc. Programs importing a Rust crate build with Cargo. The library example below uses Cargo.

See the [public examples](examples/README.md) for programs to run with the
installed compiler, and [experiments](experiments/README.md) for bounded
prototypes and research harnesses. The [application guide for coding
agents](docs/for_llms.md) covers the supported subset and testing workflow.

Start with [Differences from Ruby](docs/differences-from-ruby.md) for type rules,
collection limits, nil behavior, and explicitly labeled design proposals.

The [Result guide](docs/result-model.md) covers first-class error values, explicit
propagation, and ownership; try the [runnable example](examples/results/README.md).

See the [feature requests](FEATURE_REQUESTS.md) for proposed compiler extensions.

The [installed-gem workflow](docs/installed-workflow.md) covers local installation,
native tests, prerequisites, and plain versus Ruby-aware LLDB debugging.
Run `rustyrb setup` to check the environment and install missing Rust tools with
consent, or `rustyrb doctor` for diagnostics without installation/configuration
changes. Native commands also offer setup when tools are missing.

The Evcxr-backed [REPL prototype](experiments/repl/README.md) and
[source-debugging proof](experiments/debug_workflow/README.md) have additional
requirements and documented limits.

## Start with one file

```sh
printf 'puts "hello"\n' > hello.rb
rustyrb build hello.rb
./hello
```

`rustyrb build` prints the executable path; `./hello` prints `hello`. The binary
runs without Ruby. The first native build may take longer than later builds.
Use `rustyrb build --force hello.rb` to replace it after an edit, or
`rustyrb run hello.rb` to compile and run in one step.

## Test the first idea

RustyRuby's spec-style DSL compiles `describe` and `it` examples to Rust's native
test harness. It needs no Minitest gem when run with `rustyrb test`:

```sh
mkdir -p test
cat > test/first_spec.rb <<'RUBY'
describe "Addition" do
  it "adds two numbers" do
    _(2 + 3).must_equal 5
  end
end
RUBY
rustyrb test test/first_spec.rb
```

The default reporter prints `Addition`, `adds two numbers`, then
`1 example, 0 failures`. A failing expectation exits nonzero and shows its Ruby
source line. See the [first-test walkthrough](docs/installed-workflow.md#first-native-spec)
for limits and the optional Minitest-compatible forms.

## Rusty's usual — the house selection

[Nobu](docs/nobu.md) is our take on David Heinemeier Hansson’s
[“The menu is omakase”](https://rubyonrails.org/doctrine#omakase).
Install the collection for development and declare only the gems your app
uses. For your own native bindings, see the [binding example](examples/vote_report/gems/vote_label/rustyruby/itoa.rb)
and [authoring guide](docs/for_llms.md).

| Offering | Current entry point | Readiness |
| --- | --- | --- |
| Compiler and CLI | [`rustyruby`](rustyruby.gemspec), [install guide](docs/installed-workflow.md) | Compile, run, explain and test Ruby programs. |
| Terminal UI | [`rustyruby-ratatui`](packages/rustyruby-ratatui/README.md), [tutorials](docs/tutorials/README.md) | Use [Ratcn](packages/rustyruby-ratcn/README.md) for higher-level terminal components. |
| Native examples browser | [`rustyruby-learn`](packages/rustyruby-learn/README.md) | Explore Ruby idioms, guided exercises and Rust interop in the terminal or macOS app. |
| Child-process streaming | [`rustyruby-process-stream`](packages/rustyruby-process-stream/README.md) | Packaged native and CRuby APIs; macOS/Linux scope. |
| SQLite models / SeaORM | [`rustyruby-seaorm`](packages/rustyruby-seaorm/README.md), [callable models](examples/sqlite-models/README.md) | Experimental package with local-install examples. Schema/bootstrap contract is provisional; not a general migration system. |
| Desktop UI / GPUI Kit | [`rustyruby-gpui`](packages/rustyruby-gpui/README.md), [Project Desk](examples/project_desk/app.rb), [DSL study](experiments/gpui_kit/README.md) | macOS preview. Database editors also require SeaORM. |
| Web | [Topcoat](packages/rustyruby-topcoat/README.md) | Preview web framework with Toasty persistence. |
| Shared apps | [Resources](resources/README.md) | Generate terminal, desktop or web apps from a resource. |
| Full collection | [Nobu](docs/nobu.md) | The recommended interactive setup selection. |
| Interactive REPL | [REPL guide](experiments/repl/README.md) | **Experimental:** Evcxr-backed frontend with additional requirements and its own supported subset. |

**[RustyRuby University](packages/rustyruby-learn/README.md#rustyruby-university)**
walks you through five exercises and resumes at the first unfinished step.
The [examples browser](packages/rustyruby-learn/README.md) shares the editor.
Edit highlighted Ruby source in a learner copy. Save keeps the draft, and
Reset restores that copy from the shipped example. Run, Run specs, and Verify
exercise save the draft before starting. Stop cancels an active job.
Both shells use `$XDG_DATA_HOME/rustyruby/examples` or
`~/.local/share/rustyruby/examples` by default. Use `--workspace PATH` to choose
a different directory and `--build-only` to print the artifact and workspace
paths.

## Add a Ruby feature or GPUI Kit component

If your app needs a missing Ruby method, you can implement it locally and
contribute the same files. Start in your app with an installed `rustyrb`.
From the RustyRuby checkout, use `bin/rustyrb` and add `--local` to the
generator commands to get the paths shown here.

### Teach the compiler a Ruby method

```sh
rustyrb new-ruby-feature integer_abs2
```

The generator gives you a working `Integer#itself` example. To try
`Integer#abs2`, replace `rustyrb_features/integer_abs2/binding.rb` with this
conversion for signed 64-bit integers. The square must fit in that range.

```ruby
expression(:abs2, receiver: :int, returns: :int) do |n|
  %Q{(#{n}).checked_pow(2).expect("abs2 overflow")}
end
```

Put the behavior you expect in `rustyrb_features/integer_abs2/example.rb`.

```ruby
puts (-7).abs2
puts 0.abs2
puts 42.abs2
```

```sh
rustyrb feature check rustyrb_features/integer_abs2
rustyrb run --plugin ./rustyrb_features/integer_abs2/binding.rb rustyrb_features/integer_abs2/example.rb
```

The check runs the example under CRuby and as a compiled native program.
Both must succeed and print the same output. Expect `49`, `0` and `1764` on separate lines. Replace the last path with your own entry point to use the binding in your app. Changes to Ruby grammar or type inference still need
compiler work. [Open an issue](https://github.com/fkchang/rustyruby/issues)
if you're unsure where to start.

### Build a desktop component

With GPUI and SeaORM installed, generate a field adapter, edit its Rust
implementation and tests, then try the sample on macOS with Rust 1.100.1.

```sh
rustyrb new-gpui-kit-component priority_picker
rustyrb component demo components/priority_picker
rustyrb component check components/priority_picker
```

Inside your app's `desktop` block, use
`use_component :priority_picker, from: 'components/priority_picker'`.
See the [component guide](packages/rustyruby-gpui/docs/contributing-components.md)
for other kinds and the native test contract.

### Send the same files upstream

Update the bundle README and examples, then review the file list in
`component.json`. Only check bundles you trust. Their code runs locally.

```sh
rustyrb makepr rustyrb_features/integer_abs2
# Or use the component directory
rustyrb makepr components/priority_picker
```

`makepr` runs the appropriate check and previews the files locally.
When you're happy with the result, sign in with `gh auth login` and
explicitly request a draft PR.

```sh
rustyrb makepr rustyrb_features/integer_abs2 --publish \
  --summary "Support Integer#abs2 when the square fits in a signed 64-bit integer"
```

This checks again, creates a temporary clone of upstream main, and commits
only the declared bundle files. It creates or uses your GitHub fork, pushes
a new branch and opens a draft PR against `fkchang/rustyruby`. The owner
pushes a new branch directly. Your app's remotes, history and staging area
stay local. Git needs a configured author. Without GitHub CLI, use
`rustyrb feature export PATH --out DIR` or `rustyrb component export PATH --out DIR`.

Prefer Rake? Add `require "rustyruby/tasks"` to your app's Rakefile. The
checkout includes these tasks. Use them in place of the CLI commands.

```sh
rake 'new:ruby_feature[integer_abs2]'
rake 'new:gpui_kit_component[priority_picker]'
rake 'makepr[rustyrb_features/integer_abs2]'
rake 'makepr[rustyrb_features/integer_abs2]' PUBLISH=1 SUMMARY="Describe the behavior and limits"
```

## Try the Ruby Koans

Run `ruby koans/verify.rb` to compare the same Minitest lessons under CRuby and compiled Rust, and exercise the vote report and [team availability CLI](examples/team_strength_percentage/README.md). The [chapter guide](koans/README.md) includes exercises and an installed-gem walkthrough.

## Write, package, and test a three-class app

The [vote report](examples/vote_report/votes.rb) composes [Report](examples/vote_report/lib/report.rb), [Tally](examples/vote_report/lib/tally.rb), and [VoteLabel](examples/vote_report/gems/vote_label/lib/vote_label_class.rb). It counts votes in a hash and prints candidates in first-seen order. The entry point is the same for CRuby and rustyruby.

```sh
cd examples/vote_report
bundle install
bundle exec ruby votes.rb pear apple pear
rustyrb votes.rb -- pear apple pear
./votes pear apple pear
bundle exec ruby test/report_test.rb
rustyrb test
```

Both programs print `pear: 2` followed by `apple: 1`. The [same four Minitest methods](examples/vote_report/test/report_test.rb) run under CRuby and Rust's native test harness. The native runner discovers `*_test.rb`, `test_*.rb`, and `*_spec.rb` under the selected directory (default `test`), or accepts file paths. It supports ordinary `test_*` methods with `assert_equal`, boolean `assert`, and boolean `refute`. A failed assertion prints its Ruby file and line and exits nonzero.

**RustyRuby's spec-style DSL is the recommended native test style**, with nested
`describe`/`it` descriptions and basic expectations. `rustyrb test` prints
documentation-style output by default; `--format native` selects Rust's normal
harness output. The same syntax can test a hand-written Rust crate through an
explicit [typed binding](experiments/spec_workflow/README.md#test-hand-written-rust);
the production crate remains Rust. Class-based Minitest-compatible tests remain
supported, and the DSL can run under CRuby with Minitest installed. Hooks, mocks,
`let`, and `subject` remain outside the native subset.

**Libraries.** `require_relative` follows a source file. For `require "vote_label"`, Bundler selects the gem from the project's Gemfile and lockfile. The [gemspec](examples/vote_report/gems/vote_label/vote_label.gemspec) advertises a JSON manifest through `metadata["rustyruby.features"]`. Each feature declares a Ruby source file, a compiler binding, or both. A source-only package needs just the source entry. This example's [native entry](examples/vote_report/gems/vote_label/rustyruby/vote_label.rb) uses `rust_import` and then imports the same Ruby class as CRuby. Its [binding](examples/vote_report/gems/vote_label/rustyruby/itoa.rb) declares the crate version and supported operation. The application only sees `VoteLabel`. To use the bound Rust API directly, run `../../bin/rustyrb raw_decimal.rb` in the example directory. [Raw crate example](examples/vote_report/raw_decimal.rb). Bundled native builds persist Cargo's selected versions in `rustyruby-locks/`, one lock per declared dependency set. Commit these alongside Gemfile.lock.

**Current subset.** An ordinary class can initialize typed fields, expose readers, invoke instance methods, and pass instances between methods. Field types come from constructor calls and one inferred argument signature is supported per method. Instance mutation after construction, inheritance of ordinary classes, and reopening classes are outside this subset. Hashes preserve insertion order, support String, Symbol and Integer keys, and infer homogeneous types including nested hashes. `Hash.of(Symbol, String).new` creates an empty typed hash; value types may recursively use `Hash.of`. Hash aliases share mutations through nested access, helpers, and fields. The supported surface includes literals, scalar defaults, indexed assignment, integer `+=`, lookup, `fetch`, `keys`, `values`, `key?`, pair iteration, and stable `sort_by`. A defaultless indexed lookup produces an optional value. Arrays also support `find` and `group_by` with a single-expression block in application mode.

The [RSpec acceptance spec](spec/developer_ux_spec.rb) exercises the one-line UX and runs the vote report at three stages: all-local classes, a Ruby-only path gem, and a gem with an internal Rust dependency. Run `rspec spec/developer_ux_spec.rb` from the repository root.

## Native desktop apps with GPUI Kit

[StreamWeaver](https://github.com/fkchang/stream_weaver) inspired the
[GPUI Kit desktop DSL](packages/rustyruby-gpui/README.md). The idea is
to describe the interface you want in Ruby. In
[Project Desk](examples/project_desk/app.rb), one line in the task editor
gives you a searchable picker for the project a task belongs to:

```ruby
field :project, searchable: true
```

RustyRuby uses the model's association to build the picker and compiles the
app to a native GPUI Kit executable.

## Interactive Ratatui tutorials

[StreamWeaver](https://github.com/fkchang/stream_weaver) lets you describe a
web interface in Ruby. [StreamWeaverCharm](https://github.com/fkchang/stream_weaver_charm)
brings that idea to the terminal. When you press a key, a Ruby block changes
the state and the view runs again to show the result.

Try the [counter](docs/tutorials/counter.md). In [direct Ruby](examples/tutorials/counter/direct.rb),
you draw the screen, read a key and loop. In the
[StreamWeaver-style version](examples/tutorials/counter/stream_weaver.rb),
`on_key 'right'` increments the counter and `view` shows its new value.
RustyRuby compiles both versions to native Rust using Ratatui.
[Explore all three tutorials](docs/tutorials/README.md).

The tutorials use the installable [rustyruby-ratatui package](packages/rustyruby-ratatui/README.md) through ordinary Bundler `require` entries. Its guide includes a small independent app, the native API, and clean install/build commands. The tutorial sources build without `--plugin`.

## Run a program

From the project root with Ruby 3.4 active:

```sh
ruby examples/programs/scores.rb 72 91 85
rustyrb run examples/programs/scores.rb -- 72 91 85
rustyrb explain examples/programs/scores.rb:2
rustyrb build --release examples/programs/scores.rb
./scores 72 91 85
```

CRuby, `rustyrb run`, and the built executable all print `91`.
Use `--out PATH` to choose the binary path and `--force` to replace a prior build.
The call to `first_at_least(scores, 80)` supplies enough information to infer
the helper’s input types. The generated function borrows the integer slice
and returns an optional integer. `explain` shows the Ruby line, the
corresponding Rust, and the reason for borrowing. To read the full native
program or compile it yourself, run `rustyrb emit examples/programs/scores.rb > scores.rs`.

Program mode accepts UTF-8 command-line arguments and uses signed 64-bit
integers. Source string literals currently support printable ASCII. CRuby can represent larger integers. The executable reports a range
error when a parsed value exceeds the native type’s bounds. Generated Rust
locations are mapped at line granularity. Invalid ASCII argument diagnostics
are tested against CRuby 3.4.10. Quoting of invalid non-ASCII input can differ
from CRuby under a UTF-8 locale.

See the [public example index](examples/README.md) for the runnable set. Run
`ruby spec/verify.rb` for the program and library checks.

## Render HTML with Ruby methods and blocks

```sh
rustyrb run examples/phlex/score_card.rb
rustyrb run examples/phlex/nested_cards.rb -- 'A & B qualified'
rustyrb explain examples/phlex/score_card.rb:7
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
rustyrb run examples/score_report/classify.rb -- 79 80 95
printf 'Zoe,95\nAda & Bo,80\nbad row\n' | rustyrb run examples/score_report/list.rb
rustyrb build --release examples/score_report/report.rb --out ./score-report
printf 'Zoe,95\nAda & Bo,80\nbad row\n' | ./score-report
rustyrb explain examples/score_report/report.rb examples/score_report/rules.rb:2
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
owned collection of matching records. Direct local array aliases share storage. Recursion and mutable hash
aliasing are outside this subset. See the [example progression](examples/README.md)
and run `ruby spec/verify_score_report.rb` for the focused comparison with CRuby
and Phlex.

## Generate a crate

From the project root, run this with Ruby 3.4 active (verified with Ruby 3.4.10
and Prism 1.9.0). Choose a new directory under an existing parent for the output.

```sh
ruby bin/rustyrb '--param=[i64]' --param=i64 --out /tmp/threshold_rules spec/fixtures/threshold_search.rb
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
rustyruby_rules = { path = "/tmp/threshold_rules" }
```

```rust
use rustyruby_rules::first_at_least;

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

## Optional compiler references

RustyRuby uses Prism directly. Both projects below are optional for building
and testing RustyRuby.

- [Ruby2JS](https://github.com/ruby2js/ruby2js) translates Ruby to JavaScript.
- [Roundhouse](https://github.com/rubys/roundhouse) compiles Rails applications
  to several targets. Our [tooling study](docs/roundhouse-tooling-findings.md)
  looks at how it maps generated code back to Ruby source.

To follow the studies locally, run these commands from the RustyRuby checkout.
Git ignores the resulting `reference/` directory.

```sh
mkdir -p reference
git clone https://github.com/ruby2js/ruby2js.git reference/ruby2js
git clone https://github.com/rubys/roundhouse.git reference/roundhouse
```
