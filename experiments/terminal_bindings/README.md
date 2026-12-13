# Native binding and terminal UI probes

**Question:** How far can project-local native surfaces, Ruby screen DSLs, and
component definitions go without changing the compiler? **Status:** Legacy
checkout-plugin probes, with focused verifiers under `spec/`. **Reproduce:**
Use the `bin/rustyrb --plugin` commands below from the repository root.
**Limits:** These adapters are local research code. For installed terminal
applications, use the canonical `rustyruby-ratatui` package and the public
[tutorials](../../docs/tutorials/README.md).

## Compose ratcn components

The [review panel](STUDY.md) mounts a Ruby-defined checkbox/button pair twice. The direct and StreamWeaver-style applications use real ratcn widgets, keyboard focus, and action routing. The [one-button example](STUDY.md#swap-the-component-set) builds the same Ruby-defined component with either ratcn or plain Ratatui.

## Import a Rust library

```ruby
rust_import "semver::Version", as: :Version

version = Version.try_parse("2.4.1")
if version
  puts version.major
end
```

The [runnable example](native/versions.rb) accepts versions on the command line. With Ruby 3.4, RBS 4.x and Cargo available:

```sh
bin/rustyrb run --plugin ./experiments/terminal_bindings/bindings/semver.rb experiments/terminal_bindings/native/versions.rb -- 2.4.1 broken
bin/rustyrb explain --plugin ./experiments/terminal_bindings/bindings/semver.rb experiments/terminal_bindings/native/versions.rb:4
```

The first command prints `2` on stdout and `invalid version: broken` on stderr. `emit` and `explain` work without fetching the dependency. `build` and `run` use Cargo to resolve the binding’s pinned version and build an executable. Cargo needs access to the crate on first build, then can use its cache offline. The import is a rustyruby compile-time declaration.

The [RBS file](bindings/semver.rbs) declares the Ruby methods. Its [companion binding](bindings/semver.rb) selects the crate, version, Rust function and field. This first binding API supports two shapes:

| Binding declaration | Ruby semantics | Rust semantics |
| --- | --- | --- |
| `result_optional :try_parse, rust: :parse` | One string argument, returning the imported value or nil | Pass the string by reference and turn the function’s `Result` into `Option`, discarding the error detail |
| `u64_field :major` | A read-only integer on a present value | Read the native unsigned 64-bit field, preserving its full range |

Use `if version` before reading the nullable result. A new binding with the same shapes can live in your project or a gem. Other signatures, retained error values, and mixed signed/unsigned arithmetic need additional compiler support. RBS support here applies to native bindings. The standalone Ruby library export still uses `--param`.

Run `ruby experiments/terminal_bindings/verify_native_import.rb` to compare the generated executable with a hand-written Rust program against the same crate.

## Render the Ratatui welcome screen

Run the [Ruby demo](native/ratatui.rb) from an interactive terminal:

```sh
bin/rustyrb run --plugin ./experiments/terminal_bindings/bindings/ratatui.rb experiments/terminal_bindings/native/ratatui.rb
```

It draws a yellow, horizontally centered greeting inside a border titled “Welcome”, holds the screen for five seconds, then returns to the shell. To keep the executable, replace `run` with `build --release` and add `--out ./welcome`.

The [binding](bindings/ratatui.rb) exposes a small Ruby API for this demo. `UI.run` and `terminal.draw` accept Ruby blocks and emit Rust closures. Widget operations return values that can be chained, and `frame.render` consumes the finished paragraph. The terminal and frame belong to their callback scopes. The binding pins Ratatui 0.29.0 and handles terminal initialization and restoration explicitly. The [upstream demo](https://ratatui.rs/) uses the newer `ratatui::run` convenience API.

The scoped operations declare their argument and result types in the binding itself. The earlier semver binding uses its RBS sidecar. Both use the same plugin loader, Cargo build path and source mapping.

On macOS or Linux, `ruby experiments/terminal_bindings/verify_ratatui.rb` runs both this demo and a hand-written Rust reference in a fixed-size pseudo-terminal. It compares their frame output, checks the color and greeting, verifies the five-second hold and alternate-screen restoration, and checks the Ruby line for an invalid render argument.

## Write a project-local screen DSL

The [StreamWeaver-style example](native/stream_weaver.rb) borrows `tui`,
`box` and `text` from [StreamWeaverCharm](https://github.com/fkchang/stream_weaver_charm),
the terminal counterpart to [StreamWeaver](https://github.com/fkchang/stream_weaver).
The Ruby block describes what to draw inside the box.

```ruby
tui 'Welcome' do
  box border: :plain do
    text 'Hello, Ratatui! 🐭', style: { fg: :yellow }, align: :center
  end
end.run!(seconds: 5)
```

```sh
bin/rustyrb run --plugin ./experiments/terminal_bindings/bindings/stream_weaver.rb experiments/terminal_bindings/native/stream_weaver.rb
bin/rustyrb explain --plugin ./experiments/terminal_bindings/bindings/stream_weaver.rb experiments/terminal_bindings/native/stream_weaver.rb:3
```

The [wrapper plugin](bindings/stream_weaver.rb) recognizes `tui … do … end.run!` and expands it into calls to the existing Ratatui binding. A plugin author registers the outer method and receiver shape with `rewrite_statement(:run!, receiver_call: :tui)`. For each line of ordinary Ruby the wrapper emits, it identifies the DSL node that supplied it. This lets `explain` show the generated widget, styling and rendering at the original `text` line. The compiler checks expanded calls through the same typed binding as the direct example. You can edit or distribute the wrapper independently of rustyruby.

This static adapter renders one panel. Its border uses the box title when supplied, falling back to the screen title. Text lines in one panel share a style and alignment. Locals and interpolation can supply the content. The native `align:` and `seconds:` options control the greeting’s placement and display time. StreamWeaverCharm also reruns views on input and supports state, events and focus. The [interactive lessons](../../docs/tutorials/README.md) use the same plugin with persistent Ruby locals, key handlers, modal focus, and redraws.

For this screen the complete application files take **52 tokens with the DSL**, **80 with direct Ruby Ratatui calls**, and **162 in the hand-written Rust reference**, measured with `o200k_base` including whitespace and the final newline. The DSL saves 35% against the direct Ruby screen. The counts exclude the reusable screen adapter and its interactive extensions. An agent writing screens can work from the short interface and example.
