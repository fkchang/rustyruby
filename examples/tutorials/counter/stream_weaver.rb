require "rustyruby/stream_weaver"
# The counter's state transitions are visible as small key declarations.
rust_import 'ratatui::UI', as: :UI

counter = 0
tui 'Counter App Tutorial' do
  view do |frame|
    title = UI.line(UI.span(' Counter App Tutorial ')).bold.centered
    legend = UI.line(UI.span(' Decrement '))
    legend = legend.add(UI.span('<Left>').blue.bold).add(UI.span(' Increment '))
    legend = legend.add(UI.span('<Right>').blue.bold).add(UI.span(' Quit '))
    legend = legend.add(UI.span('<Q> ').blue.bold).centered
    value = UI.line(UI.span('Value: ')).add(UI.span("#{counter}").yellow)
    box title_line: title, footer_line: legend, border: :thick do
      text_line value, align: :center
    end
  end

  on_key 'right' do
    counter = counter + 1 if counter < 255
  end

  on_key 'left' do
    counter = counter - 1 if counter > 0
  end

  on_key 'q' do
    quit
  end
end.run!
