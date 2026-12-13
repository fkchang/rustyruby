# rustyruby-ratatui

This gem supplies reusable Ratatui 0.29 operations to rustyruby applications. It registers native bindings through RubyGems metadata and ordinary Bundler `require` features. The generated executable runs without Ruby. The four public features are:

| Require | Provides |
| --- | --- |
| `rustyruby/ratatui` | Terminal lifecycle, key events, frames, blocks, paragraphs, lines, spans, and colors. |
| `rustyruby/ratatui/widgets` | Text lists, fields, clearing, and parameterized rectangles; also loads the base UI. |
| `rustyruby/ratatui/json_data` | Ordered string-pair storage and JSON serialization; also loads the base UI. |
| `rustyruby/stream_weaver` | `tui` views, key handlers, modes, and field editing; also loads the base UI. |

Use the widget and JSON features together if an app needs both. The JSON binding uses `serde_json =1.0.151`; UI alone does not pull it in. The UI binding pins `ratatui =0.29.0`. The files under `lib/` are require entries for package resolution; they do not provide a CRuby terminal implementation. rustyruby reads the gem's `rustyruby/features.json` and loads only the requested binding.

## Install and build outside the checkout

From the repository root with Ruby 3.4.10, Cargo, and rustc available:

```sh
RUBY=/Users/fkchang/.rvm/wrappers/ruby-3.4.10/ruby
mkdir -p /tmp/rustyruby-package-build /tmp/my-ratatui-app
$RUBY -S gem build rustyruby.gemspec --output /tmp/rustyruby-package-build/rustyruby-0.0.1.gem
(cd packages/rustyruby-ratatui && $RUBY -S gem build rustyruby-ratatui.gemspec --output /tmp/rustyruby-package-build/rustyruby-ratatui-0.1.0.gem)
$RUBY -S gem install --local --no-document /tmp/rustyruby-package-build/rustyruby-0.0.1.gem /tmp/rustyruby-package-build/rustyruby-ratatui-0.1.0.gem
cat > /tmp/my-ratatui-app/Gemfile <<'GEMS'
source "https://rubygems.org"
gem "rustyruby-ratatui", "0.1.0"
GEMS
cat > /tmp/my-ratatui-app/main.rb <<'RUBY'
require "rustyruby/ratatui"
rust_import "ratatui::UI", as: :UI

count = 0
finished = false
UI.run do |terminal|
  until finished
    terminal.draw do |frame|
      panel = UI.bordered.title("Counter")
      frame.render(UI.paragraph("Count: #{count}").centered.yellow.block(panel), frame.area)
    end
    key = terminal.read_key
    if key == "right"
      count = count + 1
    elsif key == "q"
      finished = true
    end
  end
end
RUBY
(cd /tmp/my-ratatui-app && $RUBY -S bundle lock --local && rustyrb build main.rb --out app && ./app)
```

Press Right to increment and `q` to exit. The app directory contains only its own Gemfile and source; it does not name a checkout binding or use `--plugin`. Cargo may need to download the pinned crates on its first build. On this machine, RVM's `gem` wrapper overrides `GEM_HOME`; the isolated install and PTY verification in `spec/verify_ratatui_package.rb` set RubyGems paths inside the Ruby process.

## Core UI

`UI.run` initializes and restores the terminal; `UI.run_stderr` draws to stderr so stdout remains available for data after the session. `terminal.draw` yields a frame. `frame.area` is the current rectangle, and `frame.render(widget, area)` draws a paragraph. `UI.paragraph(text)` can be styled with `centered`, `wrapped`, `red`, `green`, `yellow`, `orange`, or `dark` (the last from widgets). `UI.bordered` returns a block with `title(text)`, `rounded`, `thick`, `title_bottom(text)`, `title_centered`, and `active` (the last from widgets). `UI.span(text)` and `UI.line(span).add(span)` support rich text; spans have `bold`, `blue`, and `yellow`, while lines have `bold` and `centered`. `UI.paragraph_line(line)` renders a styled line. `UI.centered_rect(width, height, area)` centers fixed dimensions.

`terminal.read_key` waits for a press. `terminal.poll_key(milliseconds)` returns `"tick"` on timeout. Both report literal characters and names such as `"left"`, `"right"`, `"up"`, `"down"`, `"enter"`, `"esc"`, `"tab"`, `"backspace"`, `"resize"`, and `"ctrl-c"`. A resize should trigger a redraw. For the native UI examples here, keep state in locals and update with ordinary assignment such as `count = count + 1`; the independent counter check rejected an instance variable and `count += 1` in this mode. `UI.fail(message)` exits a run with an error after restoration.

## Lists, rectangles, and JSON

`UI.list` creates an empty text list. `rows = rows.add(text)` appends a row; `rows.yellow` colors its entries. `frame.render_list(rows, area)` draws it. Ruby owns each row's text and color choice. `UI.row.cell(text)` builds a row of any number of cells. `UI.table.column(width).add_row(row)` builds a table; add the heading row first. When no widths are provided, columns share the available width. `frame.render_table(table, area)` draws it. `area.height` and `area.width` return the current rectangle dimensions as Integers, so applications can adapt to a small terminal. The JSON data feature provides `UI.pairs`, `pairs.save(key, value)`, `pairs.length`, `pairs.key_at(index)`, `pairs.value_at(index)`, and `UI.json(pairs)`. It preserves sorted key order and replaces the value for an existing key. For example:

```ruby
rows = UI.list
index = 0
while index < pairs.length
  rows = rows.add("#{pairs.key_at(index)} : #{pairs.value_at(index)}")
  index = index + 1
end
frame.render_list(rows.yellow, frame.area)
```

The widgets feature supplies `area.top(height)`, `area.body(top_height, bottom_height)`, `area.bottom(height)`, `area.left(percent)`, `area.right(percent)`, `area.inset(horizontal, vertical)`, and `area.popup(width_percent, height_percent, minimum_width, minimum_height)`. They return rectangles calculated from the current frame. `frame.clear(area)` clears a region. `frame.render_field(title, value, area, active)` renders a bordered input field.

## Declarative views

[StreamWeaver](https://github.com/fkchang/stream_weaver) describes web
interfaces with Ruby blocks. Its terminal counterpart,
[StreamWeaverCharm](https://github.com/fkchang/stream_weaver_charm), inspired
this package’s `tui`, `box`, `text` and `on_key` vocabulary. The binding ships
with `rustyruby-ratatui` and compiles to Rust. You can use it without
installing either StreamWeaver gem.

Require `rustyruby/stream_weaver` and call `tui(title) { ... }.run!`. A `view do |frame|` block describes one redraw, and `on_key("q") { quit }` exits. An `on_key("right") { count = count + 1 }` updates an outer local. `text`, `text_line`, `box`, `text_at`, `list`, `panel`, `field`, and `clear` are view declarations; `keys_for`, `mode`, and `edit_fields` group key actions and form input. `run!(stderr: true)` uses the stderr terminal. The [tutorial sources](../../examples/tutorials) show complete direct and declarative applications, including modal state and JSON output.
