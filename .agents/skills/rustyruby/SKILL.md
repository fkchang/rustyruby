---
name: rustyruby
description: Write, port, test, or debug an application targeting RustyRuby (rustyrb), including Ruby-to-Rust translation and native bindings. Use for the statically checked Ruby dialect, not ordinary Ruby or Rust projects.
---

# Write RustyRuby applications

Use the app's pinned compiler when available. In the compiler checkout substitute
`bin/rustyrb` for `rustyrb`. Start with `rustyrb --version` and `rustyrb doctor`.
The compiler needs Ruby 3.4+, Rust and a linker. Setup can install tools.
For the matching language guide, locate the installed files with
`gem contents rustyruby | grep '/docs/'`. In the checkout read the relevant
section of `docs/differences-from-ruby.md` or `docs/for_llms.md`.

## Pick the right layer

- Keep application logic in the supported Ruby dialect. Prefer explicit
  collection types for empty containers and guard optional lookups with
  `nil?`, `&.`, `fetch` or a compatible fallback. Respect the difference
  between missing, false and empty values. Test integer and Unicode boundaries.
- Use the resource generator for a shared CRUD screen. `rustyrb-resource new
  tasks --example projects` creates a CRuby declaration. From that directory
  run `rustyrb-resource generate --ui tui`, `desktop`, `web` or `all`. Edit the
  declaration and regenerate into a fresh `--out` directory. Test each UI.
- If a missing Ruby method fits an existing conversion hook, use the
  rustyruby-feature skill. For a custom desktop control use
  rustyruby-gpui-component. Keep hand-written Rust behind a binding with
  explicit types. Generated Rust is diagnostic output and will be regenerated.

## Verify behavior

1. Write down the expected result, failure case and any side effects before
   changing the implementation. For shared Ruby semantics, run `ruby app.rb`
   and `rustyrb run app.rb` with identical inputs in isolated working data.
   Compare output, exit status and changes to state. For compiler-only DSLs
   use native expectations instead of running the DSL under CRuby.
2. Use `rustyrb test test` for the native tests. A minimal spec is
   `describe "addition" do; it("adds") { _(2 + 3).must_equal 5 }; end`.
3. Narrow a mismatch with `rustyrb explain app.rb:3`. Inspect
   `rustyrb emit --pretty app.rb` when the mapping is ambiguous. Check for
   extra evaluations, clones, overflow and missing-value handling.
4. Build with `rustyrb build --release app.rb --out program` when shipping.
   Report which inputs were compared and what remains untested. A passing
   build alone cannot prove equivalence with CRuby.
