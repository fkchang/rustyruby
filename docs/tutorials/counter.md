# Counter App in Ruby

Ratatui's [Counter App index](https://ratatui.rs/tutorials/counter-app/) progresses from the [basic app](https://ratatui.rs/tutorials/counter-app/basic-app/) through [error handling](https://ratatui.rs/tutorials/counter-app/error-handling/) to a [multiple-file design](https://ratatui.rs/tutorials/counter-app/_multiple-files/). These runnable Ruby examples follow that progression while keeping the state and controls in Ruby.

![Counter after one Right press](images/counter.png)

| Source | Role |
| --- | --- |
| [direct.rb](../../examples/tutorials/counter/direct.rb) | Explicit `UI.run`/`terminal.draw` loop, key read, state transitions, and rendering. |
| [stream_weaver.rb](../../examples/tutorials/counter/stream_weaver.rb) | `tui` application with a `view` and separate `on_key` state transitions. |
| [error_handling.rb](../../examples/tutorials/counter/error_handling.rb) | Direct version that triggers a recoverable failure, restores the terminal, and reports it. |
| [error_handling_stream_weaver.rb](../../examples/tutorials/counter/error_handling_stream_weaver.rb) | The same error path with declarative view and key handlers. |

Run each from the repository root in an interactive terminal:

```sh
bin/ruby2rust run --plugin ./examples/bindings/tutorial_ui.rb examples/tutorials/counter/direct.rb
bin/ruby2rust run --plugin ./examples/bindings/tutorial_stream_weaver.rb examples/tutorials/counter/stream_weaver.rb
bin/ruby2rust run --plugin ./examples/bindings/tutorial_ui.rb examples/tutorials/counter/error_handling.rb
bin/ruby2rust run --plugin ./examples/bindings/tutorial_stream_weaver.rb examples/tutorials/counter/error_handling_stream_weaver.rb
```

## From the basic app to a running loop

The upstream [basic app](https://ratatui.rs/tutorials/counter-app/basic-app/) introduces a counter and an exit flag, then repeats `draw → read event → update` until the user quits. It renders a titled border, centered `Value: 0`, and instructions for Left, Right, and Q. Its Rust `Widget for &App` keeps rendering separate from mutation; a buffer test checks a 50×4 screen and styles, while a second test checks Right, Left, and Q. Crossterm's key press check avoids processing releases and repeats as actions.

The direct Ruby example makes each step explicit. It initializes `counter = 0` and `finished = false`, redraws from current state, obtains `terminal.read_key`, and updates the state. The declarative example keeps the same state transitions in `on_key` handlers and describes the frame in `view`. Both use Right to increment, Left to decrement, and lowercase `q` to quit. The bound is 0–255, corresponding to the upstream `u8` value. At either end, further movement leaves the value unchanged; the [later upstream `app.rs`](https://ratatui.rs/tutorials/counter-app/_multiple-files/app/) uses checked arithmetic for this behavior.

The direct source has one state transition per loop iteration:

```ruby
key = terminal.read_key
if key == 'q'
  finished = true
elsif key == 'right'
  counter = counter + 1 if counter < 255
elsif key == 'left'
  counter = counter - 1 if counter > 0
end
```

The declarative source names those same transitions separately:

```ruby
on_key 'right' do
  counter = counter + 1 if counter < 255
end
on_key 'left' do
  counter = counter - 1 if counter > 0
end
on_key 'q' do
  quit
end
```

Both render the basic lesson's thick border, bold centered title, and centered `Value: N` with a yellow numeric span. The bottom legend shows blue bold key labels, matching the upstream 50×4 buffer test. The direct renderer builds its title, value, and legend from typed `Line` and `Span` operations; the declarative renderer keeps them inside its `view` declaration.

For example, the direct renderer builds the value line and passes it to a paragraph:

```ruby
value_line = UI.line(UI.span('Value: ')).add(UI.span("#{counter}").yellow)
value = UI.paragraph_line(value_line).centered.block(border)
frame.render(value, frame.area)
```

The declarative `view` builds the same rich line, then lets `box` place it in the titled panel:

```ruby
value = UI.line(UI.span('Value: ')).add(UI.span("#{counter}").yellow)
box title_line: title, footer_line: legend, border: :thick do
  text_line value, align: :center
end
```

**Check-in:** Press Right twice, then Left once. The screen should show `Value: 1`. Press Left twice more; it should remain `Value: 0`. Press `q` to return to the shell.

The local PTY verification can be run with `ruby spec/verify_ratatui_tutorials.rb` using Ruby 3.4 or newer. It drives the native programs through the interactive controls and checks redraw, exit, and terminal restoration.

## Error handling and terminal restoration

The basic upstream example deliberately subtracts from `u8` zero, provoking a panic. The [error-handling chapter](https://ratatui.rs/tutorials/counter-app/error-handling/) then installs `color-eyre`, adds contextual `Result` propagation, intentionally returns `counter overflow` on the third Right press, and demonstrates the difference between a recoverable error and a panic. Its tests assert both failure cases. It restores the terminal before displaying the error; a panic hook is needed to cover unexpected panics too.

The two runnable error handling versions make both boundaries explicit: Left at zero produces `counter underflow`; the third Right produces `counter overflow`. `UI.fail` exits the native run closure with an I/O error. `UI.run` attempts terminal restoration and then writes `terminal draw failed: counter overflow` to stderr with a nonzero exit status. These examples omit `color-eyre` diagnostics and test ordinary error cleanup; the direct `UI.run` uses Ratatui's `init()`, which installs a restoration panic hook. Try three Right presses, then check that the shell is usable.

## Where the multiple-file lesson goes next

The [upstream refactor](https://ratatui.rs/tutorials/counter-app/_multiple-files/) introduces `app.rs` (state and checked arithmetic), `ui.rs` (drawing), `event.rs` (input and a 250 ms tick), `update.rs` (key mapping), `tui.rs` (terminal lifecycle), and `main.rs` (coordination). Its [updated controls](https://ratatui.rs/tutorials/counter-app/_multiple-files/update/) also accept J/K for increment/decrement and Esc/Ctrl-C for quitting. The [new UI](https://ratatui.rs/tutorials/counter-app/_multiple-files/ui/) uses a rounded `Counter App` border and yellow centered text.

The two single-file Ruby styles illustrate the same separation at this scale: state and updates are plain Ruby, `view` isolates drawing in the declarative version, and the native facade owns terminal lifecycle and event filtering. They retain the basic lesson's Left/Right/Q controls. The [multiple-file Ruby chapter](counter-files.md) follows the subsequent refactor and its expanded controls and tick handling.
