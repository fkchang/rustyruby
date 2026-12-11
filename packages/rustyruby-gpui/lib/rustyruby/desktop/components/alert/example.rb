desktop 'Alert example' do
  use_component :alert, from: '.'
  feedback :alert

  editor :sample, model: Sample do
    field :name, required: true
  end
end
