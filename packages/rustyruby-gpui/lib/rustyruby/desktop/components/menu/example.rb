desktop 'menu example' do
  use_component :menu, from: '.'

  action :new_sample, label: 'New sample' do
    new_record :sample
  end

  menu 'Samples', actions: [:new_sample, :save], component: :menu

  editor :sample, model: Sample do
    field :name, required: true
    table :name
    context_menu actions: [:open_selected], component: :menu
  end
end
