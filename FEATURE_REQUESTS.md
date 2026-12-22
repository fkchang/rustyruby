# Feature requests

## REPL backend exploration

The [Rust REPL backend study](experiments/repl/STUDY.md) led to an
[experimental scalar frontend](experiments/repl/README.md) over Evcxr 0.23.x.
It retains values, emits only new executable statements, and resets on native
failure rather than replaying earlier effects. Richer incremental compilation,
backend error mapping, data structures, bindings, and optional-backend packaging
remain work. IRust's inspected replay model is not the selected state contract.

## Method-level Ruby acceleration

The [Rusby study](docs/studies/rusby-method-compilation-study.md) explores opt-in native
methods with unchanged Ruby callers, a possible Rails-acceleration path. It
records useful syntax candidates and native-boundary requirements. A method
marker, shared-library/CRuby bridge, and explicit Ruby/native execution modes
remain proposals; automatic first-request benchmarking is not the recommended
design. The existing Levenshtein contract could validate a first extension proof.

## Algorithm-port findings

The [strsim spec study](experiments/strsim_spec/STUDY.md) runs one shared behavioral
contract against upstream Rust, CRuby, and compiled Ruby. Its two discovered
compiler gaps are now fixed: numeric local `+=` is supported, and owned helper
and conditional results end temporary borrow guards before local storage drops.
The source workarounds have been removed. `spec/verify_assignment_returns.rb`
protects these fixes; the study does not claim performance parity with upstream.

## Standalone database access and concurrency direction

Next practical experiment: SeaORM behind an ActiveRecord-style API, usable by
standalone scripts and terminal applications as well as web handlers. The
[async, concurrency, and database design note](docs/studies/async-concurrency-and-database-direction.md)
records the agreed readability goal, proposed `.await` / `concurrently` /
`parallel_map` vocabulary, open execution contracts, and a bounded database
proof covering queries, persistence, updates, transactions, and failure tests.
Rust mechanisms should be clear; compatibility with Ruby concurrency APIs is
not required. The syntax and standalone database implementation remain proposed.

## Language direction and complete development cycle

IDE debugger expansion is currently on hold. The working LLDB proof and
[resume checkpoint](experiments/debug_workflow/NEXT_STEPS.md) are preserved for a future decision.

The [language and tooling study](docs/studies/language-and-tooling-study.md) records the
goal of authoring new rustyruby applications with compile, test, and source-level
debugging support. Ruby syntax is not a ceiling: preserve a familiar compatible
core and explore explicit Rust-oriented extensions. The study order is
Roundhouse, Crisp, Ipê, then Fable. It includes proposed acceptance criteria and
the open question of whether Ruby familiarity reduces total agent task cost.

## Project-local and gem-provided conversions

The first implementation supports opt-in expression and iteration conversions for zero-argument receiver calls. The score report exercises integer-array `sum` and array `each_with_index`. See the [usage and examples](docs/extensions.org#03-teach-the-compiler-a-ruby-method). Future candidates include conversions with positional arguments and `find_index` with an optional result.

## Ruby wrappers for native libraries

The StreamWeaver-style screen plugin expands Ruby declarations into the existing Ratatui binding. Its implementation repeatedly checks block shape, literal keywords and allowed values against the Prism tree. A candidate for the next wrapper is a shared Ruby API for declaring those rules. Measure both the application source and the code a binding author has to maintain. The upstream Charm counter is a separate test of persistent state, key handlers and redraw.

## Explicit boundary types — planned

Infer types from Ruby expressions and callers. When there is insufficient evidence, accept a standard RBS sidecar signature for the method. The first target is an exported library method with no Ruby caller. Check its implementation and any known calls against the declared parameter and return types. Report conflicts at the Ruby source and identify the signature. For example:

```rbs
module ThresholdSearch
  def self.first_at_least: (Array[Integer], Integer) -> Integer?
end
```

In this subset `Integer` maps to checked `i64`, and a nullable result maps to Rust `Option`. Let the compiler choose borrowing for read-only arguments. Keep inline RBS comments as a later ergonomics option. Native crate bindings now validate their Ruby API from an RBS sidecar. RBS for Ruby-defined exports remains planned. The working library export interface today is positional `--param` flags.

## Language escape hatch — deferred

Keep Ruby backticks reserved for shell command substitution. Shell execution itself is a future capability. Provide a separate, explicit form for embedded code. The request mentions arbitrary Ruby; the Opal analogy also suggests embedding target-language Rust. Decide which execution model is wanted before choosing syntax. Embedded Rust needs a typed interface for inputs, return value and ownership. Arbitrary Ruby at runtime requires an interpreter or a Ruby process. Compile-time Ruby is a third option for generating static declarations.

## Familiar Ruby APIs for application code — planned

Use recognizable Ruby syntax for each supported operation. Record the supported subset with examples that run under CRuby (with ActiveSupport where appropriate) and compare their observable behavior with the compiled program.

- **Time and dates.** Start with Ruby's `Time.now`, then ActiveSupport's `5.days.ago` and `Date.yesterday`. Fix the reference clock and time zone in comparison tests. Include midnight and a daylight-saving transition to distinguish calendar days from elapsed hours.
- **Collections.** Extend the existing array-literal support and prioritize common hash literals, including symbol keys such as `{name: "Ada"}` and string keys. Specify lookup, insertion order, and missing-key behavior before choosing the Rust representation. Track heterogeneous values separately.
- **Web APIs.** Use Sinatra's route spelling for Warp. The next motivating case for hash-style access is `params[:name]`. A later JSON response should compose naturally with ordinary Ruby hash and array literals.

## Rusnatra — working name for the Warp gem

Keep Runatra as an alternate name. Defer packaging and the tutorial walkthrough. When we do the walkthrough, run each Sinatra tutorial example under CRuby and the compiled server. Record which examples work as written, which need Ruby language support, and which need a Warp binding. Compare status, headers, and body.

Add a Kemal-style WebSocket route alongside `get`. The first target is an echo endpoint that supports multiple messages on one connection and handles disconnects. Proposed Ruby:

```ruby
ws '/echo' do |socket|
  socket.on_message { |text| socket.send(text) }
end
```

Once echo works, benchmark it against the equivalent Crystal/Kemal application. Use release builds, the same machine, payload, client, and connection counts. Measure connection setup separately from message round trips. Record messages/sec, p50/p99 latency, CPU use, and resident memory both idle and with open connections. [Kemal WebSocket guide](https://kemalcr.com/guide/#websockets)

## Loco experiment

The [posts experiment](experiments/loco/README.md) uses a SQLite-backed `Post` with a title to test a Rails-style resource declaration. First run Loco's generated scaffold as a reference. Then express the create and show actions in Ruby, keeping the Loco scaffold and migration as the host. Run the same request tests against both versions for create, persisted lookup, and missing ID. Add a Ruby validation for a blank title to test whether changing a Ruby rule changes the compiled app. [Loco tutorial](https://loco.rs/docs/tutorials/your-first-app/)

## Rust Repl
- A long time ago there was a C repl called Saber, could we do the same idea as that to provide a rust2ruby repl.  Does rust have a repl?
