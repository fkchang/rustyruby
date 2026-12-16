require_relative "application"
require_relative "repl_submission"
require_relative "repl_completion"
require_relative "repl_diagnostic"

module RustyRuby
  # Re-analysis is allowed; re-execution of committed statements is not.
  class ReplCompiler
    Cell = Struct.new(:source, :body, :items, :rust, :result_name, :local_types, :class_members, :origins, :live_owned, keyword_init: true)
    ALLOWED = %i[program_node statements_node local_variable_write_node local_variable_read_node
      local_variable_operator_write_node local_variable_or_write_node local_variable_and_write_node
      index_and_write_node index_or_write_node integer_node float_node string_node interpolated_string_node
      embedded_statements_node true_node false_node def_node parameters_node required_parameter_node
      optional_parameter_node required_keyword_parameter_node optional_keyword_parameter_node keyword_hash_node
      call_node arguments_node parentheses_node if_node unless_node else_node return_node while_node constant_write_node
      until_node next_node break_node case_node when_node and_node or_node class_node constant_read_node instance_variable_write_node
      instance_variable_read_node instance_variable_operator_write_node instance_variable_or_write_node
      instance_variable_and_write_node call_and_write_node call_or_write_node call_operator_write_node
      symbol_node self_node nil_node array_node hash_node assoc_node multi_write_node splat_node
      hash_pattern_node match_predicate_node implicit_node assoc_splat_node capture_pattern_node
      alternation_pattern_node no_keywords_parameter_node implicit_rest_node pinned_variable_node
      block_node block_argument_node block_parameters_node multi_target_node index_operator_write_node range_node case_match_node in_node array_pattern_node local_variable_target_node].freeze
    MAIN = "\nfn main() {\n"

    attr_reader :last_rust, :completion

    def initialize(path)
      @path = path
      @source = ""
      @origins = []
      @live_owned = []
      @body = ""
      @items = []
      @last_rust = ""
      @result_name = nil
      @sequence = 0
      @completion = ReplCompletion.new
    end

    def incomplete?(input)
      errors = Prism.parse(@source + input).errors
      !errors.empty? && errors.all? do |error|
        error.message.match?(/end-of-input|expected .* to close|expected a block beginning|unterminated/) ||
          (error.type == :case_missing_conditions && errors.any? { |item| item.type == :case_term }) ||
          (error.type == :array_expression && input.rstrip.end_with?(",", "["))
      end
    end

    def prepare(input)
      submission = ReplSubmission.new(@source, @result_name, @sequence + 1, origins: @origins)
      source, result_name, origins = submission.prepare(input)
      return Cell.new(source: @source, body: @body, items: @items, rust: "", result_name: @result_name, origins: @origins) unless result_name
      parsed = Prism.parse(source)
      unless parsed.errors.empty?
        error = parsed.errors.first
        raise Unsupported.new(error.message, path: "session", line: error.location.start_line, offset: error.location.start_offset, kind: :syntax)
      end
      classes = class_names(parsed.value)
      validate(parsed.value, classes: classes)
      File.write(@path, source)
      compiled = Application.new(@path, persistent_locals: true, inspect_local: result_name).compile
      raise Unsupported, "random operations require Cargo dependencies and are unavailable in the REPL" if compiled.dependencies.key?('rand')
      raise Unsupported, "REPL imports and native dependencies are not supported yet" unless compiled.dependencies.empty?
      _, body = compiled.source.split(MAIN, 2)
      raise Unsupported, "unexpected compiler output; refusing to replay the session" unless body&.end_with?("\n}\n")
      body = body.delete_suffix("\n}\n")
      unless @body.empty? || body == @body || body.start_with?(@body + "\n")
        raise Unsupported, "this input changes earlier generated statements; use \\reset rather than replaying their effects"
      end
      items = compiled.definitions
      unless (@items - items).empty?
        raise Unsupported, "this input changes an existing compiled definition; use \\reset rather than invalidating live instances"
      end
      delta = body.delete_prefix(@body).strip
      rust = [*(items - @items), delta].reject(&:empty?).join("\n")
      rust += "\nprintln!(\"=> {}\", #{compiled.inspection});"
      rust += "\nlet v_#{@result_name} = ();" if @result_name
      (@live_owned - compiled.live_owned).each { |name| rust += "\nlet #{name} = ();" }
      Cell.new(source: source, body: body, items: items, rust: rust, result_name: result_name,
               local_types: compiled.local_types, class_members: compiled.class_members, origins: origins, live_owned: compiled.live_owned)
    rescue Unsupported => error
      raise Unsupported.new(ReplDiagnostic.render(error, submission&.mapped_source, @path, @sequence + 1), kind: error.kind, rendered: true)
    end

    def commit(cell)
      @sequence += 1 if cell.result_name != @result_name
      @result_name = cell.result_name
      @origins = cell.origins
      @live_owned = cell.live_owned if cell.live_owned
      @source, @body, @items, @last_rust = cell.source, cell.body, cell.items, cell.rust
      @completion = ReplCompletion.new(@source, types: cell.local_types, classes: cell.class_members, result_name: @result_name) if cell.local_types
    end

    def runtime_diagnostic(error, cell)
      message = "Runtime error: #{error.message}"
      origin = cell&.origins&.[](error.offset) if error.offset
      return message unless origin
      message = "session:#{origin.line} (submission #{origin.submission}): #{message}\n  #{origin.line} | #{origin.text}"
      message += "\n  Triggered while evaluating submission #{@sequence + 1}." if origin.submission != @sequence + 1
      message
    end

    private

    def class_names(program)
      names = []
      program.statements.body.grep(Prism::ConstantWriteNode).each do |node|
        if names.include?(node.name)
          raise Unsupported, "session:#{node.location.start_line}: duplicate record #{node.name}; use \\reset"
        end
        names << node.name
      end
      program.statements.body.grep(Prism::ClassNode).each do |node|
        name = node.constant_path
        unless name.is_a?(Prism::ConstantReadNode)
          raise Unsupported, "session:#{node.location.start_line}: REPL classes require a simple name"
        end
        if names.include?(name.name)
          raise Unsupported, "session:#{node.location.start_line}: class reopening/redefinition is not supported for #{name.name}; use \\reset"
        end
        raise Unsupported, "redefining built-in #{name.name} is not supported" if ([:Hash, :Set, :File, :Dir] + AppResults::RESULT_CONSTANTS + AppHashTypes::HASH_SCALARS.keys).include?(name.name)
        names << name.name
      end
      names
    end

    def validate(node, classes:)
      if node.is_a?(Prism::RegularExpressionNode) || node.is_a?(Prism::InterpolatedRegularExpressionNode) || node.is_a?(Prism::MatchWriteNode)
        raise Unsupported, "session:#{node.location.start_line}: regular expression operations require Cargo dependencies and are unavailable in the REPL"
      end
      unless ALLOWED.include?(node.type)
        raise Unsupported, "session:#{node.location.start_line}: #{node.type.to_s.delete_suffix("_node").tr("_", " ")} syntax is not supported in the REPL"
      end
      if node.is_a?(Prism::ClassNode) && node.superclass
        raise Unsupported, "session:#{node.location.start_line}: class inheritance is not supported in the REPL"
      end
      if node.is_a?(Prism::ConstantReadNode) && !([:Hash, :Set, :File, :Dir, :Time, :ENV, :Struct, :Data, :Random] + AppResults::RESULT_CONSTANTS + AppHashTypes::HASH_SCALARS.keys).include?(node.name) && !classes.include?(node.name)
        raise Unsupported, "session:#{node.location.start_line}: constant #{node.name} is not a class defined in this REPL"
      end
      if node.is_a?(Prism::CallNode) && %i[require require_relative rust_import exit abort].include?(node.name)
        raise Unsupported, "session:#{node.location.start_line}: #{node.name} is not supported in the REPL prototype"
      end
      if node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == :gets
        raise Unsupported, "session:#{node.location.start_line}: bare gets is unavailable in the REPL because stdin carries the Evcxr protocol"
      end
      if node.is_a?(Prism::CallNode) && node.name == :new && node.receiver.is_a?(Prism::ConstantReadNode) && node.receiver.name == :Random
        raise Unsupported, "session:#{node.location.start_line}: random operations require Cargo dependencies and are unavailable in the REPL"
      end
      if node.is_a?(Prism::CallNode) && node.block.is_a?(Prism::BlockArgumentNode) && !%i[map filter_map transform_keys transform_values sort_by select filter reject find detect count any? all? none? partition].include?(node.name)
        raise Unsupported, "session:#{node.location.start_line}: &:predicate is supported only for Array and Integer Range operations or Hash transform_keys/transform_values with supported shorthand"
      end
      if node.is_a?(Prism::StringNode) || node.is_a?(Prism::SymbolNode)
        value = node.unescaped.dup.force_encoding(Encoding::UTF_8)
        raise Unsupported, "REPL string values must be valid UTF-8" unless value.valid_encoding?
        if value.match?(/[\u0091\u0092]/)
          raise Unsupported, "Evcxr protocol control characters are not supported in REPL strings"
        end
      end
      node.compact_child_nodes.each { |child| validate(child, classes: classes) }
    end
  end
end
