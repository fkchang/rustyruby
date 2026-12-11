require "rustyruby/ratatui/widgets"
require "rustyruby/ratatui/json_data"
require "rustyruby/stream_weaver"
# The same editor expressed with StreamWeaver declarations. The native widgets
# and rects are still ordinary typed calls inside `view`.
rust_import 'ratatui::UI', as: :UI

pairs = UI.pairs
key_input = ''
value_input = ''
screen = 'main'
editing = 'key'
print_json = false

tui 'JSON Editor' do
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

    mode = 'Normal Mode | Not Editing Anything'
    keys = '(q) quit / (e) new pair'
    if screen == 'editing'
      mode = "Editing Mode | Editing Json #{editing}"
      keys = 'Esc cancel / Tab switch / Enter next'
    elsif screen == 'exiting'
      mode = 'Exiting'
      keys = '(y) output JSON / (n) discard'
    end
    text_at mode, at: area.bottom(3).left(50), border: true
    text_at keys, at: area.bottom(3).right(50), border: true, style: :red

    if screen == 'editing'
      popup = area.popup(60, 25, 12, 4)
      panel 'Enter a new key-value pair', at: popup, shade: :dark
      field 'Key', key_input, at: popup.inset(1, 1).left(50), active: editing == 'key'
      field 'Value', value_input, at: popup.inset(1, 1).right(50), active: editing == 'value'
    elsif screen == 'exiting'
      clear at: area
      panel 'Y/N', at: area.popup(60, 25, 12, 4), content: 'Would you like to output the buffer as json? (y/n)', shade: :dark, style: :red, wrap: true
    end
  end

  on_key('ctrl-c') { quit }
  keys_for screen do
    mode 'main' do
      on_key 'e' do
        screen = 'editing'
        editing = 'key'
      end
      on_key('q') { screen = 'exiting' }
    end
    mode 'exiting' do
      on_key 'y' do
        print_json = true
        quit
      end
      on_key('n', 'q') { quit }
    end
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
  end
end.run!(stderr: true)

if print_json
  puts UI.json(pairs)
end
