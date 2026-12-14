desktop 'Code editor example' do
  use_component :code_editor, from: '.'

  editor :sample, model: Sample do
    field :name, required: true
    field :source, as: :code_editor, language: :ruby
    field :scratch, as: :code_editor, language: :ruby, keymap: :emacs
  end
end
