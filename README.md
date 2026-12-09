# ruby2rust

Write standalone programs and library rules in a statically checked subset of
Ruby. Ruby 3.4 and Prism compile the source. The resulting Rust executable runs
independently of Ruby. Standard-library programs build with rustc. Programs importing a Rust crate build with Cargo. The library example below uses Cargo.

See the [application guide for coding agents](docs/for_llms.md) for the supported subset, commands, and testing workflow.

See the [feature requests](FEATURE_REQUESTS.md) for proposed compiler extensions.

The [installed-gem workflow](docs/installed-workflow.md) covers local installation,
native tests, prerequisites, and plain versus Ruby-aware LLDB debugging.
Run `ruby2rust setup` to check the environment and install missing Rust tools with
consent, or `ruby2rust doctor` for diagnostics without installation/configuration
changes. Native commands also offer setup when tools are missing.

An [experimental scalar REPL](examples/repl/README.md) uses Evcxr to retain native
values between Ruby submissions. It requires the optional Evcxr 0.23.x backend,
Rust 1.98+, and `rust-src`; use `ruby2rust repl` after installing those prerequisites.

Try the [compile, test, and source-debugging walkthrough](examples/debug_workflow/README.md)
for a multi-file program with persistent debug builds and Ruby-aware LLDB commands.

## Start with one file

```sh
printf 'puts "hello"\n' > hello.rb
bin/ruby2rust hello.rb
./hello
```

The first command invocation builds and runs the source. The executable stays in the current directory. Subsequent runs refresh a binary previously built from that same source. Pass arguments after `--`. Use `ruby2rust build --out PATH` to pick a different destination.

## Try the Ruby Koans

Run `ruby koans/verify.rb` to compare the same Minitest lessons under CRuby and compiled Rust, and exercise the vote report and [team availability CLI](examples/team_strength_percentage/README.md). The [chapter guide](koans/README.md) includes exercises and an installed-gem walkthrough.

## Write, package, and test a three-class app

The [vote report](examples/vote_report/votes.rb) composes [Report](examples/vote_report/lib/report.rb), [Tally](examples/vote_report/lib/tally.rb), and [VoteLabel](examples/vote_report/gems/vote_label/lib/vote_label_class.rb). It counts votes in a hash and prints candidates in first-seen order. The entry point is the same for CRuby and ruby2rust.

```sh
cd examples/vote_report
bundle install
bundle exec ruby votes.rb pear apple pear
../../bin/ruby2rust votes.rb -- pear apple pear
./votes pear apple pear
bundle exec ruby test/report_test.rb
../../bin/ruby2rust test
```

Both programs print `pear: 2` followed by `apple: 1`. The [same four Minitest methods](examples/vote_report/test/report_test.rb) run under CRuby and Rust's native test harness. The native runner discovers `*_test.rb`, `test_*.rb`, and `*_spec.rb` under the selected directory (default `test`), or accepts file paths. It supports ordinary `test_*` methods with `assert_equal`, boolean `assert`, and boolean `refute`. A failed assertion prints its Ruby file and line and exits nonzero.

**Minitest::Spec is the recommended style for new tests**, with nested
`describe`/`it` descriptions and basic expectations. `ruby2rust test` prints
documentation-style output by default; `--format native` selects Rust's normal
harness output. Class-based Minitest tests remain supported. The
[walkthrough](examples/spec_workflow/README.md) also demonstrates specs of a
hand-written Rust crate through a typed binding. Hooks, mocks, `let`, and
`subject` remain outside the subset.

**Libraries.** `require_relative` follows a source file. For `require "vote_label"`, Bundler selects the gem from the project's Gemfile and lockfile. The [gemspec](examples/vote_report/gems/vote_label/vote_label.gemspec) advertises a JSON manifest through `metadata["ruby2rust.features"]`. Each feature declares a Ruby source file, a compiler binding, or both. A source-only package needs just the source entry. This example's [native entry](examples/vote_report/gems/vote_label/ruby2rust/vote_label.rb) uses `rust_import` and then imports the same Ruby class as CRuby. Its [binding](examples/vote_report/gems/vote_label/ruby2rust/itoa.rb) declares the crate version and supported operation. The application only sees `VoteLabel`. To use the bound Rust API directly, run `../../bin/ruby2rust raw_decimal.rb` in the example directory. [Raw crate example](examples/vote_report/raw_decimal.rb). Bundled native builds persist Cargo's selected versions in `ruby2rust-locks/`, one lock per declared dependency set. Commit these alongside Gemfile.lock.

**Current subset.** An ordinary class can initialize typed fields, expose readers, invoke instance methods, and pass instances between methods. Field types come from constructor calls and one inferred argument signature is supported per method. Instance mutation after construction, inheritance of ordinary classes, and reopening classes are outside this subset. Hashes preserve insertion order, support String, Symbol and Integer keys, and infer homogeneous types. The supported surface includes literals, scalar defaults, indexed assignment, integer `+=`, lookup, `fetch`, `keys`, `values`, `key?`, pair iteration, and stable `sort_by`. A defaultless indexed lookup produces an optional value. Arrays also support `find` and `group_by` with a single-expression block in application mode.

The [RSpec acceptance spec](spec/developer_ux_spec.rb) exercises the one-line UX and runs the vote report at three stages: all-local classes, a Ruby-only path gem, and a gem with an internal Rust dependency. Run `rspec spec/developer_ux_spec.rb` from the repository root.

## Write a Sinatra-style route for Warp

```ruby
get '/hello/:name' do |name|
  "Hello, #{name}!"
end
```

```sh
bin/ruby2rust run --plugin ./examples/bindings/warp.rb examples/warp/hello.rb
# In another terminal
curl 'http://127.0.0.1:4567/hello/Forrest'
```

The response body is `Hello, Forrest!`. The compiled executable uses Warp and Tokio and runs independently of Ruby. Set `PORT` to choose another port. To keep a binary, use `bin/ruby2rust build --plugin ./examples/bindings/warp.rb examples/warp/hello.rb --out hello-server`.

The adapter supports GET routes, literal path segments, named string captures, and string responses. Block parameters receive captures in path order. Captures are percent-decoded once. UTF-8 decoding replaces invalid bytes. Routes are tried in declaration order and must consume the path. Route blocks can call Ruby-defined helpers. The example also runs under Sinatra 4.2.1. Both return the same greeting for an encoded name. Warp serves the greeting as plain text and returns 405 for POST on this GET route. Sinatra defaults to HTML and returns 404 for that POST. Sinatra's `params` hash, other HTTP verbs, JSON bodies, and middleware remain future work.

`ruby spec/verify_warp.rb` compiles the emitted Rust and drives the generated filter with Warp's in-process HTTP request harness. This works without opening a listening socket.

## A Rails-style resource on Loco

[The posts example](examples/loco/posts.rb) declares the HTTP actions and a title validation in Ruby. Loco owns boot, migrations, and the SQLite entity. The adapter generates the controller for this particular schema. The presence rule runs on creates through the generated controller. Other ways of writing to the database bypass it.

```ruby
resources :posts, only: [:create, :show]

class Post < ApplicationRecord
  validates :title, presence: true
end
```

Inspect the generated Rust with `bin/ruby2rust loco-controller examples/loco/posts.rb`. Run the experiment with Ruby 3.4+:

```sh
./examples/loco/prepare
RUSTUP_TOOLCHAIN=1.94.0 ruby spec/verify_loco.rb target/loco/posts_reference
```

Preparation installs missing tools and generates a native Loco SQLite scaffold under `target/loco`. On systems already running a newer Rust toolchain, omit `RUSTUP_TOOLCHAIN=1.94.0`. The verifier compares the reference controller, the Ruby resource without validation, and the checked-in example. Each uses a disposable database. Launch the Ruby version with `PORT=5151 ./examples/loco/run`. It keeps demo data in `target/loco/posts_demo.sqlite` across runs. The public endpoints are `POST /api/posts` with a JSON body such as `{"title":"First post"}`, and `GET /api/posts/{id}`. For the compiler checks alone, run `ruby spec/verify_loco.rb --ruby-only`.

### Edit a running Loco app

From the repo root, run `PORT=5151 bin/dev` with Ruby 3.4+ after the one-time `./examples/loco/prepare`. This starts the split-file example. You can also pass an app directory to `bin/dev`. The split example has Ruby routes, a model, a controller, and a Phlex view. Loco supplies the posts migration.

To see the browser page, create a post and use the returned ID:

```sh
curl -s -H 'Content-Type: application/json' -d '{"title":"Ada & Bo"}' http://localhost:5151/api/posts
# For a response with id 1:
open http://localhost:5151/posts/1
```

`GET /api/posts/1` returns the same row as JSON. The browser route in [routes.rb](examples/loco/config/routes.rb) dispatches to [PostsController#show](examples/loco/app/controllers/posts_controller.rb), which loads the row and renders [PostPage](examples/loco/app/views/posts/show.rb). Change the heading in the view, save, and refresh the page after the restart. Inspect the generated controller and renderer with `bin/ruby2rust loco-controller examples/loco`. This first HTML action supports lookup by ID and rendering a Phlex component with the post's title.

To try validation, create a blank post:

```sh
curl -i -H 'Content-Type: application/json' -d '{"title":""}' http://localhost:5151/api/posts
```

The example starts with validation off and returns 201. Uncomment `validates :title, presence: true` in [app/models/post.rb](examples/loco/app/models/post.rb), save, and repeat the request. The rebuilt server returns 422. Earlier posts remain accessible. Edit [config/routes.rb](examples/loco/config/routes.rb) to remove `:create` and the next build drops the POST route.

The watcher keeps the previous process serving while Cargo builds. A rejected Ruby edit reports the source file and line. A successful build restarts the process on the same port. Each app has its own build cache and development SQLite database under `target/loco/dev/`. Use Ctrl-C to stop.

Measure the edit loop on your machine with `ruby spec/verify_loco_dev.rb`. The spec edits a temporary app and times a real request across a restart. Use `--in-process` in environments that restrict sockets to exercise the same watcher, compiler, Loco router, and database over named pipes.

On one local Mac run with the socket-free transport and a fresh build directory, startup took 58.4 s. With the build cache warm, enabling the title validation took 2.8 s from save to the first 422 response. Removing it took 3.9 s to the first 201. Removing and restoring the create route took 3.3 s and 3.4 s respectively.

## Write a deployment workflow in Ruby

Start with [workflow.rb](examples/mass_deploy/workflow.rb). The confirmation calls a normal Ruby method, `deploy_selected`. It discovers candidates through [deployments.rb](examples/mass_deploy/deployments.rb), waits for admin if selected, stops on its failure, then waits for up to four concurrent workers with `Parallel.map`. Change `first = "admin"` or the early return to edit the policy. The list of available services comes from the runner at startup.

From the repo root, run either form and type **y** followed by **Enter**:

```sh
ruby examples/mass_deploy/workflow.rb
bin/ruby2rust build examples/mass_deploy/workflow.rb --out ./deploy-workflow
./deploy-workflow
```

CRuby uses the `parallel` gem and standard-library `open3`. ruby2rust recognizes these imports and emits scoped Rust threads and subprocess calls. The default subprocess is a [Ruby replay executable](examples/mass_deploy/replay_runner), so the fixture walkthrough uses Ruby for that child process in both cases. Each worker prints its output when it finishes. Exit status 1 reports a failed batch.

The first optional argument selects a recording file or directory of single-service JSONL recordings. The second selects the runner executable. Its `systems PATH` command prints one selected service per line. Its `run PATH NAME` command runs one service and reports success or failure through its exit status. This boundary lets tests substitute a runner whose workers must overlap. For a recording of interleaved output from an entire mass deploy, use the separate terminal viewer below.

`ruby spec/verify_deploy_workflow.rb` compares CRuby and the compiled binary on the supplied admin recording, on worker overlap and failures, and after two application-only policy edits.

## Mass Deploy simulation

[The Ruby app](examples/mass_deploy/app.rb) declares a timed deployment plan, table, status labels and keys. From the repo root:

```sh
bin/ruby2rust run --plugin ./examples/bindings/timed_batch.rb examples/mass_deploy/app.rb -- --test
```

Press **y** to start, **n** to cancel at confirmation, and **q** to quit. Admin takes two seconds. Billing-engine and marketing then start together and finish three and four seconds later, respectively. The completed table stays on screen until you quit.

The original Rancher tool classifies the seeded card as `admin` and `billing-engine`, with `labs` deployed separately. The example adds `marketing` to exercise overlap. To run just the original pair, append `admin billing-engine` after `--test`. The simulation uses local monotonic time and a static plan. Running it requires no Jira, Rancher or credentials.

`ruby spec/verify_mass_deploy.rb` drives the native binary through a pseudo-terminal. It checks cancellation, ordered and overlapping starts, individual completion times, a Ruby duration edit, automatic progress, and terminal cleanup. For a manual walkthrough, set `RUBY2RUST_MANUAL_CLOCK=1` and press **.** to advance one second.

**Source comparison.** Using `o200k_base`, excluding comment-only and blank lines, the Ruby example is 161 tokens. The original 236-line entry point is 1,725 tokens and also handles Jira, subprocess output, failures, and speech. The original timer/progress loop alone (lines 150–179) is 290 tokens, including speech notifications. The new plan declaration is 52. The [Ruby binding](examples/bindings/timed_batch.rb) and [Rust runtime](examples/bindings/_timed_batch.rs) together cost roughly 3,400 tokens. They implement the scheduling and UI behavior that the application omits. These counts describe the initial timer-only implementation.

### Replay the admin session

```sh
bin/ruby2rust run --plugin ./examples/bindings/timed_batch.rb examples/mass_deploy/app.rb -- --replay examples/mass_deploy/admin-v4512.jsonl
```

Press **y** to replay, **End** to skip to the final event, and **q** to close. Replay reads the systems from the recording and shows the last 12 output lines. The v4512 fixture contains the supplied admin migration, Airbrake, upgrade, and rollout messages. The timestamps, `deploying admin` marker, completion marker and exit status are synthetic. The PTY spec also exercises an injected failure and a truncated file.

The [recorder handoff](examples/mass_deploy/recorder-prompt.md) defines the JSONL format for capturing future runs in the original Ruby tool.

## Interactive Ratatui tutorials

Build Hello Ratatui, a counter, and a modal JSON editor in two Ruby styles. Each lesson pairs explicit Ratatui calls with a StreamWeaver-style view and key handlers. Start with the [tutorial index](docs/tutorials/README.md).

The tutorials use the installable [ruby2rust-ratatui package](packages/ruby2rust-ratatui/README.md) through ordinary Bundler `require` entries. Its guide includes a small independent app, the native API, and clean install/build commands. The tutorial sources build without `--plugin`.

## Compose ratcn components

The [review panel](docs/ratcn-components.md) mounts a Ruby-defined checkbox/button pair twice. The direct and StreamWeaver-style applications use real ratcn widgets, keyboard focus, and action routing. The [one-button example](docs/ratcn-components.md#swap-the-component-set) builds the same Ruby-defined component with either ratcn or plain Ratatui.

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
owned collection of matching records. Direct local array aliases share storage. Recursion and mutable hash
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
