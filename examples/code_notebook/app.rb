require 'rustyruby/desktop'

desktop 'Code Notebook' do
  resizable_panels :records, :editor

  editor :snippet, model: Snippet do
    field :title, required: true
    field :source, as: :code_editor, language: :ruby, required: true
    virtual_list :title, icon: :file_code
    empty_state :no_records, icon: :folder_open
    actions :save, :revert
  end
end
