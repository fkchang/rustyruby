tui 'Welcome' do
  box border: :plain do
    text 'Hello, Ratatui! 🐭', style: { fg: :yellow }, align: :center
  end
end.run!(seconds: 5)
