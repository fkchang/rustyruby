desktop 'Badge example' do
  use_component :badge, from: '.'

  editor :sample, model: Sample do
    field :name, required: true
    table :name
    column :name, as: :badge, tones: { Active: :info, Done: :success }
  end
end
