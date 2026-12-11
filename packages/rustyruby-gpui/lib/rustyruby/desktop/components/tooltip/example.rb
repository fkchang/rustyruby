desktop 'Tooltip example' do
  use_component :tooltip, from: '.'

  editor :sample, model: Sample do
    field :name, required: true, tooltip: 'Use a recognizable name for the sample.', tooltip_component: :tooltip
  end
end
