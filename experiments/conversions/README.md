# Opt-in collection conversions

**Question:** Can a project add typed collection operations through local
compiler plugins? **Status:** Fixture verified by `ruby experiments/conversions/verify.rb`.
**Reproduce:** Run the command below from the repository root. **Limits:**
Only the declared receiver types and call shapes compile; duplicate or
ambiguous conversions fail. `data.rb` and `rules.rb` are local copies of the
score-report parsing fixture so this experiment stands alone.

## Opt-in conversions

A project can teach the application compiler a method by loading a trusted Ruby conversion file. Each conversion declares the receiver and result or yielded types. Changing a conversion takes effect on the next build with the same compiler installation. `Array#sum` and `Array#each_with_index` are now built in; the test copies the ordinary Ruby report and replaces those calls with `checked_total` and `each_with_position` to verify the plugin path against the original CRuby output.

```sh
ruby experiments/conversions/verify.rb
```

The verifier compares native output with the original Ruby report for several inputs, including malformed rows, and checks plugin omission, errors, source mapping, and loading. The same plugin options work with `run`, `emit`, `explain`, and `build`. A gem can put a conversion under its `lib/` directory and users can pass the Ruby feature name to `--plugin` when that gem is available.

The [checked_total conversion](sum.rb) takes an integer array and returns a checked integer. The [each_with_position conversion](each_with_index.rb) receives a borrowed array, typed block bindings, and the compiled Ruby block body. Its fixture uses two block parameters. Both conversions accept zero method arguments. Registering the same method, receiver type, and call shape twice raises an error. A call matching both a generic array conversion and an integer-array conversion also raises an ambiguity error. The verifier separately checks that built-in `sum` and `each_with_index` compile without plugins and that built-in iteration accepts one block parameter.
