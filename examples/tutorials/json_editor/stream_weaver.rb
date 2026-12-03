# The same editor expressed with StreamWeaver declarations. The native widgets
# and rects are still ordinary typed calls inside `view`.
# Run: bin/ruby2rust run --plugin examples/bindings/tutorial_editor.rb --plugin examples/bindings/tutorial_stream_weaver.rb examples/tutorials/json_editor/stream_weaver.rb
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
    text_at 'Create New Json', at: area.top, border: true, style: :green
    list pairs, at: area.body

    mode = 'Normal Mode | Not Editing Anything'
    keys = '(q) quit / (e) new pair'
    if screen == 'editing'
      mode = "Editing Mode | Editing Json #{editing}"
      keys = 'Esc cancel / Tab switch / Enter next'
    elsif screen == 'exiting'
      mode = 'Exiting'
      keys = '(y) output JSON / (n) discard'
    end
    text_at mode, at: area.footer.left, border: true
    text_at keys, at: area.footer.right, border: true, style: :red

    if screen == 'editing'
      popup = area.popup
      panel 'Enter a new key-value pair', at: popup, shade: :dark
      field 'Key', key_input, at: popup.inset.left, active: editing == 'key'
      field 'Value', value_input, at: popup.inset.right, active: editing == 'value'
    elsif screen == 'exiting'
      clear at: area
      panel 'Y/N', at: area.popup, content: 'Would you like to output the buffer as json? (y/n)', shade: :dark, style: :red, wrap: true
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
