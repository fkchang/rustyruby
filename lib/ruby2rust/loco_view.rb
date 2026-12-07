require_relative "program"

module Ruby2Rust
  module LocoView
    def self.compile(path, class_name)
      source = File.read(path, encoding: "UTF-8")
      parsed = Prism.parse(source, filepath: path)
      if (error = parsed.errors.first)
        raise Unsupported, "#{path}:#{error.location.start_line}: #{error.message}"
      end

      statements = parsed.value.statements&.body || []
      statements = statements.drop(1) if requires_phlex?(statements.first)
      klass = statements.first
      unless statements.one? && klass.is_a?(Prism::ClassNode) &&
          klass.constant_path.is_a?(Prism::ConstantReadNode) && klass.constant_path.name.to_s == class_name &&
          klass.superclass&.slice == "Phlex::HTML"
        line = (statements[1] || klass || parsed.value).location.start_line
        raise Unsupported, "#{path}:#{line}: expected class #{class_name} < Phlex::HTML"
      end
      PhlexProgram.new(path, source.lines).compile_loco_component(klass, "render_post_page").source
    end

    def self.requires_phlex?(node)
      return false unless node.is_a?(Prism::CallNode) && node.name == :require && !node.receiver && !node.block
      args = node.arguments&.arguments
      args&.one? && args.first.is_a?(Prism::StringNode) && args.first.unescaped == "phlex"
    end
    private_class_method :requires_phlex?
  end
end
