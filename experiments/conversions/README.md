# Opt-in collection conversions

**Question:** Can a project add typed Ruby collection operations through local
compiler plugins? **Status:** Fixture verified by `ruby experiments/conversions/verify.rb`.
**Reproduce:** Run the command below from the repository root. **Limits:**
Only the declared receiver types and call shapes compile; duplicate or
ambiguous conversions fail. `data.rb` and `rules.rb` are local copies of the
score-report parsing fixture so this experiment stands alone.

## Opt-in conversions

A project can teach the application compiler a Ruby method by loading a trusted Ruby conversion file. Each conversion declares the receiver and result or yielded types. The application stays ordinary Ruby and can run directly under CRuby. Changing a conversion takes effect on the next build with the same compiler installation.

```sh
printf 'Zoe,95\nAda,80\nbad row\n' | ruby bin/ruby2rust run \
  --plugin ./experiments/conversions/sum.rb \
  --plugin ./experiments/conversions/each_with_index.rb experiments/conversions/totals.rb
```

This prints numbered names in input order followed by `Total: 175`. The malformed third row is reported on stderr. The same options work with `emit`, `explain`, and `build`. A gem can put a conversion under its `lib/` directory and users can pass the Ruby feature name to `--plugin` when that gem is available.

The [sum conversion](sum.rb) takes an integer array and returns a checked integer. The [iteration conversion](each_with_index.rb) receives a borrowed array, typed block bindings, and the compiled Ruby block body. Its supported form is a statement with two block parameters. Both conversions accept zero method arguments. Registering the same method, receiver type, and call shape twice raises an error. A call matching both a generic array conversion and an integer-array conversion also raises an ambiguity error. Run `ruby experiments/conversions/verify.rb` for the focused native checks.
