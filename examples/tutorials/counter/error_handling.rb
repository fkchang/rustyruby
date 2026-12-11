require "rustyruby/ratatui"
# Synthetic failure from the error-handling chapter: three Right presses fail.
# UI.run reports the error only after attempting to restore the terminal.
rust_import 'ratatui::UI', as: :UI

counter = 0
finished = false
UI.run do |terminal|
  until finished
    terminal.draw do |frame|
      title = UI.line(UI.span(' Counter App Tutorial ')).bold.centered
      legend = UI.line(UI.span(' Decrement '))
      legend = legend.add(UI.span('<Left>').blue.bold).add(UI.span(' Increment '))
      legend = legend.add(UI.span('<Right>').blue.bold).add(UI.span(' Quit '))
      legend = legend.add(UI.span('<Q> ').blue.bold).centered
      border = UI.bordered.thick.title_line(title).title_bottom_line(legend)
      value_line = UI.line(UI.span('Value: ')).add(UI.span("#{counter}").yellow)
      value = UI.paragraph_line(value_line).centered.block(border)
      frame.render(value, frame.area)
    end

    key = terminal.read_key
    if key == 'q'
      finished = true
    elsif key == 'right'
      counter = counter + 1
      UI.fail('counter overflow') if counter > 2
    elsif key == 'left'
      UI.fail('counter underflow') if counter == 0
      counter = counter - 1
    end
  end
end
