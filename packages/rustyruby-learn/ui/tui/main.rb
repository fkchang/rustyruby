rust_import "os_pipe::ProcessStream", as: :ProcessStream
rust_import "base64::LearnWorkspace", as: :LearnWorkspace
rust_import "ratatui::UI", as: :UI

def record_kind(line)
  line.split("\t", -1).fetch(0, "")
end

def record_payload(line)
  line.delete_prefix(record_kind(line) + "\t")
end

def capped(text, limit)
  result = ""
  text.chars.each_with_index do |character, _index|
    result = result + character if result.length < limit
  end
  result
end

def core_query(core, action, root, id, compiler, workspace, revision, payload, token)
  ProcessStream.query(core, action, root, id, compiler, workspace, revision, payload, token)
end

def response_error(response)
  lines = response.lines
  first = lines.fetch(0, "").chomp
  return record_payload(first) if record_kind(first) == "error"
  return "Incompatible learning core: protocol v2 required" unless first == "version\t2"
  ""
end

def open_copy(core, root, id, compiler, workspace)
  response = core_query(core, "open", root, id, compiler, workspace, "", "", "")
  problem = response_error(response)
  source = ""
  revision = ""
  instruction = ""
  expected = ""
  seen_source = false
  if problem == ""
    response.lines.each_with_index do |raw, index|
      if index > 0
        line = raw.chomp
        kind = record_kind(line)
        payload = record_payload(line)
        if kind == "revision"
          revision = payload
        elsif kind == "source64"
          seen_source = true
          if LearnWorkspace.valid64(payload)
            source = LearnWorkspace.decode64(payload)
          else
            problem = "Invalid or oversized source from core"
          end
        elsif kind == "instruction"
          instruction = payload
        elsif kind == "expected64"
          if LearnWorkspace.valid64(payload)
            expected = LearnWorkspace.decode64(payload)
          else
            problem = "Invalid exercise target from core"
          end
        elsif kind == "error" || kind == "conflict"
          problem = payload
        end
      end
    end
  end
  problem = "Incomplete open response" if problem == "" && (!seen_source || revision.length != 64)
  [source, revision, instruction, expected, problem]
end

def select_copy(core, root, id, compiler, workspace)
  response = core_query(core, "select", root, id, compiler, workspace, "", "", "")
  problem = response_error(response)
  selected = false
  if problem == ""
    response.lines.each_with_index do |raw, index|
      if index > 0
        line = raw.chomp
        selected = true if record_kind(line) == "selected" && record_payload(line) == id
        problem = record_payload(line) if record_kind(line) == "error"
      end
    end
  end
  problem = "Selection unavailable" if problem == "" && !selected
  problem
end

def save_copy(core, root, id, compiler, workspace, revision, draft)
  stage = LearnWorkspace.stage(draft)
  return ["", record_payload(stage)] if stage.start_with?("error\t")
  response = core_query(core, "save", root, id, compiler, workspace, revision, stage, "")
  LearnWorkspace.cleanup_stage(stage)
  problem = response_error(response)
  saved = ""
  if problem == ""
    response.lines.each_with_index do |raw, index|
      if index > 0
        line = raw.chomp
        kind = record_kind(line)
        saved = record_payload(line) if kind == "saved"
        problem = "Revision conflict. Reload or discard draft." if kind == "conflict"
        problem = record_payload(line) if kind == "error"
      end
    end
  end
  problem = "Incomplete save response" if problem == "" && saved.length != 64
  [saved, problem]
end

def reset_copy(core, root, id, compiler, workspace, revision)
  response = core_query(core, "reset", root, id, compiler, workspace, revision, "", "")
  problem = response_error(response)
  saved = ""
  if problem == ""
    response.lines.each_with_index do |raw, index|
      if index > 0
        line = raw.chomp
        kind = record_kind(line)
        saved = record_payload(line) if kind == "saved"
        problem = "Revision conflict. Reload or discard draft." if kind == "conflict"
        problem = record_payload(line) if kind == "error"
      end
    end
  end
  problem = "Incomplete reset response" if problem == "" && saved.length != 64
  [saved, problem]
end

core = ARGV.fetch(0, "")
root = ARGV.fetch(1, "")
compiler = ARGV.fetch(2, "")
workspace = ARGV.fetch(3, "")
university = ARGV.fetch(4, "") == "university"
ids = []
titles = []
kinds = []
codes = []
labels = []
category_ids = []
category_labels = []
categories = []
lesson_ids = []
lesson_whys = []
lesson_hints = []
whys = []
step_hints = []
completed_ids = ["-"]
next_id = "-"
progress_seen = false
problem = ""
catalog = core_query(core, "catalog", root, university ? "university" : "", compiler, workspace, "", "", "")
problem = response_error(catalog)
if problem == ""
  catalog.lines.each_with_index do |raw, index|
    if index > 0
      line = raw.chomp
      kind = record_kind(line)
      parts = record_payload(line).split("\t", -1)
      if kind == "item" && parts.length == 3
        ids << parts.fetch(0)
        titles << parts.fetch(1)
        kinds << parts.fetch(2)
      elsif kind == "action" && parts.length == 3
        codes << parts.fetch(1)
        labels << parts.fetch(2)
      elsif kind == "category" && parts.length == 2
        category_ids << parts.fetch(0)
        category_labels << parts.fetch(1)
      elsif university && kind == "lesson" && parts.length == 3
        lesson_ids << parts.fetch(0)
        lesson_whys << parts.fetch(1)
        lesson_hints << parts.fetch(2)
      elsif university && kind == "progress" && parts.length == 2
        progress_seen = true
        next_id = parts.fetch(0)
        completed_ids = parts.fetch(1).split(",", -1)
      elsif kind == "error"
        problem = record_payload(line)
      end
    end
  end
end
if university && problem == ""
  ids.each_with_index do |id, _index|
    why = ""
    hint = ""
    matches = 0
    lesson_ids.each_with_index do |lesson_id, lesson_index|
      if lesson_id == id
        why = lesson_whys.fetch(lesson_index)
        hint = lesson_hints.fetch(lesson_index)
        matches = matches + 1
      end
    end
    whys << why
    step_hints << hint
    problem = "Incomplete University lesson" if matches != 1
  end
  problem = "Incomplete University progress" if !progress_seen || lesson_ids.length != ids.length
  if next_id != "-"
    found_next = false
    ids.each_with_index do |id, _index|
      found_next = true if id == next_id
    end
    problem = "Invalid University progress" unless found_next
  end
end
problem = "Invalid catalog response" if problem == "" && (ids.empty? || ids.length != codes.length)
if problem == ""
  ids.each_with_index do |id, _index|
    category = "Examples"
    matches = 0
    category_ids.each_with_index do |category_id, category_index|
      if category_id == id
        category = category_labels.fetch(category_index)
        matches = matches + 1
      end
    end
    categories << category
    problem = "Invalid catalog category" if matches > 1 || (!category_ids.empty? && matches != 1)
  end
  problem = "Invalid catalog category" if !category_ids.empty? && category_ids.length != ids.length
end

row_indexes = []
catalog_row = 0
last_category = ""
categories.each_with_index do |category, _index|
  if !university && category != last_category
    catalog_row = catalog_row + 1
    last_category = category
  end
  row_indexes << catalog_row
  catalog_row = catalog_row + 1
end

selection = 0
if university && next_id != "-"
  ids.each_with_index do |id, index|
    selection = index if id == next_id
  end
end
source = ""
revision = ""
instruction = ""
expected = ""
if problem == ""
  problem = select_copy(core, root, ids.fetch(selection), compiler, workspace)
  if problem == ""
    opened = open_copy(core, root, ids.fetch(selection), compiler, workspace)
    source = opened.fetch(0)
    revision = opened.fetch(1)
    instruction = opened.fetch(2)
    expected = opened.fetch(3)
    problem = opened.fetch(4)
  end
end

editor = UI.editor(source)
slot = ProcessStream.slot
saved_source = source
draft = source
focus = "browser"
modal = ""
next_selection = 0
pending = false
stopping = false
quitting = false
finished = false
version_seen = false
result_seen = false
stop_token = ""
output = ""
actual = ""
feedback_seen = false
result = "Ready"
action_label = ""
catalog_scroll = 0
hint_visible = false
info_scroll = 0
info_line_limit = 0
result_status = ""
result_exit = ""
job_progress_seen = false

UI.run_stderr do |terminal|
  paste_guard = UI.paste_guard
  until finished
    terminal.draw do |frame|
      area = frame.area
      compact = area.height < 22 || area.width < 58
      header_height = compact ? 1 : 2
      footer_height = 3
      body = area.body(header_height, footer_height)
      list_height = compact ? 3 : (university ? 7 : 8)
      output_height = compact ? 2 : (university ? 7 : 6)
      list_area = body.top(list_height)
      editor_area = body.body(list_height, output_height)
      output_area = body.bottom(output_height)

      current_category = categories.length > selection ? categories.fetch(selection) : "Examples"
      category_total = 0
      category_position = 0
      categories.each_with_index do |category, index|
        if category == current_category
          category_total = category_total + 1
          category_position = category_position + 1 if index <= selection
        end
      end
      position = "#{category_position}/#{category_total} · #{selection + 1}/#{ids.length}"
      completed_count = completed_ids.include?("-") ? 0 : completed_ids.length
      heading = university ? "RustyRuby University · #{completed_count}/#{ids.length} complete" :
        "RustyRuby / " + current_category + " " + position
      step_title = ids.empty? ? "" : titles.fetch(selection)
      context = university ? "Step #{selection + 1}: " + step_title :
        (instruction == "" ? "Working copy: " + workspace : instruction)
      header = compact ? (university ? "University #{selection + 1}/#{ids.length} · #{completed_count} done" :
        current_category + " " + position) : heading + "\n" + context
      frame.render(UI.paragraph(capped(header, 180)), area.top(header_height))

      catalog_rows = []
      last_category = ""
      ids.each_with_index do |id, index|
        category = categories.length > index ? categories.fetch(index) : "Examples"
        if !university && category != last_category
          catalog_rows << "  [" + category + "]"
          last_category = category
        end
        marker = index == selection ? "› " : "  "
        marker = (index == selection ? "›" : " ") + (completed_ids.include?(id) ? "✓ " : "○ ") if university
        catalog_rows << marker + titles.fetch(index)
      end
      visible_rows = compact ? list_area.height : (list_area.height > 2 ? list_area.height - 2 : 1)
      if row_indexes.length > selection && visible_rows > 0
        selected_row = row_indexes.fetch(selection)
        catalog_scroll = selected_row if selected_row < catalog_scroll
        if selected_row >= catalog_scroll + visible_rows
          catalog_scroll = selected_row - visible_rows + 1
        end
      end
      list_text = ""
      catalog_rows.each_with_index do |row, index|
        if index >= catalog_scroll && index < catalog_scroll + visible_rows
          list_text = list_text + row + "\n"
        end
      end
      if compact
        frame.render(UI.paragraph(list_text), list_area)
      else
        list_title = university ? "Course steps · ✓ completed" : "Examples · ↑↓ select · [ ] category"
        frame.render(UI.paragraph(list_text).block(UI.bordered.rounded.title(list_title)), list_area)
      end

      dirty = draft != saved_source
      edit_label = "Ruby source  [" + focus + (dirty ? " · unsaved" : " · saved") + "]"
      if compact
        frame.render(UI.paragraph(edit_label), editor_area.top(1))
        frame.render_editor(editor, editor_area.body(1, 0), focus == "editor")
      else
        frame.render(UI.paragraph(edit_label), editor_area.top(1))
        frame.render_editor(editor, editor_area.body(1, 0), focus == "editor")
      end

      feedback = feedback_seen ? "Expected: " + expected.chomp + "\nActual: " +
        (actual == "" ? "(no output)" : actual.chomp) + "\n" : ""
      output_text = feedback + output
      if university
        why = whys.length > selection ? whys.fetch(selection) : ""
        hint = step_hints.length > selection ? step_hints.fetch(selection) : ""
        lesson_info = "Why: " + why + "\nTask: " + instruction + "\nExpected: " + expected.chomp + "\n"
        lesson_info = lesson_info + "Hint: " + hint + "\n" if hint_visible
        if feedback_seen
          output_text = feedback + (result_status == "failed" && result_exit != "0" ?
            "Compiler or runtime error:\n" + output : "") + "\nTask: " + instruction + "\nWhy: " + why
          output_text = output_text + "\nHint: " + hint if hint_visible
        else
          output_text = lesson_info + output
        end
      end
      info_line_limit = output_text.length
      output_label = pending ? (stopping ? "Stopping" : "Running") :
        (university ? (feedback_seen ? "Verify feedback" : "Lesson") : "Output")
      if compact
        frame.render(UI.paragraph(output_label), output_area.top(1))
        frame.render(UI.paragraph(capped(output_text, 8192)).wrapped.scroll_lines(info_scroll), output_area.body(1, 0))
      else
        frame.render(UI.paragraph(capped(output_text, 8192)).wrapped.scroll_lines(info_scroll).block(UI.bordered.rounded.title(output_label)), output_area)
      end

      status = if modal == "select" || modal == "quit"
        "Unsaved draft: S Save / D Discard / C Cancel"
      elsif modal == "reset"
        compact ? "Replace copy + draft with original? Y/N" :
          "Replace saved and unsaved with shipped original? Y/N"
      elsif modal == "reload"
        compact ? "Discard draft; reload saved copy? Y/N" :
          "Discard unsaved draft and reload saved copy? Y/N"
      elsif problem != ""
        "Error: " + problem
      elsif pending
        stopping ? "Stopping current action…" : "Running " + action_label + "…"
      elsif university && result_status == "failed" && result_exit == "0"
        "Output differs from expected. Edit and Verify again."
      elsif university && result_status == "failed"
        "Compiler or runtime error. Read output, then Verify again."
      elsif university && next_id == "-"
        "All University steps complete. Review a step or quit."
      elsif university && result_status == "passed"
        "Step complete. Press n to continue."
      elsif university && result == "Ready"
        compact ? instruction : "Edit the source, then Verify. h Hint · PgDn details."
      elsif result == "Ready" && instruction != ""
        instruction
      else
        action_label == "" ? result : action_label + ": " + result
      end
      hints = if pending
        "s Stop · q Quit after stop"
      elsif focus == "editor"
        compact ? "INSERT · Esc browser · Ctrl-S Save" :
          "INSERT · Esc browser · Ctrl-S Save · Ctrl-L Redraw · Ctrl-A/E ends · Ctrl-Y Yank"
      else
        action_hint = labels.empty? ? "" : labels.fetch(selection)
        if university
          compact ? "↑↓ steps · Tab/e Edit · v Verify · h Hint\nn Next · PgDn Info · q Quit" :
            "↑↓ Steps · Tab/e Edit · v Verify · h Hint · n Continue\nPgUp/PgDn lesson · Ctrl-S Save · x Restore · q Quit"
        else
          compact ? "↑↓ select [ ] group · Tab/e Edit · r Act\nx Orig l Reload q Quit" :
            "↑↓ Select · [ ] Category · Tab/e Edit · r/Enter " + action_hint + "\n" +
            "x Restore original · l Reload saved · q Quit · Ctrl-L Redraw"
        end
      end
      frame.render(UI.paragraph(capped(status, 150) + "\n" + capped(hints, 150)),
        area.bottom(footer_height))
    end

    input = terminal.poll_editor_event(80)
    key = input.name
    dirty = draft != saved_source
    reload_clean = modal == "" && !pending && focus == "browser" &&
      key == "l" && !dirty && !ids.empty?

    if key == "ctrl-l" || key == "resize"
      terminal.clear_screen
    elsif pending
      if key == "s" || key == "q" || key == "ctrl-c"
        quitting = true if key == "q" || key == "ctrl-c"
        unless stopping
          stop_result = LearnWorkspace.request_stop(stop_token)
          problem = record_payload(stop_result) if stop_result.start_with?("error\t")
          stopping = true if problem == ""
        end
      end
    elsif modal == "select" || modal == "quit"
      if key == "c" || key == "C" || key == "esc"
        modal = ""
      elsif key == "d" || key == "D" || key == "s" || key == "S"
        accepted = true
        if key == "s" || key == "S"
          saved = save_copy(core, root, ids.fetch(selection), compiler, workspace, revision, draft)
          problem = saved.fetch(1)
          if problem == ""
            revision = saved.fetch(0)
            saved_source = draft
            result = "Saved"
          else
            accepted = false
          end
        end
        if accepted
          if modal == "quit"
            finished = true
          else
            candidate = ids.fetch(next_selection)
            problem = select_copy(core, root, candidate, compiler, workspace)
            if problem == ""
              opened = open_copy(core, root, candidate, compiler, workspace)
              problem = opened.fetch(4)
              if problem == ""
                selection = next_selection
                source = opened.fetch(0)
                revision = opened.fetch(1)
                instruction = opened.fetch(2)
                expected = opened.fetch(3)
                editor.editor_replace(source)
                saved_source = source
                draft = source
                output = ""
                actual = ""
                feedback_seen = false
                result = "Ready"
                action_label = ""
                hint_visible = false
                info_scroll = 0
                result_status = ""
                result_exit = ""
              end
            end
          end
        end
        modal = ""
      end
    elsif modal == "reset" || modal == "reload" || reload_clean
      if key == "n" || key == "N" || key == "esc"
        modal = ""
      elsif reload_clean || key == "y" || key == "Y"
        restoring_original = modal == "reset"
        discarded_draft = dirty
        prior_source = saved_source
        prior_revision = revision
        if restoring_original
          reset = reset_copy(core, root, ids.fetch(selection), compiler, workspace, revision)
          problem = reset.fetch(1)
        else
          problem = ""
        end
        if problem == ""
          opened = open_copy(core, root, ids.fetch(selection), compiler, workspace)
          problem = opened.fetch(4)
          if problem == ""
            source = opened.fetch(0)
            revision = opened.fetch(1)
            instruction = opened.fetch(2)
            expected = opened.fetch(3)
            editor.editor_replace(source)
            saved_source = source
            draft = source
            output = ""
            actual = ""
            feedback_seen = false
            result = if restoring_original
              "Restored shipped original (saved and draft)"
            elsif discarded_draft
              "Reloaded saved copy; draft discarded"
            elsif source == prior_source && revision == prior_revision
              "Reload unchanged; x restores original"
            else
              "Reloaded saved copy from disk"
            end
            action_label = ""
            result_status = ""
            result_exit = ""
            info_scroll = 0
          end
        end
        modal = ""
      end
    elsif focus == "editor"
      if key == "esc"
        focus = "browser"
      elsif key == "ctrl-s"
        saved = save_copy(core, root, ids.fetch(selection), compiler, workspace, revision, draft)
        problem = saved.fetch(1)
        if problem == ""
          revision = saved.fetch(0)
          saved_source = draft
          result = "Saved"
        end
      elsif key != "tick" && key != "resize"
        edit_problem = editor.editor_input(input)
        problem = edit_problem if edit_problem != ""
        draft = editor.editor_text
      end
    else
      if key == "q" || key == "ctrl-c"
        if dirty
          modal = "quit"
        else
          finished = true
        end
      elsif key == "e" || key == "tab"
        focus = "editor" if problem == "" && !ids.empty?
      elsif university && key == "h"
        hint_visible = !hint_visible
        info_scroll = 0
      elsif university && (key == "pageup" || key == "pagedown")
        if key == "pageup"
          info_scroll = info_scroll > 0 ? info_scroll - 1 : 0
        elsif info_scroll + 1 < info_line_limit
          info_scroll = info_scroll + 1
        end
      elsif key == "up" || key == "down" || key == "[" || key == "]" || (university && key == "n")
        candidate_index = selection
        candidate_index = selection - 1 if key == "up" && selection > 0
        candidate_index = selection + 1 if key == "down" && selection + 1 < ids.length
        if university && key == "n" && next_id != "-"
          ids.each_with_index do |id, index|
            candidate_index = index if id == next_id
          end
        end
        if key == "[" && !ids.empty? && categories.length == ids.length
          current_category = categories.fetch(selection)
          index = selection - 1
          while index >= 0 && categories.fetch(index) == current_category
            index = index - 1
          end
          if index >= 0
            candidate_index = index
            while candidate_index > 0 && categories.fetch(candidate_index - 1) == categories.fetch(candidate_index)
              candidate_index = candidate_index - 1
            end
          end
        elsif key == "]" && !ids.empty? && categories.length == ids.length
          current_category = categories.fetch(selection)
          index = selection + 1
          while index < ids.length && categories.fetch(index) == current_category
            index = index + 1
          end
          candidate_index = index if index < ids.length
        end
        if candidate_index != selection
          if dirty
            next_selection = candidate_index
            modal = "select"
          else
            candidate = ids.fetch(candidate_index)
            problem = select_copy(core, root, candidate, compiler, workspace)
            if problem == ""
              opened = open_copy(core, root, candidate, compiler, workspace)
              problem = opened.fetch(4)
              if problem == ""
                selection = candidate_index
                source = opened.fetch(0)
                revision = opened.fetch(1)
                instruction = opened.fetch(2)
                expected = opened.fetch(3)
                editor.editor_replace(source)
                saved_source = source
                draft = source
                output = ""
                actual = ""
                feedback_seen = false
                result = "Ready"
                action_label = ""
                hint_visible = false
                info_scroll = 0
                result_status = ""
                result_exit = ""
              end
            end
          end
        end
      elsif key == "x" && !ids.empty?
        modal = "reset"
      elsif key == "l" && !ids.empty?
        modal = "reload" if dirty
      elsif key == "ctrl-s" && !ids.empty?
        saved = save_copy(core, root, ids.fetch(selection), compiler, workspace, revision, draft)
        problem = saved.fetch(1)
        if problem == ""
          revision = saved.fetch(0)
          saved_source = draft
          result = "Saved"
        end
      elsif (key == "r" || key == "v" || key == "enter") && !ids.empty?
        saved = save_copy(core, root, ids.fetch(selection), compiler, workspace, revision, draft)
        problem = saved.fetch(1)
        if problem == ""
          revision = saved.fetch(0)
          saved_source = draft
          stop_token = LearnWorkspace.create_stop_token
          if stop_token.start_with?("error\t")
            problem = record_payload(stop_token)
          else
            action_label = labels.fetch(selection)
            slot.launch(core, codes.fetch(selection), root, ids.fetch(selection), compiler,
              workspace, revision, "", stop_token)
            pending = true
            stopping = false
            version_seen = false
            result_seen = false
            result = "Running"
            output = ""
            actual = ""
            feedback_seen = false
            job_progress_seen = false
            result_status = ""
            result_exit = ""
            info_scroll = 0
          end
        end
      end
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
        if !version_seen
          if line == "version\t2"
            version_seen = true
          else
            problem = "Incompatible learning core: protocol v2 required"
          end
        elsif record == "output"
          output = capped(output + record_payload(line) + "\n", 8192)
        elsif record == "expected64" || record == "actual64"
          payload = record_payload(line)
          if LearnWorkspace.valid64(payload)
            if record == "expected64"
              expected = LearnWorkspace.decode64(payload)
            else
              actual = LearnWorkspace.decode64(payload)
              feedback_seen = true
            end
          else
            problem = "Invalid result payload from core"
          end
        elsif university && record == "progress"
          parts = record_payload(line).split("\t", -1)
          if parts.length == 2
            next_id = parts.fetch(0)
            completed_ids = parts.fetch(1).split(",", -1)
            job_progress_seen = true
          else
            problem = "Invalid University progress"
          end
        elsif record == "result"
          parts = record_payload(line).split("\t", -1)
          result_status = parts.fetch(0, "failed")
          result_exit = parts.fetch(1, "?")
          result = result_status + " (exit " + result_exit + ")"
          result_seen = true
        elsif record == "truncated"
          output = capped(output + "[output truncated at " + record_payload(line) + " characters]\n", 8192)
        elsif record == "error" || record == "conflict"
          problem = record_payload(line)
        end
      elsif kind == "exit" || kind == "signal" || kind == "spawn_error"
        problem = "Learning core: " + event.text if kind == "spawn_error"
        problem = "Incompatible learning core: protocol v2 required" if !version_seen && problem == ""
        result = "Core process failed" if !result_seen && problem == ""
        problem = "Missing University progress" if university && result_seen && !job_progress_seen && problem == ""
        slot.finish
        LearnWorkspace.cleanup_stop_token(stop_token)
        stop_token = ""
        pending = false
        finished = true if quitting
      else
        problem = "Learning core stream: " + event.text
      end
      drained = drained + 1
    end
  end
end
