# Hello Ratatui in Ruby

The [upstream Hello Ratatui lesson](https://ratatui.rs/tutorials/hello-ratatui/) starts from the `hello-world` Cargo Generate template. It displays `hello world` in the upper-left corner, waits for a key press, and restores the terminal before returning to the shell. The template's Rust program uses `ratatui::run(app)`, `terminal.draw(render)`, and `crossterm::event::read()?.is_key_press()`.

Here are two Ruby source versions of that same program:

| Source | How it describes the screen |
| --- | --- |
| [direct.rb](../../examples/tutorials/hello/direct.rb) | Calls `UI.run`, `terminal.draw`, `frame.render`, and `terminal.read_key` explicitly. |
| [stream_weaver.rb](../../examples/tutorials/hello/stream_weaver.rb) | Declares a `view` with `text` and a fallback `on_key` that calls `quit`. |

## Direct: draw, read, repeat

The direct form shows all three responsibilities of a terminal app. Its loop also redraws after resize events without treating them as key presses:

```ruby
rust_import 'ratatui::UI', as: :UI

finished = false
UI.run do |terminal|
  until finished
    terminal.draw do |frame|
      frame.render(UI.paragraph('hello world'), frame.area)
    end
    key = terminal.read_key
    finished = true if key != 'resize'
  end
end
```

## Declarative: view and key action

The declarative form supplies the same view and the rule for any key press. The runtime owns the draw/read loop and redraws after a resize:

```ruby
tui 'Hello Ratatui' do
  view do |frame|
    text 'hello world'
  end

  on_key do |key|
    quit
  end
end.run!
```

From the repository root, in an interactive terminal:

```sh
bin/ruby2rust run --plugin ./examples/bindings/tutorial_ui.rb examples/tutorials/hello/direct.rb
bin/ruby2rust run --plugin ./examples/bindings/tutorial_stream_weaver.rb examples/tutorials/hello/stream_weaver.rb
```

Both draw `hello world` without a surrounding border. Press any key to exit. In the direct version, `UI.run` owns terminal initialization and restoration; `terminal.draw` receives one frame, and the subsequent read waits for input. In the declarative version, the runtime invokes the view and key handler. The binding filters non-press terminal events and reports resize events for a redraw, so a resize or key release does not close the app.

The upstream template currently targets Ratatui 0.30.2 and uses its `ratatui::run` convenience function. These bindings pin the locally cached Ratatui 0.29.0, which has `ratatui::init()` and `try_restore()`; `UI.run` arranges restoration after normal completion or an ordinary I/O error. Ratatui's `init()` also installs its terminal restoration panic hook. The Ruby source compiles to a native Rust application and is run through `ruby2rust`, rather than requiring a separate hand-written Rust `main.rs`. The template's `color-eyre` diagnostics and Cargo Generate setup are outside this small example.

Next: [Counter App](counter.md) adds state, redraws, specific key handlers, and a failure path.
