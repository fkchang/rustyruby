rust_import "os_pipe::ProcessStream", as: :ProcessStream
rust_import "ratatui::UI", as: :UI

def record_kind(line)
  line.split("\t", -1).fetch(0, "")
end

def record_payload(line)
  kind = record_kind(line)
  line.delete_prefix(kind + "\t")
end

def capped(text, limit)
  result = ""
  text.chars.each_with_index do |character, _index|
    result = result + character if result.length < limit
  end
  result
end

def source_for(core, root, id, compiler)
  source = ""
  problem = ""
  response = ProcessStream.query(core, "source", root, id, compiler)
  response.lines.each_with_index do |raw, _index|
    line = raw.chomp
    kind = record_kind(line)
    if kind == "source"
      source = capped(source + record_payload(line) + "\n", 8192)
    elsif kind == "error"
      problem = record_payload(line)
    end
  end
  [source, problem]
end

core = ARGV.fetch(0, "")
root = ARGV.fetch(1, "")
compiler = ARGV.fetch(2, "")
ids = []
titles = []
kinds = []
problem = ""
catalog = ProcessStream.query(core, "catalog", root, "", compiler)
catalog.lines.each_with_index do |raw, _index|
  line = raw.chomp
  kind = record_kind(line)
  if kind == "item"
    parts = record_payload(line).split("\t", -1)
    if parts.length == 3
      ids << parts.fetch(0)
      titles << parts.fetch(1)
      kinds << parts.fetch(2)
    else
      problem = "Invalid catalog record"
    end
  elsif kind == "error"
    problem = record_payload(line)
  end
end
problem = "No examples available" if ids.empty? && problem == ""

selection = 0
source = ""
if !ids.empty?
  selected = ProcessStream.query(core, "select", root, ids.fetch(0), compiler)
  selected.lines.each_with_index do |raw, _index|
    line = raw.chomp
    problem = record_payload(line) if record_kind(line) == "error"
  end
  loaded = source_for(core, root, ids.fetch(0), compiler)
  source = loaded.fetch(0)
  problem = loaded.fetch(1) if loaded.fetch(1) != ""
end

slot = ProcessStream.slot
pending = false
quitting = false
finished = false
focus = "examples"
source_scroll = 0
output = ""
result = "Ready"
action_label = ""
result_seen = false

UI.run_stderr do |terminal|
  until finished
    terminal.draw do |frame|
      area = frame.area
      compact = area.height < 17 || area.width < 56
      header_height = compact ? 1 : 2
      footer_height = compact ? 2 : 3
      body = area.body(header_height, footer_height)
      list_height = compact ? 4 : 6
      output_height = compact ? 2 : 7
      list_area = body.top(list_height)
      source_area = body.body(list_height, output_height)
      output_area = body.bottom(output_height)

      header = compact ? "RustyRuby examples" :
        "RustyRuby  /  Examples browser\nCompiled Ruby core · native terminal"
      frame.render(UI.paragraph(header).yellow, area.top(header_height))

      list_text = compact ? "" : "Examples  [#{focus}]\n"
      ids.each_with_index do |id, index|
        marker = index == selection ? "› " : "  "
        title = titles.fetch(index)
        detail = kinds.fetch(index) == "spec" ? " · spec" : ""
        list_text = list_text + marker + title + detail + "\n"
      end
      if compact
        frame.render(UI.paragraph(list_text).yellow, list_area)
      else
        list_border = UI.bordered.rounded.title("Examples · ↑↓ select · Tab focus")
        frame.render(UI.paragraph(list_text).block(list_border), list_area)
      end

      source_line = source.empty? ? 0 : source_scroll + 1
      source_label = "Source  [read only]  #{source_line}/#{source.lines.length}"
      if compact
        frame.render(UI.paragraph(source_label).yellow, source_area.top(1))
        frame.render(UI.paragraph(source).scroll_lines(source_scroll), source_area.body(1, 0))
      else
        frame.render(UI.paragraph(source).scroll_lines(source_scroll).block(UI.bordered.rounded.title(source_label)), source_area)
      end

      output_label = pending ? "Running · output after completion" : "Output"
      output_view = compact ? output_label + "\n" + output : output
      output_paragraph = UI.paragraph(output_view)
      if compact
        frame.render(output_paragraph, output_area)
      else
        frame.render(output_paragraph.block(UI.bordered.rounded.title(output_label)), output_area)
      end

      status = quitting ? "Finishing current example…" :
        (problem == "" ? (action_label == "" ? result : action_label + ": " + result) : "Error: " + problem)
      hints = pending ? "Run/Check disabled · q finishes action" :
        (compact ? "↑↓/Tab  r Run  c Check  q Quit" :
          "↑↓ select/scroll · Tab focus · PageUp/PageDown source · r Run · c Check · q Quit")
      footer = compact ? capped(status, 120) + "\n" + capped(hints, 120) :
        capped(status, 120) + "\n" + capped(hints, 120)
      frame.render(UI.paragraph(footer).orange, area.bottom(footer_height))
    end

    key = terminal.poll_key(80)
    if key == "q" || key == "esc" || key == "ctrl-c"
      if pending
        quitting = true
      else
        finished = true
      end
    elsif !quitting && key == "tab"
      focus = focus == "examples" ? "source" : "examples"
    elsif !quitting && (key == "pageup" || key == "pagedown" || (focus == "source" && (key == "up" || key == "down")))
      if key == "pageup" || key == "up"
        source_scroll = source_scroll > 0 ? source_scroll - 1 : 0
      elsif source_scroll + 1 < source.lines.length
        source_scroll = source_scroll + 1
      end
    elsif !quitting && !pending && focus == "examples" && (key == "up" || key == "down") && !ids.empty?
      next_selection = selection
      next_selection = selection - 1 if key == "up" && selection > 0
      next_selection = selection + 1 if key == "down" && selection + 1 < ids.length
      if next_selection != selection
        id = ids.fetch(next_selection)
        response = ProcessStream.query(core, "select", root, id, compiler)
        selected = false
        response.lines.each_with_index do |raw, _index|
          line = raw.chomp
          if record_kind(line) == "selected" && record_payload(line) == id
            selected = true
          elsif record_kind(line) == "error"
            problem = record_payload(line)
          end
        end
        if selected
          selection = next_selection
          source_scroll = 0
          loaded = source_for(core, root, id, compiler)
          source = loaded.fetch(0)
          problem = loaded.fetch(1)
        end
      end
    elsif !quitting && !pending && (key == "r" || key == "c") && !ids.empty?
      action = key == "r" ? "run" : "check"
      action_label = key == "r" ? "Run" : "Check"
      slot.launch(core, action, root, ids.fetch(selection), compiler)
      pending = true
      result_seen = false
      result = "Running"
      output = ""
      problem = ""
    end

    drained = 0
    while pending && drained < 64
      event = slot.poll_action
      kind = event.kind
      if kind == "pending"
        drained = 64
      elsif kind == "line"
        line = event.text
        record = record_kind(line)
        if record == "output"
          output = capped(output + record_payload(line) + "\n", 8192)
        elsif record == "result"
          parts = record_payload(line).split("\t", -1)
          result = parts.fetch(0, "failed") + " (exit " + parts.fetch(1, "?") + ")"
          result_seen = true
        elsif record == "error"
          problem = record_payload(line)
        elsif record == "truncated"
          output = capped(output + "[output truncated at " + record_payload(line) + " characters]\n", 8192)
        end
      elsif kind == "exit" || kind == "signal" || kind == "spawn_error"
        problem = "Learning core: " + event.text if kind == "spawn_error"
        result = "Core process failed" if !result_seen && problem == ""
        slot.finish
        pending = false
        finished = true if quitting
      else
        problem = "Learning core stream: " + event.text
      end
      drained = drained + 1
    end
  end
end
