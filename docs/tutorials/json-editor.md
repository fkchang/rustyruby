# JSON editor tutorial in Ruby

This is a runnable adaptation of Ratatui's [JSON Editor tutorial](https://ratatui.rs/tutorials/json-editor/). It creates an object whose keys and values are strings. The terminal UI goes to stderr; after you confirm exit, one valid JSON object goes to stdout, so redirection works.

## 1. Run the editor

Run either program with Ruby 3.4 or newer from the repository root:

```sh
bin/rustyrb run examples/tutorials/json_editor/direct.rb
bin/rustyrb run examples/tutorials/json_editor/stream_weaver.rb
```

Use `> saved.json` after either command to write the confirmed JSON. `bin/rustyrb build` with the same source argument builds a standalone native executable.

Try the direct command with `> saved.json`, then press `e`, type `name`, press Enter, type `Forrest`, press Enter, then press `q` and `y`. After the terminal is restored, `saved.json` contains:

```json
{"name":"Forrest"}
```

## 2. Keep the state in Ruby

The editor has a main screen, an editing popup, and an exit prompt. The two input strings and the focused field are ordinary Ruby locals. The typed map adapter stores saved pairs:

```ruby
pairs = UI.pairs
key_input = ''
value_input = ''
screen = 'main'
editing = 'key'
```

The [upstream state lesson](https://ratatui.rs/tutorials/json-editor/app/) calls these screen and focus modes `CurrentScreen` and `CurrentlyEditing`. Here their values stay readable and editable in Ruby. Saving a second pair with the same key replaces its previous value.

## 3. Draw from the current frame

The [direct program](../../examples/tutorials/json_editor/direct.rb) draws the list behind the popup, then clears the popup region and draws two bordered fields. The rectangle comes from `frame.area` on each draw, so resizing changes the layout naturally:

```ruby
area = frame.area
frame.render(UI.paragraph('Create New Json').green.block(UI.bordered), area.top(3))
rows = UI.list
index = 0
while index < pairs.length
  rows = rows.add("#{pairs.key_at(index)} : #{pairs.value_at(index)}")
  index = index + 1
end
frame.render_list(rows.yellow, area.body(3, 3))
if screen == 'editing'
  popup = area.popup(60, 25, 12, 4)
  frame.clear(popup)
  frame.render(UI.paragraph(' ').dark.block(UI.bordered.title('Enter a new key-value pair')), popup)
  key_block = UI.bordered.title('Key')
  value_block = UI.bordered.title('Value')
  if editing == 'key'
    key_block = key_block.active
  else
    value_block = value_block.active
  end
  frame.render(UI.paragraph(key_input).block(key_block), popup.inset(1, 1).left(50))
  frame.render(UI.paragraph(value_input).block(value_block), popup.inset(1, 1).right(50))
end
```

The [StreamWeaver-style program](../../examples/tutorials/json_editor/stream_weaver.rb) declares the same view with widget verbs. Its `view` still calculates areas and branches on Ruby screen state:

```ruby
view do |frame|
  area = frame.area
  text_at 'Create New Json', at: area.top(3), border: true, style: :green
  rows = UI.list
  index = 0
  while index < pairs.length
    rows = rows.add("#{pairs.key_at(index)} : #{pairs.value_at(index)}")
    index = index + 1
  end
  list rows.yellow, at: area.body(3, 3)
  if screen == 'editing'
    popup = area.popup(60, 25, 12, 4)
    panel 'Enter a new key-value pair', at: popup, shade: :dark
    field 'Key', key_input, at: popup.inset(1, 1).left(50), active: editing == 'key'
    field 'Value', value_input, at: popup.inset(1, 1).right(50), active: editing == 'value'
  end
end
```

![Editing a key and value](images/json-editor.png)

## 4. Handle keys and save

In the direct form, `terminal.read_key` returns a literal typed character or a name such as `enter`, `tab`, `backspace`, `esc`, or `resize`. Each loop iteration draws once, reads one event, and updates Ruby state. In [RustyRuby’s declarative binding](README.md#who-owns-the-next-frame), a handler can name the screen where it applies. Only one action runs per key press. Its `quit` command ends the session.

```ruby
if key == 'enter'
  if editing == 'key'
    editing = 'value'
  else
    pairs.save(key_input, value_input)
    key_input = ''
    value_input = ''
    screen = 'main'
  end
end
```

In the declarative version, `keys_for screen` groups bindings by the current screen. In main mode, `q` opens confirmation. In exit mode, `on_key('n', 'q') { quit }` gives both keys the same action. In editing mode, a printable `q` belongs in the focused field.

```ruby
mode 'editing' do
  edit_fields key: :key_input, value: :value_input, focus: :editing do
    on_submit do
      pairs.save(key_input, value_input)
      key_input = ''
      value_input = ''
      screen = 'main'
    end
    on_cancel { screen = 'main' }
  end
end
```

To reuse this in another form, initialize one string local per field and a focus local containing the first field's name (here, `editing = 'key'`). Each keyword maps a field name to its buffer. The declaration order determines Tab and Enter order. Tab cycles back to the first field. Enter advances and submits on the last field. Backspace removes one Unicode code point. Printable characters append to the focused buffer. Named key handlers take precedence, so a global Ctrl-C can still quit.

The callbacks own the draft's lifetime. Submit clears the two strings after saving. Escape calls cancel, which returns to the main screen and preserves both strings. Resize redraws the current view. The form input behavior is available through `rustyruby/stream_weaver` independently of the JSON data binding.

## 5. Output after cleanup

The [upstream main lesson](https://ratatui.rs/tutorials/json-editor/main/) restores raw mode and the alternate screen before printing. Both Ruby forms use `UI.run_stderr` for the terminal session and write JSON only after it returns:

```ruby
if print_json
  puts UI.json(pairs)
end
```

`UI.json` delegates serialization to `serde_json`; the output correctly escapes quotes, backslashes, and control characters while preserving Unicode. `n`, `q` at the exit prompt, and Ctrl-C leave stdout empty.

## Controls

| Screen | Key | Action |
| --- | --- | --- |
| Main | `e` | Open the key/value editor, focused on the key. |
| Main | `q` | Ask whether to output JSON. |
| Editing | Text | Append to the focused field. |
| Editing | `Backspace` | Remove one Unicode character from the focused field. |
| Editing | `Tab` | Switch between key and value. |
| Editing | `Enter` | Move from key to value, or save the pair and return to main. |
| Editing | `Esc` | Return to main, keeping the unsaved draft for the next `e`. |
| Exit prompt | `y` | Restore the terminal, then print JSON to stdout. |
| Exit prompt | `n` or `q` | Restore the terminal without printing JSON. |
| Any | `Ctrl-C` | Exit without printing JSON. |

Resize events redraw using the current frame's rectangles. The adapter uses an ordered map for reproducible list and JSON order. Empty keys and values are allowed, as in the upstream tutorial.

The direct Ruby program owns the draw loop and key dispatch. The StreamWeaver-style version declares its fields and key bindings inside `tui`. Its Ruby callbacks decide when to save, clear the draft, or leave the current screen. [The package](../../packages/rustyruby-ratatui/README.md) supplies separate list and rectangle operations and JSON data operations. Ruby formats the rows and chooses their color. Both forms render real Ratatui paragraphs, list items, blocks, clearing regions, and rectangles.

The upstream tutorial explains the [state](https://ratatui.rs/tutorials/json-editor/app/), [event loop and terminal cleanup](https://ratatui.rs/tutorials/json-editor/main/), [main view](https://ratatui.rs/tutorials/json-editor/ui-main/), [editing popup](https://ratatui.rs/tutorials/json-editor/ui-editing/), and [exit popup](https://ratatui.rs/tutorials/json-editor/ui-exit/). This version keeps its controls and draft behavior. The stderr backend also follows its stdout piping design. The compact footer and ordered map are presentation choices in this adaptation.
