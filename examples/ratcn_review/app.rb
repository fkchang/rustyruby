require 'rustyruby/ratcn'

approved = false
status = 'Ready'
release_cancellations = 0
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

  confirm_dialog :approval, on: 'approval.review',
    title: 'Review approval?', description: 'Record the current approval status.'
  confirm_dialog :release, on: 'release.shared',
    title: 'Accept release?', description: 'Remove this release from the review queue.'

  on_action('approval.checked') { approved = !approved }
  on_action('approval.cancel') { status = 'Approval review cancelled' }
  on_action('approval.confirm') do
    status = 'Waiting for approval'
    status = 'Approval reviewed' if approved
  end
  on_action('build.shared') { status = 'Build accepted' }
  on_action('build.spare') { status = 'Build spare accepted' }
  on_action('release.cancel') do
    release_cancellations += 1
    status = "Release cancelled #{release_cancellations}"
  end
  on_action('release.confirm') do
    release_choices = { 'reserve' => 'Release reserve' }
    status = 'Release accepted'
  end
end.run!
