require "prism"
require "tmpdir"

module CrewRoster
  ComputedField = Data.define(:name, :type, :label, :inputs, :ruby_source, :rust_source)
  Highlight = Data.define(:predicate, :label, :tone)
  Validation = Data.define(:name, :field, :message, :inputs, :ruby_source, :rust_source)

  # Use the block's source, never its result on a sample row. Each adapter
  # receives the same typed function, independent of how it loads a record.
  module ComputedFields
    attr_reader :computed_fields, :highlights, :validations

    private

    def highlight(predicate, label:, tone: :warning)
      unless computed_fields.any? { |field| field.name == predicate && field.type == :boolean }
        raise ArgumentError, "expected a computed Boolean for #{predicate}"
      end
      raise ArgumentError, "expected a warning with a label" unless tone == :warning && !label.strip.empty?
      highlights << Highlight.new(predicate, label, tone)
    end

    def invalid_if(name, field:, message:, &block)
      raise ArgumentError, "invalid validation rule #{name}" unless block && available_name?(name)
      inputs = block.parameters.map(&:last)
      unless fields.any? { |column| column.name == field } && !message.strip.empty? &&
          !inputs.empty? && inputs.all? { |input| fields.any? { |column| column.name == input } }
        raise ArgumentError, "validation requires stored inputs, a target field and a message"
      end
      source = helper_source(block, name, inputs)
      compiled = compile_helper(name, :boolean, source, inputs)
      validations << Validation.new(name, field, message, inputs.freeze, source.freeze, compiled.freeze)
    end

    def computed(name, type, label:, &block)
      raise ArgumentError, "invalid computed field #{name}" unless available_name?(name)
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
        node.is_a?(Prism::CallNode) && %i[computed invalid_if].include?(node.name) &&
          node.block&.location&.start_line == line && node.arguments.arguments.first.unescaped == name.to_s
      end
      body = declaration&.block&.body&.slice
      raise ArgumentError, "missing rule body for #{name}" unless body
      "def #{name}(#{inputs.join(', ')})\n  #{body.gsub(/\n    /, "\n")}\nend\n"
    end

    def compile_helper(name, type, source, inputs)
      if File.file?(File.expand_path("../../lib/rustyruby/commands.rb", __dir__))
        require_relative "../../lib/rustyruby/commands"
      else
        require "rustyruby/commands"
      end
      expected = {integer: "i64", boolean: "bool"}.fetch(type)
      functions = computed_fields.map(&:ruby_source) + [source]
      names = computed_fields.map(&:name) + [name]
      compiled = Dir.mktmpdir("crew-field-") do |dir|
        path = File.join(dir, "computed.rb")
        arguments = inputs.map { |key| fields.find { |f| f.name == key }.type == :string ? '""' : "0" }
        File.write(path, functions.join("\n") + "\n#{name}(#{arguments.join(', ')})\n")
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
