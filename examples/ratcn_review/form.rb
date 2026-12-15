require 'rustyruby/ratcn'

name = ''
note = ''
status = 'Ready'

def form_actions()
  [button('send', 'Submit'), button('draft.clear', 'Clear draft')]
end

ratcn_panel do
  text 'Name'
  input :name, value: name, placeholder: 'Your name', submit: 'send'
  text 'Note (optional)'
  input :note, value: note, placeholder: 'Review note', submit: 'send'
  mount form_actions()
  text status
  text 'Name is required.'
  text 'The review note is optional.'
  text 'Enter submits locally. Ctrl-C quits.'

  confirm_dialog :draft, on: 'draft.clear',
    title: 'Clear both fields?', description: 'This discards your local draft.'

  on_action('send') do
    if name.strip.empty?
      status = "Name cannot be blank (#{name.length} characters)"
    else
      status = "Submitted [#{name}] / [#{note}]"
    end
  end
  on_action('draft.cancel') { status = 'Draft kept' }
  on_action('draft.confirm') do
    name = ''
    note = ''
    status = 'Draft cleared'
  end
end.run!
