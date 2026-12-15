require 'rustyruby/ratcn'

approved = false
status = 'Ready'
release_cancellations = 0
build_choices = {
  shared: 'Build shared', spare: 'Build spare', linux: 'Build Linux', mac: 'Build macOS',
  windows: 'Build Windows', docs: 'Build docs', smoke: 'Build smoke', nightly: 'Build nightly'
}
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
  searchable :build, choices: build_choices

  text 'Release review'
  searchable :release, choices: release_choices, disabled: [:reserve]

  text status
  text 'Review guide'
  text 'Approve the checklist before reviewing it.'
  text 'Search by label to narrow each review queue.'
  text 'Use arrows to inspect the matching choices.'
  text 'Release acceptance removes the selected row.'
  text 'Page Up and Page Down move through the panel.'
  text 'Ctrl-C quits.'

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
  on_action('build.linux') { status = 'Build Linux accepted' }
  on_action('build.mac') { status = 'Build macOS accepted' }
  on_action('build.windows') { status = 'Build Windows accepted' }
  on_action('build.docs') { status = 'Build docs accepted' }
  on_action('build.smoke') { status = 'Build smoke accepted' }
  on_action('build.nightly') { status = 'Build nightly accepted' }
  on_action('release.cancel') do
    release_cancellations += 1
    status = "Release cancelled #{release_cancellations}"
  end
  on_action('release.confirm') do
    release_choices = { 'reserve' => 'Release reserve' }
    status = 'Release accepted'
  end
end.run!
