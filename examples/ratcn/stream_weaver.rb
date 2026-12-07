require_relative 'review_card'

build = false
release = false
status = 'Ready'

ratcn_panel do
  mount review_card('build', 'Build', build)
  mount review_card('release', 'Release', release)
  text status

  on_action('build.approved') { build = !build }
  on_action('release.approved') { release = !release }
  on_action('build.review') { status = 'Reviewing Build' }
  on_action('release.review') { status = 'Reviewing Release' }
end.run!
