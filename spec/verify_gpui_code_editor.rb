require_relative '../experiments/gpui_kit/editor/compiler'
require 'tmpdir'

Dir.mktmpdir('desktop-code-editor') do |dir|
  schema = File.join(dir, 'schema.rb')
  path = File.join(dir, 'app.rb')
  File.write(schema, <<~RUBY)
    class Snippet
      table :snippets
      integer :id, primary_key: true
      string :title
      string :source
      integer :priority
    end
  RUBY
  compile = lambda do |field|
    File.write(path, <<~RUBY)
      desktop 'Code test' do
        editor :snippet, model: Snippet do
          field :title, required: true
          #{field}
        end
      end
    RUBY
    EditorDSL.compile(path, schema_path: schema)
  end
  field = 'field :source, as: :code_editor, language: :ruby'
  ['platform', 'emacs', nil].each do |keymap|
    option = keymap ? ", keymap: :#{keymap}" : ''
    result = compile.call("#{field}#{option}\n    field :priority")
    source = result.definitions.first.fields.find { |item| item.column.name == 'source' }
    raise 'Missing editor metadata' unless source.component == 'code_editor' && source.language == 'ruby'
    raise 'Wrong code editor keymap' unless source.keymap == (keymap || 'platform')
    raise 'Ruby highlighting dependency missing' unless result.program.dependencies.fetch('gpui-kit')[:features].include?('tree-sitter-ruby')
  end
  ordinary = compile.call("field :source, multiline: true\n    field :priority")
  raise 'Ruby highlighting dependency leaked to ordinary fields' unless ordinary.program.dependencies.fetch('gpui-kit') == '=0.13.0'

  failures = {
    "field :source, language: :ruby\n    field :priority" => 'language:',
    "field :source, as: :code_editor\n    field :priority" => 'language:',
    "#{field.sub(':ruby', ':python')}\n    field :priority" => 'language:',
    "#{field}, keymap: :vim\n    field :priority" => 'keymap:',
    "#{field}, multiline: true\n    field :priority" => 'custom field component',
    "#{field.sub(':source', ':priority')}\n    field :source" => 'string schema type'
  }
  failures.each do |declaration, message|
    begin
      compile.call(declaration)
    rescue RustyRuby::Unsupported => error
      raise unless error.message.include?(message)
    else
      raise "Accepted unsupported field declaration #{declaration.inspect}"
    end
  end
end

puts 'Desktop code editor DSL validates language, keymap, and string fields. Ruby highlighting is opt-in.'
