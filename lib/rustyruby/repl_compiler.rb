require_relative "application"

module RustyRuby
  # Re-analysis is allowed; re-execution of committed statements is not.
  class ReplCompiler
    Cell = Struct.new(:source, :body, :items, :rust, keyword_init: true)
    ALLOWED = %i[program_node statements_node local_variable_write_node local_variable_read_node
      local_variable_operator_write_node integer_node float_node string_node interpolated_string_node
      embedded_statements_node true_node false_node def_node parameters_node required_parameter_node
      call_node arguments_node parentheses_node if_node unless_node else_node return_node while_node
      until_node next_node and_node or_node].freeze
    MAIN = "\nfn main() {\n"

    attr_reader :last_rust

    def initialize(path)
      @path = path
      @source = ""
      @body = ""
      @items = ""
      @last_rust = ""
    end

    def incomplete?(input)
      errors = Prism.parse(@source + input).errors
      !errors.empty? && errors.all? { |error| error.message.match?(/end-of-input|expected an `end`|unterminated/) }
    end

    def prepare(input)
      source = @source + input + "\n"
      parsed = Prism.parse(source)
      unless parsed.errors.empty?
        error = parsed.errors.first
        raise Unsupported, "session:#{error.location.start_line}: #{error.message}"
      end
      validate(parsed.value)
      File.write(@path, source)
      compiled = Application.new(@path).compile
      raise Unsupported, "REPL imports and native dependencies are not supported yet" unless compiled.dependencies.empty?
      items, body = compiled.source.split(MAIN, 2)
      raise Unsupported, "unexpected compiler output; refusing to replay the session" unless body&.end_with?("\n}\n")
      body = body.delete_suffix("\n}\n")
      unless @body.empty? || body == @body || body.start_with?(@body + "\n")
        raise Unsupported, "this input changes earlier generated statements; use :reset rather than replaying their effects"
      end
      items = items.lines.reject { |line| line.start_with?("#![") }.join.strip
      delta = body.delete_prefix(@body).strip
      rust = [items == @items ? nil : items, delta].compact.reject(&:empty?).join("\n")
      Cell.new(source: source, body: body, items: items, rust: rust)
    rescue Unsupported => error
      raise Unsupported, error.message.gsub("#{@path}:", "session:")
    end

    def commit(cell)
      @source, @body, @items, @last_rust = cell.source, cell.body, cell.items, cell.rust
    end

    private

    def validate(node)
      unless ALLOWED.include?(node.type)
        raise Unsupported, "session:#{node.location.start_line}: #{node.type} is outside the scalar REPL prototype"
      end
      if node.is_a?(Prism::CallNode) && %i[require require_relative rust_import exit abort].include?(node.name)
        raise Unsupported, "session:#{node.location.start_line}: #{node.name} is not supported in the REPL prototype"
      end
      if node.is_a?(Prism::StringNode) && node.unescaped.match?(/[\u0091\u0092]/)
        raise Unsupported, "Evcxr protocol control characters are not supported in REPL strings"
      end
      node.compact_child_nodes.each { |child| validate(child) }
    end
  end
end
