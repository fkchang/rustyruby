require "ruby2rust/ratatui/widgets"
require "ruby2rust/ratatui/json_data"
# Ratatui's JSON editor in ordinary Ruby calls to a typed native surface.
rust_import 'ratatui::UI', as: :UI

pairs = UI.pairs
key_input = ''
value_input = ''
screen = 'main'
editing = 'key'
finished = false
print_json = false

UI.run_stderr do |terminal|
  until finished
    terminal.draw do |frame|
      area = frame.area
      frame.render(UI.paragraph('Create New Json').green.block(UI.bordered), area.top(3))
      rows = UI.list
      index = 0
      while index < pairs.length
        rows = rows.add("#{pairs.key_at(index)} : #{pairs.value_at(index)}")
        index = index + 1
      end
      frame.render_list(rows.yellow, area.body(3, 3))

      mode = 'Normal Mode | Not Editing Anything'
      keys = '(q) quit / (e) new pair'
      if screen == 'editing'
        mode = "Editing Mode | Editing Json #{editing}"
        keys = 'Esc cancel / Tab switch / Enter next'
      elsif screen == 'exiting'
        mode = 'Exiting'
        keys = '(y) output JSON / (n) discard'
      end
      frame.render(UI.paragraph(mode).block(UI.bordered), area.bottom(3).left(50))
      frame.render(UI.paragraph(keys).red.block(UI.bordered), area.bottom(3).right(50))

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
      elsif screen == 'exiting'
        frame.clear(area)
        frame.render(UI.paragraph('Would you like to output the buffer as json? (y/n)').red.dark.wrapped.block(UI.bordered.title('Y/N')), area.popup(60, 25, 12, 4))
      end
    end

    key = terminal.read_key
    if key == 'ctrl-c'
      finished = true
    elsif screen == 'main'
      if key == 'e'
        screen = 'editing'
        editing = 'key'
      elsif key == 'q'
        screen = 'exiting'
      end
    elsif screen == 'exiting'
      if key == 'y'
        print_json = true
        finished = true
      elsif key == 'n' || key == 'q'
        finished = true
      end
    elsif key == 'enter'
      if editing == 'key'
        editing = 'value'
      else
        pairs.save(key_input, value_input)
        key_input = ''
        value_input = ''
        screen = 'main'
      end
    elsif key == 'tab'
      if editing == 'key'
        editing = 'value'
      else
        editing = 'key'
      end
    elsif key == 'backspace'
      if editing == 'key'
        key_input = UI.backspace_key(key_input)
      else
        value_input = UI.backspace_key(value_input)
      end
    elsif key == 'esc'
      screen = 'main'
    elsif key.length == 1
      if editing == 'key'
        key_input = UI.append_key(key_input, key)
      else
        value_input = UI.append_key(value_input, key)
      end
    end
  end
end

# UI.run_stderr restores raw mode and the alternate screen before this write.
if print_json
  puts UI.json(pairs)
end
