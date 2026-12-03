# Native Ruby program progression

Each supported program runs unchanged with CRuby and compiles with ruby2rust.
Run `ruby spec/verify_programs.rb` from the project root to build the set and
compare each binary’s stdout, stderr and exit status with CRuby.

| Program | New surface | Observable behavior |
| --- | --- | --- |
| [hello.rb](programs/hello.rb) | String literal, local assignment, top-level output | Prints one line. |
| [numbers.rb](programs/numbers.rb) | `ARGV.map`, an explicit block parameter, `Integer(arg)`, and collection output | Prints one integer per argument in input order. An invalid argument fails before printing the collection. |
| [scores.rb](programs/scores.rb) | A helper with types inferred from its caller, `find`, comparison, and a string fallback in `puts` | Prints the first qualifying score or the fallback. |

## Phlex renderer progression

Run `ruby spec/verify_phlex.rb` to compare the native programs byte-for-byte
with CRuby running Phlex. The full suite also runs these checks.

| Program | New behavior |
| --- | --- |
| [tags.rb](phlex/tags.rb) | Element, keyword attribute and escaped implicit text. |
| [score_card.rb](phlex/score_card.rb) | An author-defined method wraps caller content with a heading. The caller’s block captures a local. |
| [nested_cards.rb](phlex/nested_cards.rb) | One wrapper calls another and forwards content with `yield`. An `attr_reader` exposes a message supplied at construction. |

## Score report application

| Increment | Entry point | Behavior |
| --- | --- | --- |
| Rules | [classify.rb](score_report/classify.rb) | Classify each integer argument using an ordinary helper from [rules.rb](score_report/rules.rb). |
| Data | [list.rb](score_report/list.rb) | Parse stdin into records, report malformed lines, select qualifying scores, and sort by name. The parser and query live in [data.rb](score_report/data.rb). |
| Presentation | [report.rb](score_report/report.rb) | Pass those records to a page that renders one row component per score. Both components are in [views.rb](score_report/views.rb). |
| Extensions | [totals.rb](score_report/totals.rb) | Two opt-in conversions number qualifying rows in input order and total their scores. See the [invocation](../README.md#opt-in-conversions). |

The verification suite changes the policy, extends the record and input format
with a team field, and adds a row helper to render that field. It builds the
edited application and compares the HTML and diagnostics with CRuby plus Phlex.

## Candidates for the next sets

The progression below is a development plan. Each row has an upstream fixture
and a behavior to verify before advertising support.

| Proposed program | Surface to adopt | Acceptance example |
| --- | --- | --- |
| Route listing | The Rails `draw do` block with literal `get` / `post` declarations, a `to:` keyword and optional `as:` symbol. Roundhouse recognizes these as route records. | Feed the same declarations to Rails and to the compiler. Compare the ordered verb, path, target, and name. Reject unsupported options at the declaration. [tiny-blog routes](https://github.com/rubys/roundhouse/blob/7e73ab520d8221feaf4dbe91727b7b3d0783d0cb/fixtures/tiny-blog/config/routes.rb) · [route ingest](https://github.com/rubys/roundhouse/blob/7e73ab520d8221feaf4dbe91727b7b3d0783d0cb/src/ingest/routes.rs) |
| Resource routes | Add `resources :widgets, only: %i[index show create update]` and named path parameters. | Compare expansion order, verb, path and action against Rails, including the routes excluded by `only:`. [tiny-api routes](https://github.com/rubys/roundhouse/blob/7e73ab520d8221feaf4dbe91727b7b3d0783d0cb/fixtures/tiny-api/config/routes.rb) |
| Validated record | A model field and `validates :title, presence: true`. Roundhouse separates parsing a declaration from generating validation logic. | Compare missing, empty, whitespace-only and present titles against Active Model. Add associations and query scopes only when their persistence and ordering semantics can be tested. [Post model](https://github.com/rubys/roundhouse/blob/7e73ab520d8221feaf4dbe91727b7b3d0783d0cb/fixtures/tiny-blog/app/models/post.rb) · [validation ingest](https://github.com/rubys/roundhouse/blob/7e73ab520d8221feaf4dbe91727b7b3d0783d0cb/src/ingest/model/validations.rs) |

For the DSL examples, adopt specific Rails declaration shapes with known
receivers, blocks, arguments and keyword options. Preserve the source location
on each expanded record. An unsupported guard or option must stop compilation:
dropping it could change which route matches or which record validates.
Roundhouse’s typed route and validation representations are candidates for
reuse. Its app metadata and runtime dependencies need to be accounted for
separately for each feature.
