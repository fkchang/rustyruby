# Experiments and research harnesses

These directories test specific compiler ideas and integration boundaries.
Their guides state the question, current status, reproduction commands, and
limits. Some require a checkout, custom compiler plugins, optional toolchains,
handwritten Rust, or external reference software. Public installed workflows
are indexed in [examples](../examples/README.md).

| Experiment | Status | Question |
| --- | --- | --- |
| [Catalog and inference](catalog_feedback/README.md) | Matched agent pilot | Do collection inference and short compiler notes reduce failed builds? |
| [Developer tools](developer_tools/README.md) | Repeated matched pilot | Can reactive builds, source navigation, input reduction or allocation budgets help agents finish changes? |
| [Conversions](conversions/README.md) | Verified fixture | Can local plugins add typed collection methods? |
| [Debugger](debug_workflow/README.md) | Proof preserved; IDE work paused | Can LLDB navigate from Ruby source lines? |
| [Effect cache](effect_cache/README.md) | Matched agent pilot | Can verified native test reuse shorten an edit and repair loop? |
| [Fast feedback](fast_feedback/README.md) | Measured pilot | Which edits benefit from Ruby-only checking and source-selected tests? |
| [GPUI Kit](gpui_kit/README.md) | Native desktop DSL and packaged examples | Can concise Ruby intentions drive stateful native editors? |
| [Loco](loco/README.md) | Prototype | Can Ruby declarations drive one native web scaffold? |
| [Map build and repair](map_build/README.md) | Measured pilot | How does focused compiler context affect live edits, builds, repairs and uncached tokens? |
| [CLI and MCP repair](mcp_repair/README.md) | Matched pilot | Does automated repair save model calls, elapsed time or uncached tokens? |
| [Method map](map_matched/README.md) | Paired pilot | Does compiler context help agents navigate and edit Ruby applications? |
| [Mass deploy](mass_deploy/README.md) | [Production-validated pilot](mass_deploy/production-case-study-2026-12-23.md) | Can Ruby policy and installed packages drive a deployment TUI? |
| [Ownership](ownership/README.md) | Measured spike | How much do inline types, borrowing and local storage buy us? |
| [REPL](repl/README.md) | Optional backend prototype | Can Evcxr retain scalar native state across submissions? |
| [Prompt repeats](prompt_repeats/README.md) | Repeated matched pilot | Does a stable prompt with automatic catalog selection reduce uncached tokens? |
| [Repair service](repair_service/README.md) | Local prototype | How long does a failed check, source repair and recheck take through a persistent compiler session? |
| [Result model](result_model/README.md) | Rust semantic reference; core Result implemented | Can explicit propagation preserve native errors and ownership? |
| [SeaORM](seaorm/README.md) | In-progress checkpoint | Can two application schemas share a generic database adapter? |
| [Specs](spec_workflow/README.md) | Compiler feature proof | Can one small Minitest::Spec subset test Ruby and handwritten Rust? |
| [strsim](strsim_spec/README.md) | Bounded case study | Can one contract compare upstream Rust and a compiled Ruby port? |
| [Native bindings and terminal UI](terminal_bindings/README.md) | Legacy plugin probes | How do native surfaces, custom DSLs, and component sets compile? |
| [Topcoat](topcoat/README.md) | Task board and library | Can two apps share Ruby models, associations, queries and SQLite migrations through Toasty? |
| [Warp](warp/README.md) | Plugin prototype | Can Ruby route declarations generate a native Warp filter? |

Raw study receipts under `docs/studies/` record commands and paths as they ran;
they are historical evidence, not current reproduction instructions. The guides
above give current paths. The reusable installable adapters remain under
[`packages/`](../packages/).
