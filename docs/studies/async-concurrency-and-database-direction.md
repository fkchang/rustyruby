# Async, concurrency, and standalone database access

Recorded December 8, 2026. This captures the design discussion for later use and
the next proposed practical experiment. Syntax sketches are not implemented APIs.

## Decisions and priorities

- Use Ruby-like readability without requiring compatibility with Ruby's Thread,
  Fiber, or Ractor mechanisms. Make the Rust mechanism and its behavior clear.
- `.await`, `concurrently`, and `parallel_map` are promising vocabulary. Forrest
  explicitly endorsed the readability of the latter two; their exact syntax and
  contracts remain to be designed.
- Next direction: try **SeaORM behind an ActiveRecord-style interface**, starting
  with standalone database access rather than requiring a web framework.
- Cover common application needs. Existing web experiments use Warp and Loco;
  terminal UI work uses Ratatui. Database access should also be usable by a CLI,
  script, background worker, or terminal application.
- This does not resume IDE debugger development. That work remains on hold as
  recorded in the [debugger checkpoint](../../experiments/debug_workflow/NEXT_STEPS.md).

## Execution model we want to communicate

Synchronous database I/O occupies the calling thread while it waits. Async I/O
can suspend the current task and let its executor thread run other ready tasks.
It does not inherently make a query faster. A synchronous server can also handle
concurrent requests using threads; async is useful for efficiently coordinating
many waits, not a requirement for code to count as "modern Rust."

Async is not limited to I/O: timers, channels, synchronization, and waiting for
other tasks also fit. CPU-intensive work still occupies a processor and should
not be assumed to yield merely because its function is async.

Rust async functions return futures; their bodies begin when polled, not merely
when called. An executor drives them. Tokio supplies both an executor and common
async I/O facilities. Async tasks can run on one executor thread or across a
worker pool. OS threads, async tasks, actor-style message passing, and parallel
iterators are distinct options; Rust does not prescribe one universal model.

JavaScript async/await is a useful analogy, with differences: invoking a JS async
function starts its body, whereas invoking a Rust async function creates a lazy
future; JavaScript's ordinary same-agent execution uses its event loop, while
Rust executor tasks can run across threads. Neither language automatically makes
sequential awaited calls concurrent.

Ruby threads, scheduler-backed fibers, and Ractors coexist. They are background
analogies, not APIs rustyruby is required to reproduce. The desired language
surface should express Rust's choices directly.

## Proposed vocabulary

| Surface | Intended meaning | Candidate mechanism |
| --- | --- | --- |
| `operation.await` | Wait for this result; suspend this task if necessary. | Rust future driven by the selected runtime. |
| `concurrently` | Overlap independent async activities and collect their results. | Joined futures or a structured task group; choose deliberately. |
| `values.parallel_map { ... }` | Distribute computational work across CPU workers. | Rayon parallel iterators or an explicit thread pool. |
| Explicit thread/channel APIs | Direct worker and message-passing control. | Rust threads and channels. |

For example, proposed sequential source:

```ruby
user = User.find(id).await
orders = user.orders.to_a.await
```

The second operation follows the first. Other tasks may advance during either
wait. A framework can supply concurrency between requests even when each handler
is sequential. The entry point must arrange the appropriate runtime; `.await`
cannot turn an ordinary blocking API into nonblocking I/O.

The earlier discussion explored inferred awaits, then explicit `.await` with
inferred async methods. These are design alternatives, not a settled compiler
contract. Decide whether methods require `async def` or infer async from their
bodies, and how that requirement propagates through callers and public APIs.
Running inside Tokio does not make every helper async.

The earlier multi-expression `concurrently do ... end` sketch was conceptual.
Ordinary Ruby blocks return only their last expression; we must define how
activities and results are declared rather than silently assigning special
parallel semantics to an ordinary block.

Before adopting a concurrent construct, specify:

- Whether it joins futures in one task or spawns independently scheduled tasks.
- Whether all children finish before the scope exits, and how results are ordered.
- How failures, cancellation, timeouts, and concurrency limits work.
- Which captures are borrowed, moved, shared, or copied.
- Whether cross-thread execution requires `Send`/`Sync` and how violations are
  reported in source-language terms.

Rust ownership and `Send`/`Sync` constrain safe transfer/sharing. They do not
prevent every deadlock or application-level race. Do not hide ownership changes
or insert unreported deep copies just to make concurrent code compile. Explain
tools should distinguish shared-handle clones from data copies.

## Why SeaORM is the next candidate

The current Loco generator already emits async database queries and inserts.
SeaORM therefore provides an existing integration point to learn from. The
standalone experiment should reuse applicable knowledge without coupling its
public database API to Loco controllers or a particular application schema.

The earlier ORM advice should not be preserved as an established ranking:

- SeaORM and TideORM expose async operations; async alone does not prove fit.
- Diesel also has an async extension, `diesel-async`; it is not excluded by an
  async runtime choice.
- "One file per table" does not establish ActiveRecord equivalence. Query
  execution, associations, updates, validation, transaction behavior, and errors
  are more consequential.
- SeaORM's model and writable ActiveModel concepts provide building blocks,
  not a promise of all Rails ActiveRecord semantics.

Choosing SeaORM first is the practical experiment, not a claim that its runtime,
performance, maturity, or API has won a comparative benchmark.

## Proposed standalone database experiment

Start with a small persisted program that builds and runs without Warp or Loco.
SQLite is a proposed first fixture backend because it keeps the experiment
self-contained; backend selection and SeaORM version must be verified when work
starts. Use a disposable database and independently inspect persisted results.

| Common operation | What the experiment should establish |
| --- | --- |
| Connect/configure | Explicit runtime ownership, connection pool lifetime, and teardown. |
| Define a model | Typed columns and a clear schema source; no assumed runtime Rails reflection. |
| Insert and load | Create a row, return its generated ID, and read it in a later invocation. |
| Query | Filter, order, limit, and materialize a result list with parameterized SQL. |
| Update | Change a field, save, and verify persisted state. |
| Missing row / DB error | Distinguish absence from failure and report useful errors. |
| Transaction | Commit success and roll back a deliberately failed operation. |
| Tests | Deterministic isolated database setup and cleanup, including failure cases. |

Then add a small relationship/eager-loading example and deletion if the core
is useful. Evaluate the same API from a terminal app or web handler after the
standalone case works. Do not make full Rails compatibility, callbacks, dynamic
finders, or a complete migration framework prerequisites for the first proof.

ActiveRecord-like names carry expectations. Decide explicitly whether `find`
fails on absence, how a nullable lookup is spelled, what `save`/`save!` return,
and whether failures use result values or source-language exception behavior.
Do not map a backend `Option` to a familiar method with incompatible behavior
without documenting the difference.

Keep query construction distinct from execution: a relation builder can remain
synchronous while `find`, materialization, writes, and transaction operations
await database work. Transactions must retain their connection/context across
awaits; model calls must not silently escape to the general pool. Cancellation
and rollback behavior need verification against the selected backend.

Connection context is still an open design choice: explicit parameters, a scoped
context, or framework injection. Do not introduce global database state merely
to remove a parameter from examples. Async-inference and native-binding support
should be added only as needed for the chosen program and kept reusable.

Success means a developer can express the ordinary database operations concisely,
understand when I/O occurs, test failures, and reuse the API outside a framework.
Count binding/runtime code as well as application code when evaluating the result.

## References for resuming

- [Tokio async/futures](https://tokio.rs/tokio/tutorial/async)
- [Tokio tasks](https://tokio.rs/tokio/tutorial/spawning)
- [Rust Send and Sync](https://doc.rust-lang.org/book/ch16-04-extensible-concurrency-sync-and-send.html)
- [Rayon parallel iterators](https://docs.rs/rayon/latest/rayon/)
- [SeaORM ActiveModel](https://www.sea-ql.org/SeaORM/docs/basic-crud/active-model/)
- [SeaORM runtime configuration](https://www.sea-ql.org/SeaORM/docs/install-and-config/database-and-async-runtime/)
- [diesel-async](https://docs.rs/diesel-async/latest/diesel_async/)
- [TideORM configuration](https://tideorm.com/getting-started.html)
- [Existing Loco generator](../../lib/rustyruby/loco.rb)

These sources were consulted in the discussion; verify selected library versions
and APIs before implementation. This document records intent and proposed scope,
not a completed standalone SeaORM integration.
