require_relative '../experiments/gpui_kit/editor/compiler'
require 'tmpdir'

app = <<~RUBY
  desktop 'Test records' do
    editor :snippet, model: Snippet do
      field :title, required: true
      field :source
      virtual_list :title, icon: :file_code
      empty_state :no_records, icon: :folder_open
    end
  end
RUBY
schema = <<~RUBY
  class Snippet
    table :snippets
    integer :id, primary_key: true
    string :title
    string :source
  end
RUBY

Dir.mktmpdir('desktop-list-icons') do |directory|
  path = File.join(directory, 'app.rb')
  schema_path = File.join(directory, 'schema.rb')
  File.write(schema_path, schema)
  compile = lambda do |source|
    File.write(path, source)
    EditorDSL.compile(path, schema_path: schema_path).program
  end

  program = compile.call(app)
  raise 'Virtual list or icon missing' unless %w[extension_virtual_list extension_icon].all? { |name| program.source.include?("mod #{name}") }
  raise 'Unrelated Kit features changed' unless program.dependencies.fetch('gpui-kit') == '=0.13.0'
  plain = compile.call(app.lines.reject { |line| line.include?('virtual_list') || line.include?('empty_state') }.join)
  raise 'Legacy lists loaded opt-in bundles' if plain.source.include?('mod extension_virtual_list') || plain.source.include?('mod extension_icon')

  invalid = {
    app.sub(':file_code', ':impossible_icon') => 'unknown icon impossible_icon',
    app.sub(':folder_open', ':impossible_icon') => 'unknown icon impossible_icon',
    app.sub('virtual_list :title', 'virtual_list :missing') => 'virtual_list requires a text field',
    app.sub('    virtual_list :title, icon: :file_code', "    table :title\n    virtual_list :title, icon: :file_code") => 'cannot be combined',
    app.sub('virtual_list :title, icon: :file_code', "virtual_list :title\n    virtual_list :title") => 'one virtual_list',
    app.sub('icon: :file_code', 'icon_component: :icon') => 'icon_component: requires icon:'
  }
  invalid.each do |source, diagnostic|
    begin
      compile.call(source)
    rescue RustyRuby::Unsupported => error
      raise unless error.message.include?(diagnostic)
    else
      raise "Accepted invalid declaration: #{diagnostic}"
    end
  end
end

puts 'Virtual lists and reusable icons validate at declaration time and remain opt-in.'
