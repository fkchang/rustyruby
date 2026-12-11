# Result values and explicit propagation

Run from the repository root with the installed compiler:

```sh
rustyrb run examples/results/main.rb
rustyrb run examples/results/main.rb -- /a/path/that/does/not/exist
```

The first prints `Welcome: Ruby developer`. The second handles the Err, writes a
warning to stderr, and prints `Welcome!`. Both exit successfully because the
program handles the outcome. This example does not define a universal process
exit policy for errors.

`welcome_message` declares `Result<String, std::io::Error>`. Its `.value!` returns
the native error immediately on failure; ordinary calls do not propagate
implicitly. The caller consumes the Result with an exhaustive `Ok`/`Err` match.
This is rustyruby syntax, not a program that runs unchanged on CRuby.

Read [the Result guide](../../docs/result-model.md) for moves, `_`, supported types,
and how this differs from Ruby exceptions. The larger Ruby-developer tutorial/blog
series is [registered for later](../../docs/tutorials/ruby-developer-series.md).
