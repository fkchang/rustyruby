require_relative "../experiments/gpui_kit/editor/compiler"
require "tmpdir"

example = File.expand_path("../examples/project_desk", __dir__)
schema = File.join(example, "schema.rb")
source = File.read(File.join(example, "app.rb")).sub("require 'rustyruby/desktop'", "")

Dir.mktmpdir("desktop-keymap") do |dir|
  path = File.join(dir, "app.rb")
  compile = lambda do |field, keymap|
    File.write(path, source.sub(field, "#{field}, keymap: :#{keymap}"))
    EditorDSL.compile(path, schema_path: schema)
  end
  ["field :title", "field :notes"].each do |field|
    fields = compile.call(field, :emacs).definitions.flat_map(&:fields)
    names = fields.select { |item| item.keymap == "emacs" }.map { |item| item.column.name }
    abort "Keymap leaked across fields" unless names == [field.delete_prefix("field :")]
  end

  [["field :notes", :unknown, "keymap: expects"], ["field :priority", :emacs, "keymap: needs"]].each do |field, keymap, message|
    begin
      compile.call(field, keymap)
      abort "Unexpectedly accepted #{keymap} on #{field}"
    rescue RustyRuby::Unsupported => error
      raise unless error.message.include?(message)
    end
  end
end
puts "Desktop keymaps are scoped to text fields and reject unsupported options."
