module RustyRuby
  module SeaORM
    # The initial callback language is deliberately synchronous and field-only.
    class Hooks
      def initialize(table)
        @table = table
      end

      def source
        @table.hooks.flatten.map do |node|
          unless node.is_a?(Prism::CallNode) && node.receiver.is_a?(Prism::SelfNode) && node.name.to_s.end_with?("=")
            reject(node)
          end
          field = node.name.to_s.delete_suffix("=")
          column = @table.fields.find { |item| item.name == field }
          reject(node) unless column && node.arguments&.arguments&.one?
          type, expression = expression(node.arguments.arguments.first)
          reject(node) unless type == column.type
          "self.set_#{field}(#{expression});"
        end.join("\n")
      end

      def expression(node)
        return ["string", node.unescaped.inspect + ".to_owned()"] if node.is_a?(Prism::StringNode)
        return ["integer", node.value.to_s] if node.is_a?(Prism::IntegerNode)
        return ["boolean", node.is_a?(Prism::TrueNode).to_s] if node.is_a?(Prism::TrueNode) || node.is_a?(Prism::FalseNode)
        if node.is_a?(Prism::CallNode) && node.name == :+ && node.arguments&.arguments&.one? && !node.block
          left_type, left = expression(node.receiver)
          right_type, right = expression(node.arguments.arguments.first)
          reject(node) unless left_type == right_type && %w[integer string].include?(left_type)
          return [left_type, left_type == "string" ? "(#{left}) + &(#{right})" : "(#{left}) + (#{right})"]
        end
        reject(node) unless node.is_a?(Prism::CallNode) && !node.block && !node.arguments
        if !node.receiver || node.receiver.is_a?(Prism::SelfNode)
          column = @table.columns.find { |item| item.name == node.name.to_s }
          reject(node) unless column
          return [column.type, "self.model.#{column.name}.clone()"]
        end
        type, value = expression(node.receiver)
        rust = {strip: "trim().to_owned()", downcase: "to_lowercase()", upcase: "to_uppercase()"}[node.name]
        reject(node) unless type == "string" && rust
        ["string", "(#{value}).#{rust}"]
      end

      def reject(node)
        raise ArgumentError, "before_save line #{node.location.start_line}: only field assignments and synchronous literals, addition, strip/downcase/upcase are supported"
      end
    end
  end
end
