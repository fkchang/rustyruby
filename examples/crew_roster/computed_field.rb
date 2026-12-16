require "prism"
require "tmpdir"

module CrewRoster
  ComputedField = Data.define(:name, :type, :label, :inputs, :ruby_source, :rust_source)

  # Use the block's source, never its result on a sample row. Each adapter
  # receives the same typed function, independent of how it loads a record.
  module ComputedFields
    attr_reader :computed_fields

    private

    def computed(name, type, label:, &block)
      unless name.is_a?(Symbol) && name.to_s.match?(/\A[a-z][a-z0-9_]*\z/) &&
          name != :id && (fields + computed_fields).none? { |field| field.name == name }
        raise ArgumentError, "invalid computed field #{name}"
      end
      raise ArgumentError, "expected a computed field block" unless block
      inputs = block.parameters.map(&:last)
      unless !inputs.empty? && inputs.all? { |input| fields.any? { |f| f.name == input && f.type == :integer } }
        raise ArgumentError, "computed fields require integer column parameters"
      end
      source = helper_source(block, name, inputs)
      compiled = compile_helper(name, type, source, inputs)
      computed_fields << ComputedField.new(name, type, label, inputs.freeze, source.freeze, compiled.freeze)
    end

    def helper_source(block, name, inputs)
      path, line = block.source_location
      declaration = Prism.parse_file(path).value.breadth_first_search do |node|
        node.is_a?(Prism::CallNode) && node.name == :computed &&
          node.block&.location&.start_line == line && node.arguments.arguments.first.unescaped == name.to_s
      end
      body = declaration&.block&.body&.slice
      raise ArgumentError, "missing computed field body for #{name}" unless body
      "def #{name}(#{inputs.join(', ')})\n  #{body.gsub(/\n    /, "\n")}\nend\n"
    end

    def compile_helper(name, type, source, inputs)
      require_relative "../../lib/rustyruby/commands"
      expected = {integer: "i64", boolean: "bool"}.fetch(type)
      functions = computed_fields.map(&:ruby_source) + [source]
      names = computed_fields.map(&:name) + [name]
      compiled = Dir.mktmpdir("crew-field-") do |dir|
        path = File.join(dir, "computed.rb")
        File.write(path, functions.join("\n") + "\n#{name}(#{Array.new(inputs.length, 0).join(', ')})\n")
        RustyRuby::Commands.program(path)
      end
      functions_only = compiled.definitions.all? { |item| item.start_with?("fn rule_") }
      function = compiled.definitions.find { |item| item.start_with?("fn rule_#{name}(") }
      unless functions_only && function && function.lines.first.include?(" -> #{expected} {") && compiled.dependencies.empty?
        raise ArgumentError, "#{name} must return #{type} without external dependencies or runtime helpers"
      end
      function.sub(/\Afn /, "pub fn ").gsub(/\brule_(#{Regexp.union(names.map(&:to_s))})(?=\()/, '\1')
    end
  end
end
