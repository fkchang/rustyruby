---
name: rustyruby-feature
description: Add or troubleshoot an app-local Ruby method conversion in RustyRuby. Generate a ruby-feature bundle, compare native behavior to CRuby and prepare the same files for upstream review.
---

# Add a Ruby feature

Use a trusted application directory. In the RustyRuby repository use
`bin/rustyrb` and pass `--local` to the generator for app-local paths.
If available, check `rustyrb catalog 'Receiver#method'` for supported
forms. An unlisted name is inconclusive. Before adding a conversion for
an empty array or hash, check whether a later local write supplies its type.
When changing the compiler, `rustyrb map --source --focus
'RustyRuby::Application#call_expr' lib/rustyruby` can suggest call sites.
For standalone line filters, `rustyrb parity --input rows.txt app.rb`
reduces reproducible mismatches. Save the reduced case as a regression.
Run the smallest Ruby example without the plugin first. If it already
compiles correctly, use the built-in method. Parser changes, new type rules
and diagnostics usually require a compiler change.

```sh
rustyrb new-ruby-feature integer_abs2
```

The generated seed implements `Integer#itself` regardless of its name.
Replace the seed in `rustyrb_features/integer_abs2/binding.rb` and update
`example.rb` and the bundle README. For example, restrict the result to i64
and fail explicitly on overflow. Evaluate the receiver once.

```ruby
expression(:abs2, receiver: :int, returns: :int) do |n|
  %Q{(#{n}).checked_pow(2).expect("abs2 overflow")}
end
```

For generated I/O, evaluate arguments and format the entire call before
locking the stream. Release locks before any Ruby callback or worker join.
Check captures, inputs and results for thread-local storage. Keep Rust
thread bounds intact. Compare CRuby behavior and stress complete output
groups under contention. See `docs/compiler-guide.md` under Concurrency review.

Use `puts (-7).abs2`, `puts 0.abs2` and `puts 42.abs2` as initial examples.
Add boundaries for the actual feature. A Ruby Integer can exceed i64.
Keep expected failures in separate tests because the parity check requires
both runs to succeed and compares stdout only.

```sh
rustyrb feature check rustyrb_features/integer_abs2
rustyrb run --plugin ./rustyrb_features/integer_abs2/binding.rb app.rb
rustyrb makepr rustyrb_features/integer_abs2
```

Verify the app actually calls the binding. Update the `component.json` file
list for any new fixtures. Checks execute code. Preview only trusted bundles
and inspect the declared files for app data. `makepr` rechecks and previews
locally. Only with explicit publication authorization, append
`--publish --summary "Describe supported behavior and limits"` to open a
draft on fkchang/rustyruby. For a local handoff use
`rustyrb feature export PATH --out NEW_DIRECTORY` after checking.
