desktop 'date picker example' do
  use_component :date_picker, from: '.'

  editor :sample, model: Sample do
    field :name, required: true
    field :value, as: :date_picker
  end
end
