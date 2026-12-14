desktop 'resizable example' do
  use_component :resizable, from: '.'
  resizable_panels :records, :editor, component: :resizable

  editor :sample, model: Sample do
    field :name, required: true
  end
end
