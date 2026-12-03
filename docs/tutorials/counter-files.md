# Split a terminal program across Ruby files

The [multiple-file Counter lesson](https://ratatui.rs/tutorials/counter-app/_multiple-files/) splits state, drawing, input, terminal setup, and updates across Rust modules. Its counter uses checked bounds, adds J and K as alternative controls, and wakes periodically. The periodic update itself is empty, so an idle tick leaves the number unchanged.

Our Ruby versions share two small files. [update.rb](../../examples/tutorials/counter/multiple_files/update.rb) holds the state transitions and quit keys. [view.rb](../../examples/tutorials/counter/multiple_files/view.rb) formats the visible help and counter value. Both entry points use ordinary `require_relative` calls.

| Entry point | How it redraws |
| --- | --- |
| [Direct](../../examples/tutorials/counter/multiple_files/direct.rb) | Draw the current value, call `terminal.poll_key(250)`, update, then loop. |
| [StreamWeaver](../../examples/tutorials/counter/multiple_files/stream_weaver.rb) | Describe the box in `view`, update state in `on_key`, and set `tick_ms: 250` on `run!`. |

```sh
bin/ruby2rust run --plugin ./examples/bindings/tutorial_ui.rb examples/tutorials/counter/multiple_files/direct.rb
bin/ruby2rust run --plugin ./examples/bindings/tutorial_stream_weaver.rb examples/tutorials/counter/multiple_files/stream_weaver.rb
```

Press `j` or Right to increment and `k` or Left to decrement. Esc, Ctrl-C, and `q` quit. At zero, another decrement leaves zero on screen. The upper bound is 255.

The upstream Rust design sends events over a channel from a reader thread. These Ruby versions use timed polling on the UI thread. On an idle timeout the direct loop gets a `tick` that leaves state unchanged. The DSL schedules the same redraw and reserves `on_key` for keyboard input. This implementation supports the lesson's single input source without requiring Ruby code to coordinate threads.

The compact help text is adapted for the Ruby examples. For the original module boundaries see [event.rs](https://ratatui.rs/tutorials/counter-app/_multiple-files/event/) and [update.rs](https://ratatui.rs/tutorials/counter-app/_multiple-files/update/).
