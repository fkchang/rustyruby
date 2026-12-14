desktop 'empty example' do
  use_component :empty, from: '.'

  editor :sample, model: Sample do
    field :name, required: true
    table :name
    empty_state :no_records, title: 'No samples yet', description: 'Create a sample to see it here.', action: :new_record, component: :empty
  end
end
