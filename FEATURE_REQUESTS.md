# Feature requests

## Project-local and gem-provided conversions

The first implementation supports opt-in expression and iteration conversions for zero-argument receiver calls. The score report exercises integer-array `sum` and array `each_with_index`. See the [usage and examples](README.md#opt-in-conversions). Future candidates include conversions with positional arguments and `find_index` with an optional result.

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

The [posts experiment](README.md#a-rails-style-resource-on-loco) uses a SQLite-backed `Post` with a title to test a Rails-style resource declaration. First run Loco's generated scaffold as a reference. Then express the create and show actions in Ruby, keeping the Loco scaffold and migration as the host. Run the same request tests against both versions for create, persisted lookup, and missing ID. Add a Ruby validation for a blank title to test whether changing a Ruby rule changes the compiled app. [Loco tutorial](https://loco.rs/docs/tutorials/your-first-app/)
