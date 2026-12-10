require "prism"
require_relative "schema"

module Ruby2Rust
  module SeaORM
    class RubySchema
      def self.load(path)
        raise ArgumentError, "missing schema.rb at #{path}" unless File.file?(path)
        parsed = Prism.parse_file(path)
        if (error = parsed.errors.first)
          raise ArgumentError, "#{path}:#{error.location.start_line}: #{error.message}"
        end
        classes = parsed.value.statements&.body || []
        raise ArgumentError, "#{path}: expected at least one model class" if classes.empty?
        names = classes.map { |node| model_name(node, path) }
        raise ArgumentError, "#{path}: duplicate model class" unless names.uniq == names
        begin
          Schema.new("tables" => classes.map { |node| table(node, path) })
        rescue ArgumentError => error
          raise ArgumentError, "#{path}: #{error.message}"
        end
      end

      def self.model_name(node, path)
        unless node.is_a?(Prism::ClassNode) && node.constant_path.is_a?(Prism::ConstantReadNode) &&
            node.superclass.nil? && node.name.to_s.match?(/\A[A-Z][A-Za-z0-9]*\z/)
          fail_at(node, path, "expected a plain model class")
        end
        node.name
      end

      def self.table(node, path)
        declarations = node.body&.body || []
        first = declarations.shift
        name, flags = declaration(first, path, %i[table])
        fail_at(first, path, "table does not take flags") unless flags.empty?
        relationships = {"belongs_to" => [], "has_many" => []}
        hooks = []
        methods = {}
        declarations = declarations.reject do |item|
          if item.is_a?(Prism::DefNode)
            fail_at(item, path, "hook methods must have no arguments or explicit receiver") if item.receiver || item.parameters
            methods[item.name.to_s] = item
            true
          elsif item.is_a?(Prism::CallNode) && %i[belongs_to has_many before_save].include?(item.name)
            field, flags = declaration(item, path, %i[belongs_to has_many before_save])
            fail_at(item, path, "relationship/hook options are unsupported") unless flags.empty?
            item.name == :before_save ? hooks << field : relationships[item.name.to_s] << field
            true
          else
            false
          end
        end
        hook_bodies = hooks.map do |name|
          method = methods.delete(name)
          fail_at(node, path, "missing hook method #{name}") unless method
          method.body&.body || []
        end
        fail_at(node, path, "only named before_save methods are supported") unless methods.empty?
        columns = declarations.map do |column|
          field, options = declaration(column, path, %i[integer string boolean])
          {"name" => field, "type" => column.name.to_s}.merge(options)
        end
        {"name" => name, "model_name" => node.name.to_s, "columns" => columns, "relationships" => relationships, "hooks" => hook_bodies}
      end

      def self.declaration(node, path, allowed)
        unless node.is_a?(Prism::CallNode) && !node.receiver && !node.block && allowed.include?(node.name)
          fail_at(node, path, "expected #{allowed.join(' or ')} declaration")
        end
        arguments = node.arguments&.arguments || []
        name = arguments.shift
        fail_at(node, path, "expected one literal symbol name") unless name.is_a?(Prism::SymbolNode)
        options = arguments.empty? ? {} : flags(arguments.shift, path)
        fail_at(node, path, "unexpected declaration arguments") unless arguments.empty?
        [name.unescaped, options]
      end

      def self.flags(node, path)
        fail_at(node, path, "expected literal keyword flags") unless node.is_a?(Prism::KeywordHashNode)
        node.elements.to_h do |pair|
          unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode) &&
              %w[primary_key unique].include?(pair.key.unescaped) &&
              (pair.value.is_a?(Prism::TrueNode) || pair.value.is_a?(Prism::FalseNode))
            fail_at(pair, path, "expected primary_key: or unique: with a literal boolean")
          end
          [pair.key.unescaped, pair.value.is_a?(Prism::TrueNode)]
        end.tap do |result|
          fail_at(node, path, "duplicate keyword flag") unless result.size == node.elements.size
        end
      end

      def self.fail_at(node, path, message)
        line = node&.location&.start_line || 1
        raise ArgumentError, "#{path}:#{line}: #{message}"
      end
      private_class_method :model_name, :table, :declaration, :flags, :fail_at
    end
  end
end
