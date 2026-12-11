desktop 'spinner example' do
  use_component :spinner, from: '.'
  import_csv Sample, progress: :spinner, spinner: :spinner
  editor :sample, model: Sample do
    field :name, required: true

  end
end
