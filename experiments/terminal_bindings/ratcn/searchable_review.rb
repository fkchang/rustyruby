status = 'Ready'

ratcn_panel do
  searchable :review, choices: {
    build: 'Build checks',
    release: 'Release plan',
    qa: 'QA queue'
  }

  text status

  on_action('review.build') { status = 'Reviewing Build checks' }
  on_action('review.release') { status = 'Reviewing Release plan' }
  on_action('review.qa') { status = 'Reviewing QA queue' }
end.run!
