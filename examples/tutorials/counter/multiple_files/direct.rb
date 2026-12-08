require "ruby2rust/ratatui"
require_relative "update"
require_relative "view"
rust_import "ratatui::UI", as: :UI

count = 0
finished = false
UI.run do |terminal|
  until finished
    terminal.draw do |frame|
      border = UI.bordered.rounded.title("Counter App").title_centered
      message = UI.paragraph(counter_message(count)).centered.yellow.block(border)
      frame.render(message, frame.area)
    end
    key = terminal.poll_key(250)
    count = update_counter(count, key)
    finished = quit_key?(key)
  end
end
