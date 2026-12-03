# Ratatui tutorials in Ruby

Start with the **direct Ruby** version of each lesson to see the order of operations in Ratatui. Then run the **StreamWeaver-style** version to see which operations a Ruby DSL can take over. Both programs compile to native Rust and run in an ordinary terminal.

| Lesson | What to try | Direct source | StreamWeaver source |
| --- | --- | --- | --- |
| [Hello Ratatui](hello.md) | Resize the terminal, then press a key to exit. | [Open](../../examples/tutorials/hello/direct.rb) | [Open](../../examples/tutorials/hello/stream_weaver.rb) |
| [Counter App](counter.md) | Increment, decrement, and quit. Follow the error-handling and [multiple-file](counter-files.md) exercises. | [Open](../../examples/tutorials/counter/direct.rb) | [Open](../../examples/tutorials/counter/stream_weaver.rb) |
| [JSON Editor](json-editor.md) | Edit a key/value pair, switch fields, confirm exit, and redirect the resulting JSON to a file. | [Open](../../examples/tutorials/json_editor/direct.rb) | [Open](../../examples/tutorials/json_editor/stream_weaver.rb) |

## Run your first pair

From this repository with Ruby 3.4, Prism, Cargo and rustc available, run the following two commands in turn. Cargo needs the required crates cached locally or access to crates.io for the first build.

```sh
bin/ruby2rust run --plugin ./examples/bindings/tutorial_ui.rb examples/tutorials/hello/direct.rb
bin/ruby2rust run --plugin ./examples/bindings/tutorial_stream_weaver.rb examples/tutorials/hello/stream_weaver.rb
```

Each lesson links to the complete sources and gives the command for its adapters. Use `build --release` in place of `run` and specify `--out PATH` to keep the executable. Use `explain` with the same plugins and `FILE.rb:LINE` to inspect the Rust emitted for a particular declaration.

## Who owns the next frame?

In direct Ruby, the terminal draws a frame. The program reads one event, updates its state, and loops. In the DSL, locals declared before `tui` hold state for the session. The `view` block draws from those locals. A matching `on_key` block updates them, then the runtime draws the view again. A resize schedules a draw with the new dimensions and bypasses the key handlers. A timed loop can also wake to redraw while idle.

This matters in the editor. An `e` on the main screen opens the form. The same key in the value field appends a character. That decision belongs to the Ruby app. Ratatui supplies the frame and widgets; the input adapter normalizes terminal events. The modal state determines which field owns keyboard input. A frame or widget is local to a draw, while the draft survives across draws.

StreamWeaverCharm provided the Ruby vocabulary and the idea of rendering a view from current state. This backend draws Ratatui widgets into rectangles and gets key events from Crossterm. A web adapter would have its own event delivery, focus, and rendering rules. Keeping the state transitions in Ruby makes the exit and edit rules available to both renderers. In the editor, the main mode binds `q` to open confirmation, while the editing mode accepts it as text. Each input selects at most one handler, so the same key cannot also dismiss the confirmation it just opened.

## What does the wrapper save?

| Application source | Direct Ruby tokens | StreamWeaver tokens |
| --- | ---: | ---: |
| Hello | 73 | 41 |
| Counter | 256 | 238 |
| JSON Editor | 729 | 562 |

These counts use the `o200k_base` tokenizer on the two entry points for each lesson, dropping comment-only and blank lines and keeping one trailing newline. They exclude shared bindings and generated Rust. Hello saves the draw/read loop. Counter still spells out its styled spans. The editor groups keys by mode and delegates text editing to `edit_fields`. Input handling alone uses 186 tokens, compared with 297 in direct Ruby and 391 in the original individually guarded DSL.

## Reference and verification

The sequence follows [Ratatui's written tutorials](https://ratatui.rs/tutorials/). Our examples use Ratatui 0.29.0 and its Crossterm 0.28 backend. The Hello tutorial on the upstream site currently shows the 0.30 family. Each guide calls out behavior or presentation choices specific to these ports. The upstream examples are by the Ratatui Developers. [Tutorial sources](https://github.com/ratatui/ratatui-website/tree/main/code/tutorials) · [Upstream MIT notice](ratatui-license.md)

```sh
ruby spec/verify_ratatui_tutorials.rb
```

The integration checks use a pseudo-terminal to drive the compiled programs. Run them on macOS or Linux with the same build prerequisites. The editor tests capture stdout separately from the terminal, just as a shell pipeline does. No graphical desktop is required.
