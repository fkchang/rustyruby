# Ruby DSL and generated Rust: publication evidence

These frozen source snapshots from December 10, 2026 support a claim about this
DSL's compactness relative to its generated output. They do not establish how
much shorter Ruby is than an optimized handwritten Rust implementation.

## README-ready comparison

The Ruby editor declarations use **65–72% fewer tokens than their generated Rust
editor metadata** in these examples. Both describe the same shared editor
runtime. Schemas, persistence glue, startup and shared library code are excluded
from both columns.

| Application declarations | Ruby tokens | Generated Rust metadata tokens | Fewer tokens |
|---|---:|---:|---:|
| Contacts | 60 | 171 | 64.9% |
| Projects & Tasks | 92 | 329 | 72.0% |

Measured with `o200k_base` / tiktoken 0.14.0 after excluding blank and standalone
comment lines. Rust was formatted with rustfmt. This is a generated-declaration
comparison, not an independently optimized handwritten-Rust benchmark.

Code-line counts are 8 versus 31 for Contacts and 14 versus 63 for the tracker,
under the same exclusions. The tracker Ruby file has 15 physical lines, including
one blank line.

Sources: [Contacts Ruby](snapshots/contacts-app.rb),
[Contacts Rust metadata](snapshots/contacts-metadata.rs),
[tracker Ruby](snapshots/projects-app.rb),
[tracker Rust metadata](snapshots/projects-metadata.rs).
The Rust metadata fragments reference shared runtime types and are not standalone
programs.

## Generated-program expansion is a separate measurement

The earlier [interactive Ruby demo](snapshots/interactive-app.rb) contains 326
tokens (46 code lines). Its [generated GPUI program](snapshots/interactive-complete.rs)
contains 3,694 tokens (545 code lines): **11.33 times as much generated source**.

The output includes state ownership, listeners, subscriptions, synchronization,
task handling, rendering and startup, plus generator inefficiencies. This shows
what the DSL expands into; it is not a controlled handwritten-language
productivity ratio. The complete editor applications also emit shared runtime
and database support. Counting all that against just the app declarations would
mix shared-library costs with per-app authoring.

## Is the output good Rust?

It is real, readable Rust using recognizable GPUI entities, contexts, listeners
and owned subscriptions. The compiled applications have behavioral tests. The
frozen complete interactive snapshot also passed `cargo +1.100.1 check` against
GPUI Kit 0.13.0 and the original experiment's dependency lock. The code is useful
for inspection, debugging and explaining the translation.

It is still compiler-oriented Rust, not a hand-polished reference implementation.
The frozen interactive output contains this check:

```rust
fn can_save(&self) -> bool {
    (!((self.s_name.clone()).is_empty()) && (self.s_name.clone() != self.s_saved_name.clone()))
}
```

A human would normally write the equivalent without allocating clones:

```rust
fn can_save(&self) -> bool {
    !self.s_name.is_empty() && self.s_name != self.s_saved_name
}
```

Other rough edges include generated names such as `Model_profile`, an empty
`refresh` method, redundant guards, repeated owned-string construction, and unused
generated support operations. The compilation unit suppresses some naming and
unused-code warnings. The database generator emits more operations than these
apps use. Those choices simplify generation but inflate a handwritten baseline.

No generator cleanup was applied for this comparison. The snapshots preserve
actual output. Do not simplify a published excerpt while retaining its old token
count. A future idiomatic handwritten baseline should be separately labeled,
pass the same behavioral contract, and receive its own measurements.

## Suggested blog framing

> The Ruby source describes the editor's fields and intentions. The compiler
> supplies the native state and event wiring. In our Contacts and project/task
> examples, the Ruby declarations use 65–72% fewer tokens than their generated
> Rust metadata, targeting the same editor runtime. The larger generated programs
> show what those declarations expand into; they are not a benchmark against the
> shortest possible handwritten Rust.

Show an exact Ruby/Rust excerpt side by side, then explain an interaction end to
end: input binding, retained state, change notification and saving. The strongest
demonstrated reuse result is that the second app needed only Ruby app and schema
files, with no new application-specific Rust.

## Reproduce and preserve provenance

`measure.py` prints counts, tokenizer version and SHA-256 hashes for every input.
`results.json` records this snapshot. Reduction is `100 * (1 - Ruby / Rust)`;
expansion is Rust / Ruby.

```sh
python3 -m venv /tmp/gpui-comparison-venv
/tmp/gpui-comparison-venv/bin/pip install -r experiments/gpui_kit/editor/comparison/requirements.txt
/tmp/gpui-comparison-venv/bin/python experiments/gpui_kit/editor/comparison/measure.py
```

Cleaning removes blank lines and lines beginning with `#` in Ruby or `//` in Rust
after leading whitespace. Rust attributes, other code, indentation and inline
comments stay. Remaining lines are joined with newlines and one final newline.
These inputs have no multiline comments requiring a language-aware parser.
Rustfmt version: `1.8.0-stable`, edition 2024.

Counts depend on tokenizer and formatting; they do not measure inference costs
or language-independent complexity. Both headline columns omit schemas and
runtime dependency manifests.

Export current output separately without replacing published snapshots:

```sh
ruby experiments/gpui_kit/editor/comparison/export.rb /tmp/gpui-current-comparison
```

Retain frozen source hashes with a published article. New compiler/runtime
releases should get new snapshots instead of silently changing old percentages.
