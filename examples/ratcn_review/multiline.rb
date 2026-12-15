require 'rustyruby/ratcn'

note = ''
status = 'Ready'

def note_actions()
  [button('submit', 'Submit note'), button('draft.clear', 'Clear note')]
end

def note_preview(note)
  note.gsub("\\", "\\\\\\\\").gsub("\n", "\\n").gsub("\t", "\\t")
end

ratcn_panel do
  text 'Review note'
  textarea :note, value: note, rows: 4, placeholder: 'Type review notes'
  mount note_actions()
  text status
  text 'Enter inserts a line. Tab to Submit note.'
  text 'Ctrl-C quits.'

  confirm_dialog :draft, on: 'draft.clear',
    title: 'Clear this note?', description: 'This discards your local draft.'

  on_action('submit') do
    if note.strip.empty?
      status = "Note cannot be blank. Draft: [#{note_preview(note)}]"
    else
      status = "Submitted [#{note_preview(note)}]"
    end
  end
  on_action('draft.cancel') { status = 'Draft kept' }
  on_action('draft.confirm') do
    note = ''
    status = 'Draft cleared'
  end
end.run!
