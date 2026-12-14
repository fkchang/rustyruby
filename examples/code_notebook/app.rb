require 'rustyruby/desktop'

desktop 'Code Notebook' do
  resizable_panels :records, :editor

  editor :snippet, model: Snippet do
    field :title, required: true
    field :source, as: :code_editor, language: :ruby, required: true
    actions :save, :revert
  end
end
