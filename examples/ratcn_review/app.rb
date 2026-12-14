require 'rustyruby/ratcn'

approved = false
status = 'Ready'
release_choices = { 'shared' => 'Release shared', 'reserve' => 'Release reserve' }

def approval_controls(approved)
  [
    checkbox('approval.checked', 'Approved', approved),
    button('approval.review', 'Review approval')
  ]
end

ratcn_panel do
  mount approval_controls(approved)

  text 'Build review'
  searchable :build, choices: { shared: 'Build shared', spare: 'Build spare' }

  text 'Release review'
  searchable :release, choices: release_choices, disabled: [:reserve]

  text status

  on_action('approval.checked') { approved = !approved }
  on_action('approval.review') do
    status = 'Waiting for approval'
    status = 'Approval reviewed' if approved
  end
  on_action('build.shared') { status = 'Build accepted' }
  on_action('build.spare') { status = 'Build spare accepted' }
  on_action('release.shared') do
    release_choices = { 'reserve' => 'Release reserve' }
    status = 'Release accepted'
  end
end.run!
