desktop 'progress example' do
  use_component :progress, from: '.'
  import_csv Sample, progress: :progress, spinner: :progress
  editor :sample, model: Sample do
    field :name, required: true

  end
end
