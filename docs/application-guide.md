# Building applications with RustyRuby

[← RustyRuby](../README.org)

## Rusty's usual — the house selection

[Nobu](nobu.md) is our take on David Heinemeier Hansson’s
[“The menu is omakase”](https://rubyonrails.org/doctrine#omakase).
Install the collection for development and declare only the gems your app
uses. For your own native bindings, see the [binding example](../examples/vote_report/gems/vote_label/rustyruby/itoa.rb)
and [authoring guide](for_llms.md).

| Offering | Current entry point | Readiness |
| --- | --- | --- |
| Compiler and CLI | [`rustyruby`](../rustyruby.gemspec), [install guide](installed-workflow.md) | Compile, run, explain and test Ruby programs. |
| Terminal UI | [`rustyruby-ratatui`](../packages/rustyruby-ratatui/README.md), [tutorials](tutorials/README.md) | Use [Ratcn](../packages/rustyruby-ratcn/README.md) for higher-level terminal components. |
| Native examples browser | [`rustyruby-learn`](../packages/rustyruby-learn/README.md) | Explore Ruby idioms, guided exercises and Rust interop in the terminal or macOS app. |
| Child-process streaming | [`rustyruby-process-stream`](../packages/rustyruby-process-stream/README.md) | Packaged native and CRuby APIs; macOS/Linux scope. |
| SQLite models / SeaORM | [`rustyruby-seaorm`](../packages/rustyruby-seaorm/README.md), [callable models](../examples/sqlite-models/README.md) | Experimental package with local-install examples. Schema/bootstrap contract is provisional; not a general migration system. |
| Desktop UI / GPUI Kit | [`rustyruby-gpui`](../packages/rustyruby-gpui/README.md), [Project Desk](../examples/project_desk/app.rb), [DSL study](../experiments/gpui_kit/README.md) | macOS preview. Database editors also require SeaORM. |
| Web | [Topcoat](../packages/rustyruby-topcoat/README.md) | Preview web framework with Toasty persistence. |
| Shared apps | [Resources](../resources/README.md) | Generate terminal, desktop or web apps from a resource. |
| Full collection | [Nobu](nobu.md) | The recommended interactive setup selection. |
| Interactive REPL | [REPL guide](../experiments/repl/README.md) | **Experimental:** Evcxr-backed frontend with additional requirements and its own supported subset. |

**[RustyRuby University](../packages/rustyruby-learn/README.md#rustyruby-university)**
walks you through five exercises and resumes at the first unfinished step.
The [examples browser](../packages/rustyruby-learn/README.md) shares the editor.
Edit highlighted Ruby source in a learner copy. Save keeps the draft, and
Reset restores that copy from the shipped example. Run, Run specs, and Verify
exercise save the draft before starting. Stop cancels an active job.
Both shells use `$XDG_DATA_HOME/rustyruby/examples` or
`~/.local/share/rustyruby/examples` by default. Use `--workspace PATH` to choose
a different directory and `--build-only` to print the artifact and workspace
paths.

## Write, package, and test a three-class app

The [vote report](../examples/vote_report/votes.rb) composes [Report](../examples/vote_report/lib/report.rb), [Tally](../examples/vote_report/lib/tally.rb), and [VoteLabel](../examples/vote_report/gems/vote_label/lib/vote_label_class.rb). It counts votes in a hash and prints candidates in first-seen order. The entry point is the same for CRuby and rustyruby.

```sh
cd examples/vote_report
bundle install
bundle exec ruby votes.rb pear apple pear
rustyrb votes.rb -- pear apple pear
./votes pear apple pear
bundle exec ruby test/report_test.rb
rustyrb test
```

Both programs print `pear: 2` followed by `apple: 1`. The [same four Minitest methods](../examples/vote_report/test/report_test.rb) run under CRuby and Rust's native test harness. The native runner discovers `*_test.rb`, `test_*.rb`, and `*_spec.rb` under the selected directory (default `test`), or accepts file paths. It supports ordinary `test_*` methods with `assert_equal`, boolean `assert`, and boolean `refute`. A failed assertion prints its Ruby file and line and exits nonzero.

**RustyRuby's spec-style DSL is the recommended native test style**, with nested
`describe`/`it` descriptions and basic expectations. `rustyrb test` prints
documentation-style output by default; `--format native` selects Rust's normal
harness output. The same syntax can test a hand-written Rust crate through an
explicit [typed binding](../experiments/spec_workflow/README.md#test-hand-written-rust);
the production crate remains Rust. Class-based Minitest-compatible tests remain
supported, and the DSL can run under CRuby with Minitest installed. Hooks, mocks,
`let`, and `subject` remain outside the native subset.

**Libraries.** `require_relative` follows a source file. For `require "vote_label"`, Bundler selects the gem from the project's Gemfile and lockfile. The [gemspec](../examples/vote_report/gems/vote_label/vote_label.gemspec) advertises a JSON manifest through `metadata["rustyruby.features"]`. Each feature declares a Ruby source file, a compiler binding, or both. A source-only package needs just the source entry. This example's [native entry](../examples/vote_report/gems/vote_label/rustyruby/vote_label.rb) uses `rust_import` and then imports the same Ruby class as CRuby. Its [binding](../examples/vote_report/gems/vote_label/rustyruby/itoa.rb) declares the crate version and supported operation. The application only sees `VoteLabel`. To use the bound Rust API directly, run `../../bin/rustyrb raw_decimal.rb` in the example directory. [Raw crate example](../examples/vote_report/raw_decimal.rb). Bundled native builds persist Cargo's selected versions in `rustyruby-locks/`, one lock per declared dependency set. Commit these alongside Gemfile.lock.

**Current subset.** An ordinary class can initialize typed fields, expose readers, invoke instance methods, and pass instances between methods. Field types come from constructor calls and one inferred argument signature is supported per method. Instance mutation after construction, inheritance of ordinary classes, and reopening classes are outside this subset. Hashes preserve insertion order, support String, Symbol and Integer keys, and infer homogeneous types including nested hashes. `Hash.of(Symbol, String).new` creates an empty typed hash; value types may recursively use `Hash.of`. Hash aliases share mutations through nested access, helpers, and fields. The supported surface includes literals, scalar defaults, indexed assignment, integer `+=`, lookup, `fetch`, `keys`, `values`, `key?`, pair iteration, and stable `sort_by`. A defaultless indexed lookup produces an optional value. Arrays also support `find` and `group_by` with a single-expression block in application mode.

The [RSpec acceptance spec](../spec/developer_ux_spec.rb) exercises the one-line UX and runs the vote report at three stages: all-local classes, a Ruby-only path gem, and a gem with an internal Rust dependency. Run `rspec spec/developer_ux_spec.rb` from the repository root.

## Native desktop apps with GPUI Kit

[StreamWeaver](https://github.com/fkchang/stream_weaver) inspired the
[GPUI Kit desktop DSL](../packages/rustyruby-gpui/README.md). The idea is
to describe the interface you want in Ruby. In
[Project Desk](../examples/project_desk/app.rb), one line in the task editor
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

Try the [counter](tutorials/counter.md). In [direct Ruby](../examples/tutorials/counter/direct.rb),
you draw the screen, read a key and loop. In the
[StreamWeaver-style version](../examples/tutorials/counter/stream_weaver.rb),
`on_key 'right'` increments the counter and `view` shows its new value.
RustyRuby compiles both versions to native Rust using Ratatui.
[Explore all three tutorials](tutorials/README.md).

The tutorials use the installable [rustyruby-ratatui package](../packages/rustyruby-ratatui/README.md) through ordinary Bundler `require` entries. Its guide includes a small independent app, the native API, and clean install/build commands. The tutorial sources build without `--plugin`.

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
aliasing are outside this subset. See the [example progression](../examples/README.md)
and run `ruby spec/verify_score_report.rb` for the focused comparison with CRuby
and Phlex.
