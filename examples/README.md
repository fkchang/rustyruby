# Runnable examples

These programs use the installed `ruby2rust` compiler. Install and run
`ruby2rust setup` as described in the [installation guide](../docs/installed-workflow.md),
then run commands from the repository root unless a section says otherwise.
The compiler supports a documented Ruby subset; each program is a concrete
starting point within that subset.

| Program | Run | What it shows |
| --- | --- | --- |
| [Hello](programs/hello.rb) | `ruby2rust run examples/programs/hello.rb` | One-line output. |
| [Numbers](programs/numbers.rb) | `ruby2rust run examples/programs/numbers.rb -- 1 2 3` | Arguments, integer parsing, and blocks. |
| [Scores](programs/scores.rb) | `ruby2rust run examples/programs/scores.rb -- 72 91 85` | Inferred helper types and collection search. |
| [Phlex](phlex/score_card.rb) | `ruby2rust run examples/phlex/score_card.rb` | HTML components written in Ruby. |
| [Score report](score_report/report.rb) | `ruby2rust run examples/score_report/report.rb` (supply score lines on stdin) | Multi-file parsing, filtering, and HTML output. |
| [Team availability](team_strength_percentage/README.md) | `cd examples/team_strength_percentage && ruby2rust build team.rb --out team` | Interactive CLI and native Minitest. |
| [Vote report](vote_report/votes.rb) | `cd examples/vote_report && ruby2rust votes.rb -- pear apple pear` | Ruby classes and a bundled local gem. |
| [Process stream](process_stream/README.md) | See its guide | Installed process-stream package. |
| [Callable SQLite models](sqlite-models/README.md) | See its guide | Model constants, configuration, hooks, relationships and transactions. |
| [SQLite contacts](sqlite/README.md) | See its guide | Installed SeaORM adapter, static Ruby schema, and persistent CRUD. |
| [Ratatui tutorials](../docs/tutorials/README.md) | See the tutorial index | Installed Ratatui package and terminal apps. |

The team, vote, and SQLite examples have local Gemfiles. Use their
guides for setup and test commands. The terminal tutorials need an interactive
terminal. The [experiments index](../experiments/README.md) holds compiler
probes, custom plugin adapters, handwritten Rust references, and research apps.

Run `ruby spec/verify_programs.rb`, `ruby spec/verify_phlex.rb`, and
`ruby spec/verify_score_report.rb` from the repository root for focused
CRuby/native comparisons.
