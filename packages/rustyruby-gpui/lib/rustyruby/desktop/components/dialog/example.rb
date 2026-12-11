desktop 'Dialog example' do
  use_component :dialog, from: '.'
  import_csv Sample, review_dialog: true, dialog: :dialog

  editor :sample, model: Sample do
    field :name, required: true
  end
end
