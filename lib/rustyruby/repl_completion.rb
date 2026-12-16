require_relative "receiver_methods"

module RustyRuby
  class ReplCompletion
    COMMANDS = %w[\\rust \\reset \\quit \\exit].freeze
    GLOBALS = %w[Hash Set Result File Dir Time ENV IOError puts warn print p pp format _].freeze

    def initialize(source = "", types: {}, classes: {}, result_name: nil)
      @types = types.transform_keys(&:to_s)
      @types["_"] = types[result_name] if result_name
      @classes = classes
      statements = Prism.parse(source).value.statements&.body || []
      names = statements.filter_map do |node|
        case node
        when Prism::LocalVariableWriteNode, Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode then node.name.to_s
        when Prism::DefNode then node.name.to_s unless node.receiver
        when Prism::ClassNode then node.constant_path.name.to_s
        end
      end
      statements.grep(Prism::MultiWriteNode).each do |assignment|
        AppDestructuring.local_targets(assignment).each { |target| names << target.name.to_s unless target.name == :_ }
      end
      names.reject! { |name| @types[name].is_a?(Array) && @types[name].first == :moved }
      @names = (GLOBALS + names.reject { |name| name.start_with?(ReplSubmission::PREFIX) }).uniq.sort
    end

    def candidates(target, preceding = "")
      if preceding.strip.empty? && target.start_with?("\\")
        return COMMANDS.select { |name| name.start_with?(target) }.sort
      end
      token = Prism.lex(preceding + target).value.reverse.find { |entry| entry.first.type != :EOF }&.first
      return [] unless token && %i[IDENTIFIER CONSTANT DOT].include?(token.type)
      if (match = target.match(/\A([[:alpha:]_][[:alnum:]_]*)(\.|&\.)([[:alnum:]_]*[?!]?)\z/))
        return [] if preceding.match?(/[.:]\s*\z/)
        receiver, operator, prefix = match.captures
        methods = operator == '&.' ? safe_receiver_candidates(receiver, prefix) : receiver_candidates(receiver, prefix)
        return methods.map { |name| "#{receiver}#{operator}#{name}" }
      end
      if (match = preceding.match(/(?:\A|[^[:alnum:]_.:])([[:alpha:]_][[:alnum:]_]*)&\.\z/))
        return safe_receiver_candidates(match[1], target) if target.match?(/\A[[:alnum:]_]*[?!]?\z/)
      end
      if (match = preceding.match(/(?:\A|[^[:alnum:]_.:])([[:alpha:]_][[:alnum:]_]*)\.\z/))
        return receiver_candidates(match[1], target) if target.match?(/\A[[:alnum:]_]*[?!]?\z/)
      end
      return [] unless target.match?(/\A[[:alpha:]_][[:alnum:]_]*[?!]?\z/)
      return [] if preceding.match?(/[.:]\s*\z/)

      @names.select { |name| name.start_with?(target) }
    end

    private

    def safe_receiver_candidates(receiver, prefix)
      type = @types[receiver]
      return [] unless type
      type = type[1] if type.is_a?(Array) && type.first == :owned
      type = type.last while type.is_a?(Array) && %i[ref shared].include?(type.first)
      return [] unless type.is_a?(Array) && type.first == :option
      ReceiverMethods.for(type.last, @classes).select { |name| name.start_with?(prefix) }.uniq.sort
    end

    def receiver_candidates(receiver, prefix)
      return [] if receiver.start_with?(ReplSubmission::PREFIX)
      methods = if @types.key?(receiver)
        ReceiverMethods.for(@types[receiver], @classes)
      elsif receiver == "Set"
        %w[new]
      elsif receiver == "Hash"
        %w[new of]
      elsif receiver == "Result"
        %w[of]
      elsif receiver == "File"
        %w[exist? join read read_result readlines write]
      elsif receiver == "Dir"
        %w[glob]
      elsif receiver == "Time"
        %w[now at]
      elsif receiver == "ENV"
        %w[fetch]
      elsif @classes.key?(receiver.to_sym)
        %w[new]
      else
        []
      end
      methods.select { |name| name.start_with?(prefix) }.uniq.sort
    end
  end
end
