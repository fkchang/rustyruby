# Ruby developer series — registered backlog

**Status: requested, deferred.** Write these as repository documentation that can
also be published as blog posts. No publication or schedule is implied. Current
usage belongs in the linked feature guides; the full series is not written yet.

| Planned post | Ruby expectation to contrast | Required working examples |
| --- | --- | --- |
| Results are values, not exceptions | A failing operation raises and searches for rescue. | File.read_result; Ok/Err matching; explicit value! propagation; expect as deliberate panic; native IOError identity. |
| Ownership you can see | Assignment usually leaves both names usable. | Moving a Result, borrowed predicates/display, native non-Clone errors, `_`, and rebinding; distinguish shared hash identity. |
| Missing is a type | nil is freely mixed with other values and conditions are truthy. | Option lookup, nil guards, Boolean conditions, and the explicitly documented legacy optional-condition exception. |
| Collections with a contract | Empty/heterogeneous hashes gain arbitrary contents over time. | Hash.of, inferred nesting, fetch versus optional lookup, mutation/alias guarantees, and unsupported dynamic data. |
| Waiting and working concurrently | Threads/fibers hide some execution choices. | Explain supported async/runtime boundaries and distinguish existing adapters from proposals before writing examples. |
| Reading failures without reading Rust | Ruby stack traces and rescue are the default diagnostic interface. | Frontend type/ownership errors, original submission locations, panic/reset, and opt-in native backtraces. |

For every post:

- Start with a common Ruby task and its ordinary Ruby solution.
- Show a runnable rustyruby solution and explain the semantic difference.
- Include tests or a verifier for both paths where comparison is meaningful.
- Keep proposed syntax visibly separate from implemented syntax.
- Call out ownership, error, and runtime boundaries; do not claim complete Ruby parity.
- Link to the canonical feature guide instead of duplicating a stale API inventory.

Start with [Result values and explicit propagation](../result-model.md) and
[the runnable Result example](../../examples/results/README.md). The user's priority
is a clear explanation of this major departure from Ruby, not an exception system
that merely disguises Rust.
