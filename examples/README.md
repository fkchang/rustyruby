# Runnable examples

These programs use the installed `rustyruby` compiler. Install and run
`rustyrb setup` as described in the [installation guide](../docs/installed-workflow.md),
then run commands from the repository root unless a section says otherwise.
The compiler supports a documented Ruby subset; each program is a concrete
starting point within that subset.

For a larger example, try [one Crew Roster in three interfaces](crew_roster/README.md).
One resource declaration supplies the GPUI, Ratcn and Topcoat apps with
their fields, validation rules, sorting and sample records.

| Program | Run | What it shows |
| --- | --- | --- |
| [The Ruby Job](programs/ruby_job.rb) | `rustyrb run examples/programs/ruby_job.rb` | Run the three lines on Rusty’s index card. |
| [Hello](programs/hello.rb) | `rustyrb run examples/programs/hello.rb` | One-line output. |
| [Results](results/README.md) | `rustyrb run examples/results/main.rb` | Native Result values, explicit propagation, matching, and a fallback. |
| [Numbers](programs/numbers.rb) | `rustyrb run examples/programs/numbers.rb -- 1 2 3` | Arguments, integer parsing, and blocks. |
| [Top scores](programs/top_scores.rb) | `rustyrb run examples/programs/top_scores.rb` | Keep the five highest distinct positive scores and print the original array for comparison. |
| [Range scores](programs/range_scores.rb) | `rustyrb run examples/programs/range_scores.rb` | Sum the squares of even numbers, reuse an exclusive range and count down in steps of two. |
| [Crew report](programs/crew_report.rb) | `rustyrb run examples/programs/crew_report.rb` | Count shifts, split the crew into two groups, total hours and build a lookup table for badges. |
| [Crew badges](programs/crew_badges.rb) | `rustyrb run examples/programs/crew_badges.rb` | Clean up names with `&:method`, assign roles with `case`, and stop the loop with `break`. |
| [Method arguments](programs/method_arguments.rb) | `rustyrb run examples/programs/method_arguments.rb` | Mix a positional default with required and optional keywords. |
| [Struct records](programs/struct_records.rb) | `rustyrb run examples/programs/struct_records.rb` | Declare a record and read its fields on two instances. |
| [Data records](programs/data_records.rb) | `rustyrb run examples/programs/data_records.rb` | Build immutable records with defaults, copy them with `with`, compare them, use them as Hash keys and nest one inside another. |
| [Vault labels](programs/vault_labels.rb) | `rustyrb run examples/programs/vault_labels.rb` | Replace text, parse a number and line up labels using custom padding. |
| [Crew manifest](programs/crew_manifest.rb) | `rustyrb run examples/programs/crew_manifest.rb` | Flatten routes, join vault numbers, pair each vault with a lookout and number the checkpoints. |
| [Vault log](programs/vault_log.rb) | `echo Rusty \| rustyrb run examples/programs/vault_log.rb` | Find and read a log, then read a name from stdin. Pass `-- PATH` instead to write a log, replacing that file. |
| [Numeric helpers](programs/safe_dial.rb) | `rustyrb run examples/programs/safe_dial.rb` | Measure a distance, limit a turn and round a negative offset in both directions. |
| [Dates and durations](programs/shift_clock.rb) | `rustyrb run examples/programs/shift_clock.rb` | Measure a 90-second interval and schedule shifts across leap day. |
| [Draw a crew](programs/crew_draw.rb) | `rustyrb run examples/programs/crew_draw.rb` | Sample two lookouts, shuffle the roster and choose a door with a seeded generator. |
| [Guest list](programs/guest_list.rb) | `rustyrb run examples/programs/guest_list.rb` | Remove duplicates, update a Set and check membership. |
| [Dispatch note](programs/dispatch_note.rb) | `RUSTYRB_CREW_CITY=Reno rustyrb run examples/programs/dispatch_note.rb` | Read a setting with a fallback and produce a JSON object. |
| [Crew directory](programs/crew_directory.rb) | `rustyrb run examples/programs/crew_directory.rb` | Follow a nested hash path, normalize a name with `&.` and supply a fallback. |
| [Optional readings](programs/optional_readings.rb) | `rustyrb run examples/programs/optional_readings.rb` | Distinguish missing, zero and false readings. |
| [Crew roll call](programs/crew_roll_call.rb) | `rustyrb run examples/programs/crew_roll_call.rb` | Collect names with `filter_map` and keep false readings with `compact` and `compact!`. |
| [Build a crew badge](programs/crew_badge_settings.rb) | `rustyrb run examples/programs/crew_badge_settings.rb` | Merge overrides, normalize fields, drop missing values and select badge fields in display order. |
| [Choose a standby](programs/crew_standby.rb) | `rustyrb run examples/programs/crew_standby.rb` | Fill missing assignments, clean up a present name and preserve zero hours. |
| [Scan crew badges](programs/crew_badge_scan.rb) | `rustyrb run examples/programs/crew_badge_scan.rb` | Find department codes with regex literals and mask the badge numbers. |
| [Check in the crew](programs/crew_pipeline.rb) | `rustyrb run examples/programs/crew_pipeline.rb` | Keep the original Array with `tap` and build a display string with `then`. |
| [Update a shift](programs/crew_shift.rb) | `rustyrb run examples/programs/crew_shift.rb` | Edit a shared object through its writers and print a memoized badge. |
| [Manage the crew queue](programs/crew_queue.rb) | `rustyrb run examples/programs/crew_queue.rb` | Add and remove names at either end and replace the last entry. |
| [Update shift hours](programs/crew_changes.rb) | `rustyrb run examples/programs/crew_changes.rb` | Combine shifts with `merge!`, remove a member and clear the shared Hash. |
| [Hand over the controls](programs/crew_handoff.rb) | `rustyrb run examples/programs/crew_handoff.rb` | Swap the pilot and scout, then unpack a route with a rest target. |
| [Decode a crew signal](programs/crew_signals.rb) | `rustyrb run examples/programs/crew_signals.rb` | Use Array and Hash patterns, guards and a range to interpret a message. |
| [Walk the route](programs/crew_rounds.rb) | `rustyrb run examples/programs/crew_rounds.rb` | Yield two values at each door and update a counter in the caller. |
| [Pass the badge formatter](programs/crew_pass.rb) | `rustyrb run examples/programs/crew_pass.rb` | Forward a named block to another method and call it with a cleaned-up name. |
| [Plan crew pickups](programs/crew_batches.rb) | `rustyrb run examples/programs/crew_batches.rb` | Step through batches, rewind, number the teams, and total adjacent shifts. |
| [Report by department](programs/crew_totals.rb) | `rustyrb run examples/programs/crew_totals.rb` | Group records, total hours, find the longest shift and flatten a roll call. |
| [Read a task list](programs/task_intake.rb) | `rustyrb run examples/programs/task_intake.rb` | Normalize separators, split on whitespace and capitalize task labels. |
| [Text processing](programs/text_processing.rb) | `rustyrb run examples/programs/text_processing.rb` | String transformations, filtering, join, and String +=. |
| [Iteration helpers](programs/iteration.rb) | `rustyrb run examples/programs/iteration.rb` | Array indices, integer repetition, inclusive iteration, and receiver returns. |
| [Aggregation](programs/aggregation.rb) | `rustyrb run examples/programs/aggregation.rb` | Sum, count, short-circuit predicates, and Integer predicates. |
| [Scores](programs/scores.rb) | `rustyrb run examples/programs/scores.rb -- 72 91 85` | Inferred helper types and collection search. |
| [Phlex](phlex/score_card.rb) | `rustyrb run examples/phlex/score_card.rb` | HTML components written in Ruby. |
| [Score report](score_report/report.rb) | `rustyrb run examples/score_report/report.rb` (supply score lines on stdin) | Multi-file parsing, filtering, and HTML output. |
| [Team availability](team_strength_percentage/README.md) | `cd examples/team_strength_percentage && rustyrb build team.rb --out team` | Interactive CLI and native Minitest. |
| [Vote report](vote_report/votes.rb) | `cd examples/vote_report && rustyrb votes.rb -- pear apple pear` | Ruby classes and a bundled local gem. |
| [Process stream](process_stream/README.md) | See its guide | Installed process-stream package. |
| [Callable SQLite models](sqlite-models/README.md) | See its guide | Model constants, configuration, hooks, relationships and transactions. |
| [SQLite contacts](sqlite/README.md) | See its guide | Installed SeaORM adapter, static Ruby schema, and persistent CRUD. |
| [Ratatui tutorials](../docs/tutorials/README.md) | See the tutorial index | Installed Ratatui package and terminal apps. |
| [Project Desk](project_desk/README.md) | `cd examples/project_desk && bundle exec rustyrb app.rb` | Installed desktop package: multiline fields, numeric bounds, choices, searchable relations, sortable tables and notifications. |
| [Desktop Contacts](desktop_contacts/README.md) | See its guide | Native record editing and protected Save/Discard/Cancel. |
| [Desktop Projects](desktop_projects/README.md) | See its guide | Two related models through the installed desktop DSL. |

The team, vote, and SQLite examples have local Gemfiles. Use their
guides for setup and test commands. The terminal tutorials need an interactive
terminal. The [experiments index](../experiments/README.md) holds compiler
probes, custom plugin adapters, handwritten Rust references, and research apps.

Run `ruby spec/verify_programs.rb`, `ruby spec/verify_phlex.rb`, and
`ruby spec/verify_score_report.rb` from the repository root for focused
CRuby/native comparisons.
