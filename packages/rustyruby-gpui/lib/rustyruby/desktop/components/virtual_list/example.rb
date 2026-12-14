desktop 'virtual list example' do
  use_component :virtual_list, from: '.'

  editor :sample, model: Sample do
    field :name, required: true
    virtual_list :name, component: :virtual_list
  end
end
