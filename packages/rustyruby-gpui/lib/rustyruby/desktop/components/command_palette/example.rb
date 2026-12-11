desktop 'command palette example' do
  use_component :command_palette, from: '.'

  action :new_sample, label: 'New sample' do
    new_record :sample
  end

  command_palette shortcut: 'primary-k', component: :command_palette

  editor :sample, model: Sample do
    field :name, required: true
  end
end
