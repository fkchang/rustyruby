# frozen_string_literal: true

require_relative "../../../lib/rustyruby/commands"
require_relative "../../../lib/rustyruby/application"
require_relative "analysis"

module EscapeStudy
  # Experimental subclass only. The CLI and installed compiler never load it.
  class Compiler < RustyRuby::Application
    attr_reader :decisions

    def initialize(path, interprocedural: true)
      super(path)
      @analysis = Analysis.new(@methods, interprocedural: interprocedural)
      @decisions = []
    end

    # Keep the original prototype decisions separate from the shipping pass.
    def plan_local_storage(_root)
    end

    def compile_app_helper(method, *args, **kwargs)
      previous = @scope, @tail
      @scope = @analysis.scope(method)
      @tail = method.body.body.last if @scope
      super
    ensure
      @scope, @tail = previous
    end

    def decision(node, action)
      @decisions << [location_for(node).last, action]
    end

    def owned(node, env)
      if node.equal?(@tail) && @scope&.move_at_return?(node) && env[node.name] == :string
        decision(node, "move final String")
        return expr(node, env)
      end
      super
    end

    def local_assignment(node, env)
      return super unless @scope && !env.key?(node.name)
      if @shared_candidates[node]&.include?(node.name) && @scope.unique_array?(node) && fresh_array?(node.value, env)
        decision(node, "unique array")
        @shared_candidates[node] = Set.new
      end
      return super unless @scope.borrow_alias?(node)
      type, value = borrowing(node.value, env)
      return super unless type == :string
      decision(node, "borrow read-only alias")
      env[node.name] = [:ref, :string]
      "let #{var(node.name)}: &str = #{value};"
    end

    def fresh_array?(value, env)
      return true if value.is_a?(Prism::ArrayNode)
      return false unless value.is_a?(Prism::CallNode) && value.name == :split && value.receiver
      borrowing(value.receiver, env).first == :string
    end

    def string_split(call, env)
      return super unless @scope&.split_borrowed?(call)
      mode = split_mode(call)
      text = source_text(call.receiver, env) if mode
      return super unless text
      decision(call, "borrow split fields")
      iterator = mode == :words ? WORDS : "text.split(#{rust_string(mode)})"
      [:slices, <<~RUST.strip]
        {
          let text: &str = #{text};
          if text.is_empty() { Vec::new() } else { #{iterator}.collect::<Vec<&str>>() }
        }
      RUST
    end

    WORDS = %q{text.split(|c: char| matches!(c, '\x09'..='\x0d' | ' ')).filter(|word| !word.is_empty())}

    def split_mode(call)
      return if call.block
      separator, limit = args(call)
      return :words if args(call).empty?
      return unless separator.is_a?(Prism::StringNode)
      return :words if separator.unescaped == " " && !limit
      return if ["", " "].include?(separator.unescaped)
      separator.unescaped if args(call).size == 2 && limit.is_a?(Prism::IntegerNode) && limit.value == -1
    end

    def source_text(node, env)
      chomp = node.is_a?(Prism::CallNode) && node.name == :chomp && !node.block && !node.arguments && !node.safe_navigation?
      local = chomp ? node.receiver : node
      return unless @scope.borrowed_source?(local)
      type, text = borrowing(local, env)
      return unless type == :string
      return text unless chomp
      %Q{{ let s: &str = #{text}; s.strip_suffix("\\r\\n").or_else(|| s.strip_suffix('\\n')).or_else(|| s.strip_suffix('\\r')).unwrap_or(s) }}
    end

    def data_statement(node, env)
      return super unless node.is_a?(Prism::CallNode) && node.name == :each && node.receiver && node.block
      type, values = expr(node.receiver, env)
      return super unless type == :slices
      names, body = block_parts(node, 1)
      inner = env.merge(names.first => [:ref, :string])
      code = result_iteration(node, env, inner) { iteration_body(body, inner) }
      "for &#{var(names.first)} in (#{values}).iter() { #{code} }"
    end

    def call_expr(call, env)
      type = env[call.receiver.name] if call.receiver.is_a?(Prism::LocalVariableReadNode)
      return field_read(call, env) if type == :slices && call.name == :fetch
      return tally(call) if type == :slices && call.name == :tally
      return count_lookup(call, env) if type == :counts && call.name == :fetch
      super
    end

    def field_read(call, env)
      field = checked_array_fetch(call, var(call.receiver.name), array_read_index(call, env))
      [[:ref, :string], "*(#{field})"]
    end

    def tally(call)
      decision(call, "local tally with borrowed keys")
      increment = checked_runtime_value(call, "count.checked_add(1)", "tally count outside i64 range")
      [:counts, <<~RUST.strip]
        {
          let mut counts = std::collections::HashMap::new();
          for &word in #{var(call.receiver.name)}.iter() {
              let count = counts.entry(word).or_insert(0_i64);
              *count = #{increment};
          }
          counts
        }
      RUST
    end

    def count_lookup(call, env)
      key = args(call).first
      type, value = borrowing(key, env)
      type_mismatch(key, :string, type, context: "hash key") unless type == :string
      get = "#{var(call.receiver.name)}.get(r2r_key).copied()"
      [:int, "{ let r2r_key: &str = #{value}; #{checked_runtime_value(call, get, 'key not found')} }"]
    end
  end
end
