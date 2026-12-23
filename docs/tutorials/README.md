# Ratatui tutorials in Ruby

For a Ruby-only introduction, try [checked signatures and borrowing](contracts.md)
first. The [multi-file counter](counter-files.md) applies the same approach
to a terminal app. These two lessons use the rbs 4.x gem.

Start with **direct Ruby** to see the draw loop and key dispatch. Then try
the **StreamWeaver-style** version, where you describe the screen in a
`view` block and change state in `on_key` handlers. Both versions compile
to native Rust and run in an ordinary terminal.

[StreamWeaver](https://github.com/fkchang/stream_weaver) uses Ruby blocks
to describe web interfaces. [StreamWeaverCharm](https://github.com/fkchang/stream_weaver_charm)
applies the same idea to terminal apps. Compare its
[counter](https://github.com/fkchang/stream_weaver_charm/blob/main/examples/basic/counter.rb)
with [RustyRuby’s counter](../../examples/tutorials/counter/stream_weaver.rb).
The first keeps the count in `state[:count]` and handles `+`. The second
uses a Ruby local and handles the right arrow. In both, changing the count
is enough to update the display.

| Lesson | What to try | Direct source | StreamWeaver-style source |
| --- | --- | --- | --- |
| [Hello Ratatui](hello.md) | Resize the terminal, then press a key to exit. | [Open](../../examples/tutorials/hello/direct.rb) | [Open](../../examples/tutorials/hello/stream_weaver.rb) |
| [Counter App](counter.md) | Increment, decrement, and quit. Follow the error-handling and [multiple-file](counter-files.md) exercises. | [Open](../../examples/tutorials/counter/direct.rb) | [Open](../../examples/tutorials/counter/stream_weaver.rb) |
| [JSON Editor](json-editor.md) | Edit a key/value pair, switch fields, confirm exit, and redirect the resulting JSON to a file. | [Open](../../examples/tutorials/json_editor/direct.rb) | [Open](../../examples/tutorials/json_editor/stream_weaver.rb) |

## Run your first pair

With Ruby 3.4, Cargo, rustc, and the `rustyruby` and `rustyruby-ratatui`
gems installed, run the following from the repository root. The tutorial
sources use ordinary `require` statements resolved through [their Gemfile](../../examples/tutorials/Gemfile).
The [package guide](../../packages/rustyruby-ratatui/README.md) shows how to
install both gems locally. Cargo needs the required crates cached or access to
crates.io for the first build.

```sh
rustyrb run examples/tutorials/hello/direct.rb
rustyrb run examples/tutorials/hello/stream_weaver.rb
```

Each lesson links to complete sources. Use `build --release` in place of `run` and specify `--out PATH` to keep the executable. Use `explain` with `FILE.rb:LINE` to inspect the Rust emitted for a particular declaration. The [package guide](../../packages/rustyruby-ratatui/README.md) includes an installed-gem build outside this checkout and a small independent app.

## Who owns the next frame?

In direct Ruby, the terminal draws a frame. The program reads one event, updates its state, and loops. In the DSL, locals declared before `tui` hold state for the session. The `view` block draws from those locals. A matching `on_key` block updates them, then the runtime draws the view again. A resize schedules a draw with the new dimensions and bypasses the key handlers. A timed loop can also wake to redraw while idle.

This matters in the editor. An `e` on the main screen opens the form. The same key in the value field appends a character. That decision belongs to the Ruby app. Ratatui supplies the frame and widgets; the input adapter normalizes terminal events. The modal state determines which field owns keyboard input. A frame or widget is local to a draw, while the draft survives across draws.

RustyRuby provides its own `rustyruby/stream_weaver` binding in the
`rustyruby-ratatui` gem. Ratatui draws the widgets and Crossterm delivers
key events. Neither StreamWeaver gem is required.

## What does the wrapper save?

Hello delegates the draw/read loop to `tui`. Counter still spells out its styled spans, but groups state changes in key handlers. The editor groups keys by mode and delegates field input to `edit_fields`. Both styles now format list rows in Ruby and use the same reusable widget and JSON data bindings.

## Reference and verification

The sequence follows [Ratatui's written tutorials](https://ratatui.rs/tutorials/). Our examples use Ratatui 0.29.0 and its Crossterm 0.28 backend. The Hello tutorial on the upstream site currently shows the 0.30 family. Each guide calls out behavior or presentation choices specific to these ports. The upstream examples are by the Ratatui Developers. [Tutorial sources](https://github.com/ratatui/ratatui-website/tree/main/code/tutorials) · [Upstream MIT notice](ratatui-license.md)

```sh
ruby spec/verify_ratatui_tutorials.rb
```

The integration checks use a pseudo-terminal to drive the compiled programs. Run them on macOS or Linux with the same build prerequisites. The editor tests capture stdout separately from the terminal, just as a shell pipeline does. No graphical desktop is required.
