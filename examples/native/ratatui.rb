rust_import 'ratatui::UI', as: :UI

UI.run do |terminal|
  terminal.draw do |frame|
    block = UI.bordered.title('Welcome')
    greeting = UI.paragraph('Hello, Ratatui! 🐭').centered.yellow.block(block)
    frame.render(greeting, frame.area)
  end
  UI.pause(5)
end
