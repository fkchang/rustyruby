# Learn ruby2rust with executable examples

Predict the result of one test, run it under Ruby, then compile that same test. Change the input and the assertion together. The checked-in answers keep the entire suite runnable as a regression test.

From the checkout, use Ruby 3.4+, Minitest, Parallel, Phlex, Bundler, rustc and Cargo. The HTTP and JSON chapters use the http and serde_json crates. The vote report uses its own Gemfile and the itoa crate.

```sh
ruby koans/test/03_optional_values_test.rb
bin/ruby2rust test koans/test/03_optional_values_test.rb
ruby koans/verify.rb
```

To exercise an installed gem, run `RUBY2RUST="$(command -v ruby2rust)" ruby koans/verify.rb`. For the core chapters alone, `ruby2rust test koans/test` runs the native tests.

| Chapter | Try this edit |
| --- | --- |
| [Values](test/01_values_test.rb) | Replace café with a single emoji. Predict the character count. |
| [Collections](test/02_collections_test.rb) | Append to the selected array. Check the original array and the new one. |
| [Optional values](test/03_optional_values_test.rb) | Compare a missing key with a stored false. Which one passes a nil check? What happens with zero? |
| [Composition](test/04_composition_test.rb) | Pass two different thresholds to the same class. Try the exact boundary. |
| [Failure paths](test/05_errors_test.rb) | Compare an invalid integer, zero, and a negative number. Follow the early return. |
| [Concurrency](test/06_parallel_test.rb) | Change the worker limit to one. Compare the result order. |
| [DSL methods and yield](test/07_dsl_test.rb) | Make the Phlex wrapper yield twice. Predict the escaped HTML. |
| [Shared arrays](test/08_alias_test.rb) | Append through each alias, then reassign one name. Which names still see each other’s edits? |
| [Modules](test/09_modules_test.rb) | Override the greeting on one host. Check what the other host inherits. |
| [Files](test/10_files_test.rb) | Change the status fixture after compilation. The binary reads it at runtime. |
| [HTTP](test/11_http_test.rb) | Set a header twice with different capitalization and check the missing-header case. |
| [JSON](test/12_json_test.rb) | Compare a JSON boolean, a string, and null inside a nested object. |
| [KeyError](test/13_rescue_test.rb) | Supply an explicit port. Check when the fallback runs. |
| [Decimals](test/14_decimals_test.rb) | Try a fractional day, a rounding tie and a wider name. |
| [Gems and a complete app](../examples/vote_report/test/report_test.rb) | Trace VoteLabel through its [feature manifest](../examples/vote_report/gems/vote_label/ruby2rust/features.json). Compare the [direct Rust import](../examples/vote_report/raw_decimal.rb) with the [application](../examples/vote_report/votes.rb). |

## Current boundaries

Direct local array aliases share storage on one thread. A new assignment can detach one name. Hash aliases and passing shared mutable state between threads remain outside this subset. Modules support statically named includes and class overrides.

File.read loads UTF-8 text. File.join uses slash separators and __dir__ resolves to the source directory at compile time. Net::HTTP::Get constructs a request locally and supports path, method, and case-insensitive headers. Network transport remains a separate feature. JSON.parse supports fetching string keys and nonnegative array indexes, comparing scalar values, and checking for null. The rescue chapter handles a single hash fetch with a single KeyError fallback expression. Other exceptions, malformed JSON, and file errors still need their own recovery support.
