build_choices = { shared: 'Build shared', spare: 'Build spare', query: 'Build query review' }
release_choices = { 'shared' => 'Release shared', 'reserve' => 'Release reserve' }
status = 'Ready'

ratcn_panel do
  text 'Build review'
  searchable :build, choices: build_choices

  text 'Release review'
  searchable :release, choices: release_choices, disabled: [:reserve]

  text status

  on_action('build.shared') { status = 'Build accepted' }
  on_action('build.query') { status = 'Build query accepted' }
  on_action('release.shared') do
    release_choices = { 'reserve' => 'Release reserve' }
    status = 'Release accepted'
  end
  on_action('release.reserve') { status = 'Disabled option ran' }
end.run!
