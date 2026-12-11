require "rustyruby/ratatui/widgets"
rust_import "ratatui::UI", as: :UI

UI.run do |terminal|
  finished = false
  until finished
    terminal.draw do |frame|
      table = UI.table.column(18).column(12)
      table = table.add_row(UI.row.cell("Task").cell("State"))
      table = table.add_row(UI.row.cell("Compile").cell("done"))
      table = table.add_row(UI.row.cell("Inspect").cell("pending"))
      frame.render_table(table, frame.area.top(4))
      frame.render(UI.paragraph("Height: #{frame.area.height} Width: #{frame.area.width}"), frame.area.bottom(1))
    end
    finished = terminal.read_key == "q"
  end
end
