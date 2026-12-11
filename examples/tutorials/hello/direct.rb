require "rustyruby/ratatui"
# Hello Ratatui: draw at the top-left, then wait for one key press.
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
