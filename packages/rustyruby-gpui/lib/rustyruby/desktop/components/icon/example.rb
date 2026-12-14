desktop 'icon example' do
  use_component :icon, from: '.'

  editor :sample, model: Sample do
    field :name, required: true
    empty_state :no_records, icon: :folder_open, icon_component: :icon
  end
end
