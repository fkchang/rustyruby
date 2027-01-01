require "set"
require_relative "app_rules"
require_relative "app_contracts"
require_relative "app_helper_blocks"
require_relative "app_short_circuit"
require_relative "app_objects"
require_relative "app_records"
require_relative "app_libraries"
require_relative "app_calendar"
require_relative "app_safe_navigation"
require_relative "app_hashes"
require_relative "app_sets"
require_relative "test_program"
require_relative "packages"
require_relative "app_native"
require_relative "app_collection_hints"
require_relative "app_data"
require_relative "app_processes"
require_relative "app_views"
require_relative "conversions"
require_relative "app_print"
require_relative "app_diagnostics"
require_relative "repair"
require_relative "app_runtime_diagnostics"
require_relative "app_owned_values"
require_relative "app_local_ownership"
require_relative "app_results"
require_relative "app_patterns"
require_relative "app_destructuring"
require_relative "app_inspection"
require_relative "app_strings"
require_relative "catalog"
require_relative "app_regex"
require_relative "app_iteration"
require_relative "app_enumerators"
require_relative "app_pipelines"
require_relative "app_aggregation"
require_relative "app_numeric"
require_relative "app_random"
require_relative "app_ranges"
require_relative "app_accumulators"

module RustyRuby
  # A compilation unit shares types, declarations and source locations across
  # the Ruby entry point, its ordinary methods, and its rendering components.
  class Application
    include TestProgram
    include AppLibraries
    include AppCalendar
    include AppSafeNavigation
    include AppObjects
    include AppRecords
    include AppOwnedValues
    include AppLocalOwnership
    include AppResults
    include AppPatterns
    include AppDestructuring
    include AppInspection
    include AppStrings
    include AppRegex
    include AppIteration
    include AppEnumerators
    include AppPipelines
    include AppAggregation
    include AppNumeric
    include AppRandom
    include AppRanges
    include AppAccumulators
    include AppRuntimeDiagnostics
    include AppDiagnostics
    include AppHashes
    include AppSets
    include AppRules
    include AppContracts
    include AppHelperBlocks
    include AppShortCircuit
    include AppNative
    include AppProcesses
    include AppCollectionHints
    include AppData
    include AppViews
    include AppPrint

    # Keep the source for each generated line until Prism has parsed the
    # complete replacement, including any do/end spanning several lines.
    class StatementEmitter
      attr_reader :lines, :origins

      def initialize(application, env, call)
        @application = application
        @lines = []
        @origins = []
        @env = env
        @call = call
      end

      def call(origin, source)
        @application.send(:rewrite_origin, origin, @call)
        unless source.is_a?(String) && !source.strip.empty? && !source.include?("\n") && !source.include?("\r")
          reject(origin, "statement rewrite must emit one nonempty Ruby source line at a time")
        end
        @origins << @application.send(:location_for, origin)
        @lines << source
        self
      end

      def reject(origin, message)
        @application.send(:reject, @application.send(:rewrite_origin, origin, @call), message)
      end

      def fresh_name(prefix)
        @application.send(:fresh_identifier, prefix, @env, constant: false)
      end

      def fresh_constant(prefix)
        @application.send(:fresh_identifier, prefix, @env, constant: true)
      end
    end

    def initialize(path, conversions: Conversions.new, tests: false, max_allocs: nil, persistent_locals: false, inspect_local: nil)
      @path = path
      @persistent_locals = persistent_locals
      @inspect_local = inspect_local
      @objects = {}
      @collection_writes = {}.compare_by_identity
      @expr_cache = {}.compare_by_identity
      @owned_binding_sequence = 0
      @mixins = {}
      @tests = tests
      @max_allocs = max_allocs
      @test_definitions = []
      @conversions = conversions || Conversions.new
      @features = Set.new
      @loaded = Set.new
      @locations = {}.compare_by_identity
      @source_origins = {}.compare_by_identity
      @rewrite_stack = []
      @local_storage = {}.compare_by_identity
      @shared_candidates = {}.compare_by_identity
      @top_level_aliases = Set.new
      @reserved_locals = Set.new
      @reserved_constants = Set.new
      @methods = {}
      @contracts = {}.compare_by_identity
      @components = {}
      @records = {}
      @record_constructions = Hash.new { |calls, name| calls[name] = [] }
      @record_nil_fields = RecordNilFields.new
      @deferred_code = []
      @record_inspectors = Set.new
      @final_rejections = Set.new.compare_by_identity
      @record_field_reads = Set.new.compare_by_identity
      @compared_records = Set.new
      @hashed_records = Set.new
      @functions = {}
      @views = {}
      @runtime = {}
      @origins = []
      @native_imports = {}
      @native_capabilities = Set[:application]
      @dependencies = {}
    end

    def compile(method_map: nil, sources: nil, effects: nil)
      @effects = effects
      @sources = sources
      @method_map = method_map
      main = []
      declarations = []
      env = {}
      @top_assignments = {}
      load_file(@path) do |node|
        @top_assignments[node.name] = node if node.is_a?(Prism::LocalVariableWriteNode) || logical_local?(node)
        if node.is_a?(Prism::MultiWriteNode)
          AppDestructuring.local_targets(node).each { |target| @top_assignments[target.name] = target }
        end
        entry = @conversions.entry_point
        if entry && node.is_a?(Prism::CallNode) && !node.receiver && entry.methods.include?(node.name)
          declarations << node
          next
        end
        case node
        when Prism::CallNode
          if @tests && !node.receiver && node.name == :describe
            @test_definitions << [:spec, node]
          else
            main << top_level_statement(node, env)
          end
        when Prism::DefNode
          reject(node, "expected a unique top-level method") if node.receiver || @methods.key?(node.name)
          @methods[node.name] = node
        when Prism::ConstantWriteNode then declare_record(node)
        when Prism::ModuleNode
          declare_object(node, mixin: true)
        when Prism::ClassNode
          if !node.superclass
            declare_object(node)
            next
          elsif @tests && node.superclass.slice == "Minitest::Test"
            @test_definitions << [:class, node]
            next
          end
          name = node.constant_path
          unless name.is_a?(Prism::ConstantReadNode) && node.superclass&.slice == "Phlex::HTML"
            reject(node, "expected a Phlex::HTML subclass")
          end
          reject(node, "duplicate class #{name.name}") if @components.key?(name.name) || @records.key?(name.name) || @native_imports.key?(name.name)
          @components[name.name] = node
        else main << statement(node, env)
        end
      end
      entry = @conversions.entry_point
      if entry
        raise Unsupported, "#{@path}:1: expected #{entry.methods.join(' or ')} declaration" if declarations.empty?
        entry.dependencies.each do |name, requirement|
          reject(declarations.first, "conflicting dependency #{name}") if @dependencies.key?(name) && @dependencies[name] != requirement
          @dependencies[name] = requirement
        end
        items, startup = entry.lower.call(declarations, self)
        main << startup
      end
      if @tests
        raise Unsupported, "#{@path}: native tests require declarations at top level" if main.any? { |code| !code.empty? }
        test_items = compile_tests
      end
      map_definitions if method_map
      compile_unused_contracts
      settle_always_nil_fields
      records = @records.filter_map do |name, record|
        next if @persistent_locals && !record[:types]
        reject(record[:node], "cannot infer fields for #{name} without a constructor call") unless record[:types]
        fields = record[:fields].zip(record[:types]).map { |f, t| "f_#{f}: #{rust_type(t)}" }
        "#{record_derives(record)}\nstruct R_#{name} { #{fields.join(', ')} }#{struct_equality(name, record)}"
      end
      if @native_lifecycle
        main = [@native_lifecycle.call(main.join("\n"))]
      end
      @runtime[:html_text] = PhlexProgram::HTML_TEXT unless @views.empty?
      if @persistent_locals
        env.each do |name, type|
          label = name == @inspect_local ? "result" : name
          if type.is_a?(Array) && type.flatten.include?(nil)
            reject(@top_assignments.fetch(name), "Cannot infer collection #{label}'s element/key/value type; create and populate it in one submission.
For an empty hash, declare types with Hash.of(KeyType, ValueType).new.", kind: :type_mismatch)
          end
        end
      end
      if @inspect_local
        inspect_type, inspect_code = local_value(@inspect_local, env, @top_assignments.fetch(@inspect_local))
        inspection = inspect_value(inspect_type, "&#{inspect_code}")
      end
      live_owned = env.filter_map do |name, type|
        next if name.to_s.start_with?("__r2r_repl_result_") && name != @inspect_local
        type[2] if type.is_a?(Array) && type.first == :owned
      end.uniq
      main = main.map { |code| resolve_deferred(code) }
      inspection = resolve_deferred(inspection) if inspection
      definitions = inspectors = nil
      # Formatting a record can compile another record's inspect method, so
      # repeat until the functions to emit stop growing.
      loop do
        known = @functions.size
        definitions = [*Array(items), *Array(test_items), *object_items, *records, *@runtime.values, *@functions.values, *@views.values].map { |item| resolve_deferred(item) }
        inspectors = record_inspector_items
        break if @functions.size == known
      end
      if @effects && @tests
        simple = @objects.empty? && @records.empty? && @views.empty? && !entry && inspectors.empty?
        @effects.layout(@functions.keys, @runtime.size, simple)
      end
      definitions.concat(inspectors)
      sources = ["#![forbid(unsafe_code)]", "#![allow(non_snake_case, non_camel_case_types, unused_variables, unused_parens, unused_mut)]",
                 *definitions, "fn main() {\n#{main.join("\n")}\n}"]
      class_members = @objects.transform_values do |klass|
        writers = klass[:writers].map { |field| "#{field}=" }
        (klass[:methods].keys.map(&:to_s) + klass[:readers] + writers).uniq - ["initialize"]
      end
      @records.each { |name, record| class_members[name] = (record[:fields] + record[:methods].keys - [:initialize]).map(&:to_s) }
      result(sources.join("\n\n"), definitions: definitions, inspection: inspection,
             local_types: env.dup, class_members: class_members, live_owned: live_owned)
    end

    # Compile the handler with the same Ruby expression compiler as an ordinary
    # program. Rust arguments bind positionally, and Ruby may ignore trailing ones.
    def typed_callback(call, arguments:, returns:)
      previous_result_boundary = @declared_result
      @declared_result = returns.is_a?(Array) && returns.first == :result ? returns : nil
      block = call.block
      reject(call, "expected a handler block") unless block.is_a?(Prism::BlockNode) && block.body.is_a?(Prism::StatementsNode)
      params = block.parameters
      if params
        reject(block, "expected simple positional handler parameters") unless params.is_a?(Prism::BlockParametersNode) && params.locals.empty?
        list = params.parameters
        reject(block, "expected simple positional handler parameters") if list &&
          (list.requireds != list.compact_child_nodes || !list.requireds.all? { |p| p.is_a?(Prism::RequiredParameterNode) })
      end
      names = list&.requireds.to_a.map(&:name)
      reject(block, "handler has more parameters than extracted values") if names.size > arguments.size
      env = names.zip(arguments).to_h
      signature = arguments.each_with_index.map { |type, i| "#{names[i] ? 'mut ' + var(names[i]) : '_'}: #{rust_type(type)}" }
      statements = block.body.body
      body = statements[0...-1].map { |node| statement(node, env) }
      type, value = owned(statements.last, env)
      reject(statements.last, "handler must return #{returns}") unless type == returns
      body << mark(statements.last, value)
      mark(call, "|#{signature.join(', ')}| {\n#{app_indent(body.join("\n"))}\n}")
    ensure
      @declared_result = previous_result_boundary
    end

    def declaration_error(node, message) = reject(node, message)

    # Trusted compiler extensions may add crates while lowering declarations.
    def declaration_dependency(node, name, version, features: nil)
      reject(node, 'invalid crate name') unless name.is_a?(String) && name.match?(/\A[a-zA-Z_][a-zA-Z_0-9-]*\z/)
      requirement = Conversions.requirement(version, features: features)
      reject(node, "conflicting dependency #{name}") if @dependencies.key?(name) && @dependencies[name] != requirement
      @dependencies[name] = requirement
    end

    private

    def map_definitions
      @methods.each { |name, node| map_definition(name, node) }
      [@objects, @records].each do |registry|
        registry.each do |owner, info|
          info.fetch(:methods).each { |name, node| map_definition([owner, name], node) }
        end
      end
    end

    def map_definition(key, node)
      @method_map.define(key, location_for(node))
      @effects&.describe(key, node)
      if (contract = @contracts[node])
        @method_map.signature(key, contract.inputs.map { |type| type_name(type) }, type_name(contract.result))
      end
    end

    def load_file(path, cause = nil, &consume)
      real = @sources ? @sources.realpath(path) : File.realpath(path)
      return unless @loaded.add?(real)
      parsed = (@sources || Prism).parse_file(path)
      error = parsed.errors.first
      raise Unsupported.new(error.message, path: path, line: error.location.start_line, kind: :syntax) if error
      locate = lambda do |node|
        @locations[node] = path
        node.compact_child_nodes.each { |child| locate.call(child) }
      end
      locate.call(parsed.value)
      index_collection_writes(parsed.value)
      collect_contracts(parsed)
      reserve_source_names(parsed.value)
      collect_aliases(parsed.value, @top_level_aliases)
      collect_record_uses(parsed.value)
      plan_local_storage(parsed.value.statements) unless cause
      find_top_level_characters(parsed.value.statements) unless cause || @persistent_locals || @tests || @conversions.entry_point
      parsed.value.statements.body.each do |node|
        if node.is_a?(Prism::CallNode) && !node.receiver && %i[require require_relative].include?(node.name)
          arg = args(node).first
          reject(node, "expected a literal require path") unless !node.block && args(node).size == 1 && arg.is_a?(Prism::StringNode)
          if node.name == :require_relative
            file = arg.unescaped
            file += ".rb" if File.extname(file).empty?
            load_file(File.expand_path(file, File.dirname(real)), node, &consume)
          elsif arg.unescaped == "set"
            @features << "set"
          elsif arg.unescaped == "date"
            @features << "date"
          elsif %w[json net/http].include?(arg.unescaped)
            crate = arg.unescaped == "json" ? "serde_json" : "http"
            @dependencies[crate] ||= "1"
            @features << arg.unescaped
          elsif AppProcesses::LIBRARIES.include?(arg.unescaped)
            @features << arg.unescaped
          elsif @tests && %w[minitest/autorun minitest/spec].include?(arg.unescaped)
            next
          elsif arg.unescaped != "phlex"
            @sources&.external!
            package = Packages.resolve(arg.unescaped, @path)
            reject(node, "unsupported library #{arg.unescaped}; no bundled gem declares this rustyruby feature") unless package
            source, binding, @package_root = package
            if binding
              @conversions.load_binding(binding, application_root: @package_root)
              @conversions.native_types.each do |path, surface|
                next unless surface.respond_to?(:implicit_name) && surface.implicit_name
                name = surface.implicit_name
                if (@native_imports.key?(name) && @native_imports[name] != path) || @records.key?(name) || @objects.key?(name) || @components.key?(name) || %i[ARGV STDIN Data Phlex].include?(name)
                  reject(node, "conflicting native alias #{name}")
                end
                @native_imports[name] = path
              end
            end
            load_file(source, node, &consume) if source
          end
        else
          consume.call(node)
        end
      end
    rescue Errno::ENOENT => error
      raise unless cause
      reject(cause, error.message)
    end

    def args(node) = node.arguments&.arguments || []
    def var(name) = "v_#{name}"

    def top_level_statement(node, env)
      return "" if native_import(node)
      statement(node, env)
    end

    def rewrite_origin(node, fallback)
      reject(fallback, "statement rewrite must use a source node") unless
        node.is_a?(Prism::Node) && (@locations.key?(node) || @source_origins.key?(node))
      node
    end

    def location_for(node)
      return @source_origins[node] if @source_origins.key?(node)
      site = node.is_a?(Prism::CallNode) && node.message_loc || node.location
      [@locations.fetch(node, @path), site.start_line]
    end

    # Array aliases may be direct or flow through a tap/then block.
    # Each method gets its own set, including assignments inside its blocks.
    def collect_aliases(node, names)
      names = Set.new if node.is_a?(Prism::DefNode)
      collect_destructure_aliases(node, names) if node.is_a?(Prism::MultiWriteNode)
      if node.is_a?(Prism::CallNode) && (AppEnumerators::ENUMERATOR_WINDOWS.include?(node.name) ||
          (!node.block && %i[each each_with_index map collect to_enum enum_for].include?(node.name))) &&
          (receiver = direct_local_reference(node.receiver))
        names.add(receiver.name)
      end
      if node.is_a?(Prism::LocalVariableWriteNode) || logical_local?(node)
        @shared_candidates[node] = names
        names.add(node.name) if @persistent_locals && names.equal?(@top_level_aliases)
        names.add(node.name) if iteration_call(node.value)&.name == :each_with_index ||
          block_chain_call(node.value) || array_receiver_mutation_call(node.value)
        if (reference = direct_local_reference(node.value) || (inspection_call(node.value) && direct_local_reference(args(inspection_call(node.value)).first)))
          names.add(node.name)
          names.add(reference.name)
        end
      end
      if (mutation = array_mutation_call(node)) && (reference = direct_local_reference(mutation.receiver))
        names.add(reference.name)
      end
      collect_block_argument_aliases(node, names)
      if (chain = block_chain_call(node)) && chain.block.is_a?(Prism::BlockNode)
        names.add(reference.name) if (reference = direct_local_reference(chain.receiver))
        params = chain.block.parameters
        if params.is_a?(Prism::BlockParametersNode)
          params.parameters&.requireds&.each { |param| names.add(param.name) if param.respond_to?(:name) }
        end
        if chain.name != :tap && chain.block.body.is_a?(Prism::StatementsNode)
          tail = chain.block.body.body.last
          tail = tail.body.body.first while tail.is_a?(Prism::ParenthesesNode) && tail.body&.body&.one?
          tail = mutation.receiver while (mutation = array_receiver_mutation_call(tail))
          names.add(reference.name) if (reference = direct_local_reference(tail))
        end
      end
      if node.is_a?(Prism::CallNode) && node.name == :join && (receiver = direct_local_reference(node.receiver))
        names.add(receiver.name) if args(node).any? { |argument| collection_changed?(argument, receiver.name) }
      end
      if node.is_a?(Prism::CallNode) && node.name == :each_with_index && (receiver = direct_local_reference(node.receiver))
        names.add(receiver.name)
      end
      if node.is_a?(Prism::CallNode) && (AGGREGATES.include?(node.name) || AppPipelines::PIPELINE_METHODS.include?(node.name)) &&
          (receiver = direct_local_reference(node.receiver))
        names.add(receiver.name) if node.block || args(node).any? { |argument| collection_changed?(argument, receiver.name) }
      end
      node.compact_child_nodes.each { |child| collect_aliases(child, names) }
    end

    def direct_local_reference(node)
      while node.is_a?(Prism::ParenthesesNode) && node.body&.body&.one?
        node = node.body.body.first
      end
      node if node.is_a?(Prism::LocalVariableReadNode)
    end

    def reserve_source_names(node)
      case node
      when Prism::LocalVariableReadNode, Prism::LocalVariableWriteNode,
           Prism::LocalVariableTargetNode,
           Prism::LocalVariableAndWriteNode, Prism::LocalVariableOrWriteNode,
           Prism::RequiredParameterNode, Prism::OptionalParameterNode,
           Prism::RequiredKeywordParameterNode, Prism::OptionalKeywordParameterNode,
           Prism::RestParameterNode, Prism::KeywordRestParameterNode
        @reserved_locals << node.name if node.respond_to?(:name) && node.name
      when Prism::ConstantReadNode, Prism::ConstantWriteNode
        @reserved_constants << node.name
      end
      node.compact_child_nodes.each { |child| reserve_source_names(child) }
    end

    def fresh_identifier(prefix, env, constant:)
      unless prefix.is_a?(String) || prefix.is_a?(Symbol)
        raise ArgumentError, "fresh identifier prefix must be a String or Symbol"
      end
      prefix = prefix.to_s
      valid = constant ? /\A[A-Z][a-zA-Z0-9_]*\z/ : /\A[a-z_][a-zA-Z0-9_]*\z/
      raise ArgumentError, "invalid fresh identifier prefix #{prefix.inspect}" unless prefix.match?(valid)
      reserved = constant ? @reserved_constants : @reserved_locals
      stem = constant ? "R2r#{prefix}" : "r2r_#{prefix}"
      number = 0
      loop do
        number += 1
        candidate = "#{stem}_#{number}".to_sym
        next if reserved.include?(candidate) || (!constant && env.key?(candidate))
        reserved << candidate
        return candidate.to_s
      end
    end

    def rewrite_statement(node, env)
      rewrite = @conversions.statement_rewrite(node)
      return nil unless rewrite
      reject(node, "recursive statement rewrite #{node.name}") if @rewrite_stack.include?(node.name)
      reject(node, "statement rewrite nesting limit exceeded") if @rewrite_stack.size >= 16

      emitter = StatementEmitter.new(self, env, node)
      @rewrite_stack << node.name
      begin
        outcome = rewrite.call(node, emitter)
        if outcome.nil? || outcome == false
          reject(node, "statement rewrite declined after emitting source") unless emitter.lines.empty?
          return nil
        end
        reject(node, "statement rewrite emitted no source") if emitter.lines.empty?
        source = emitter.lines.join("\n") + "\n"
        parsed = Prism.parse(source, scopes: [env.keys])
        if (error = parsed.errors.first)
          origin = emitter.origins.fetch(error.location.start_line - 1, location_for(node))
          raise Unsupported, "#{origin.first}:#{origin.last}: generated Ruby: #{error.message}"
        end
        reject(node, "statement rewrite emitted no statements") if parsed.value.statements.body.empty?
        locate_generated(parsed.value, emitter.origins)
        reserve_source_names(parsed.value)
        parsed.value.statements.body.map { |part| top_level_statement(part, env) }.join("\n")
      ensure
        @rewrite_stack.pop
      end
    end

    def locate_generated(node, origins)
      @source_origins[node] = origins.fetch(node.location.start_line - 1)
      node.compact_child_nodes.each { |child| locate_generated(child, origins) }
    end

    def block_parts(call, arity)
      block = call.block
      reject(call, "expected a block with #{arity} parameters") unless block.is_a?(Prism::BlockNode)
      params = block.parameters
      if arity.zero? && params.nil?
        reject(block, "expected a block body") unless block.body.is_a?(Prism::StatementsNode)
        return [[], block.body.body]
      end
      decl = params.parameters if params.is_a?(Prism::BlockParametersNode)
      unless decl && params.locals.empty? && decl.requireds.size == arity && decl.requireds == decl.compact_child_nodes &&
          decl.requireds.all? { |p| p.is_a?(Prism::RequiredParameterNode) }
        reject(block, "expected #{arity} simple block parameters")
      end
      reject(block, "expected a block body") unless block.body.is_a?(Prism::StatementsNode)
      [decl.requireds.map(&:name), block.body.body]
    end

    def rust_type(t)
      case t
      when :json then "serde_json::Value"
      when :request then "http::Request<()>"
      when :string then "String"
      when :time then "std::time::SystemTime"
      when :date then "chrono::NaiveDate"
      when :symbol then "R2rSymbol"
      when :float then "f64"
      when :random then "R2rRandom"
      when :int then "i64"
      when :u64 then "u64"
      when :bool then "bool"
      when :process_status then "std::process::ExitStatus"
      when :unit then "()"
      when :nil then "()"
      when :io_error then "std::io::Error"
      when Array
        case t.first
        when :result then "Result<#{rust_type(t[1])}, #{rust_type(t[2])}>"
        when :enumerator then "R2rEnumerator<#{rust_type(t[1])}, #{rust_type(t[2].last)}>"
        when :pair then "(#{rust_type(t[1])}, #{rust_type(t[2])})"
        when :object then mutable_object?(t.last) ? "std::rc::Rc<O_#{t.last}>" : "O_#{t.last}"
        when :hash then "R2rHash<#{rust_type(t[1])}, #{rust_type(t[2])}>"
        when :set then "R2rSet<#{rust_type(t[1])}>"
        when :range then t.last == :inclusive ? "std::ops::RangeInclusive<i64>" : "std::ops::Range<i64>"
        when :vec then "Vec<#{rust_type(t.last)}>"
        when :option then "Option<#{rust_type(t.last)}>"
        when :native then t.last
        when :shared then "std::rc::Rc<std::cell::RefCell<#{rust_type(t.last)}>>"
        when :surface then raise Unsupported, "opaque surface type #{t.inspect} cannot be used in a helper signature"
        when :ref
          base = t.last
          return "&[#{rust_type(base.last)}]" if base.is_a?(Array) && base.first == :vec
          base == :string ? "&str" : "&#{rust_type(base)}"
        else raise Unsupported, "unsupported type #{t.inspect}"
        end
      else
        raise Unsupported, "unresolved type #{t.inspect}" unless @records.key?(t)
        record_rust_type(t)
      end
    end

    def rust_string(s)
      '"' + s.each_char.map { |c|
        case c
        when '"', "\\" then "\\#{c}"
        when /[[:cntrl:]]/ then "\\u{#{c.ord.to_s(16)}}"
        else c
        end
      }.join + '"'
    end

    def owned(node, env)
      t, code = expr(node, env)
      reject(node, "unit native operation can only be used as a statement") if t == :unit
      if affine_type?(t)
        consume_local(direct_local_reference(node), env)
        return [t, code]
      end
      reject(node, "scoped native receiver cannot escape its block") if surface_scoped?(t) ||
        (t.is_a?(Array) && t.first == :ref && surface_scoped?(t.last))
      if t.is_a?(Array) && t.first == :ref
        t = t.last
        code = if [:int, :float, :u64, :bool].include?(t)
          "*(#{code})"
        elsif t == :string
          "(#{code}).to_string()"
        elsif t.is_a?(Array) && t.first == :vec
          "(#{code}).to_vec()"
        else
          "(*(#{code})).clone()"
        end
      elsif direct_local_reference(node) && ![:int, :float, :u64, :bool].include?(t) &&
          !(t.is_a?(Array) && t.first == :surface)
        code = "(#{code}).clone()"
      end
      [t, code]
    end

    def borrowing(node, env)
      t, code = expr(node, env)
      return [t.last, code] if t.is_a?(Array) && t.first == :ref
      [t, "&(#{code})"]
    end

    def expr(node, env)
      type, code = raw_expr(node, env)
      if type.is_a?(Array) && type.first == :shared
        return [type.last, "(*(#{code}).borrow()).clone()"]
      end
      [type, code]
    end

    def raw_expr(node, env)
      if node.is_a?(Prism::LocalVariableReadNode)
        infer_collection_members(node, env)
        return local_value(node.name, env, node)
      end
      cache = @expr_cache[env] ||= {}.compare_by_identity
      return cache[node] if cache.key?(node)
      cache[node] = expr_uncached(node, env)
    end

    def discarded_expr(node, env)
      previous = @discarded_expression
      @discarded_expression = node
      return raw_expr(node, env).last if array_receiver_mutation_call(node)
      expr(node, env).last
    ensure
      @discarded_expression = previous
    end

    def expr_uncached(node, env)
      case node
      when Prism::LocalVariableOperatorWriteNode then compound_local(node, env)
      when Prism::InstanceVariableReadNode then instance_field_read(node, env) || app_reader_expr(node,env) || reject(node, "unknown instance variable")
      when Prism::SelfNode
        type = env[RECORD_SELF] || env[OBJECT_TYPE]
        reject(node, "self requires an instance method") unless type
        [[:ref, type], "this"]
      when Prism::SuperNode, Prism::ForwardingSuperNode then record_super(node, env)
      when Prism::YieldNode then invoke_helper_block(node, env, env[HELPER_BLOCK])
      when Prism::InstanceVariableWriteNode, Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableAndWriteNode, Prism::InstanceVariableOperatorWriteNode,
           Prism::CallOrWriteNode, Prism::CallAndWriteNode, Prism::CallOperatorWriteNode
        record_compound_assignment(node, env) || object_field_write(node, env)
      when Prism::TrueNode then [:bool, "true"]
      when Prism::FalseNode then [:bool, "false"]
      when Prism::RangeNode
        reject(node, "ranges require both integer endpoints") unless node.left && node.right
        first_type, first = owned(node.left, env)
        last_type, last = owned(node.right, env)
        reject(node, "ranges require integer endpoints") unless first_type == :int && last_type == :int
        kind = node.exclude_end? ? :exclusive : :inclusive
        operator = node.exclude_end? ? ".." : "..="
        [[:range, kind], "{ let r2r_start = #{first}; let r2r_end = #{last}; r2r_start#{operator}r2r_end }"]
      when Prism::NilNode then [:nil, "()"]
      when Prism::SymbolNode
        symbol_value(node.unescaped)
      when Prism::StringNode then [:string, "#{rust_string(node.unescaped)}.to_owned()"]
      when Prism::RegularExpressionNode, Prism::InterpolatedRegularExpressionNode
        reject(node, "regular expression literals are only supported as operands of match?, =~, !~, scan, sub, gsub, or split")
      when Prism::MatchWriteNode then reject(node, "regular expression named captures are not supported")
      when Prism::BackReferenceReadNode, Prism::NumberedReferenceReadNode
        reject(node, "regular expression match globals are not supported")
      when Prism::ConstantReadNode then data_expr(node,env) || reject(node, "unknown constant #{node.name}")
      when Prism::FloatNode
        reject(node, "expected finite float") unless node.value.finite?
        [:float, "#{node.value}_f64"]
      when Prism::IntegerNode
        reject(node, "integer outside i64") unless (-(2**63)...2**63).cover?(node.value)
        [:int, "#{node.value}_i64"]
      when Prism::InterpolatedStringNode
        pieces = node.parts.map do |part|
          if part.is_a?(Prism::StringNode)
            rust_string(part.unescaped)
          elsif part.is_a?(Prism::EmbeddedStatementsNode) && part.statements.body.one?
            argument = part.statements.body.first
            t, code = expr(argument, env)
            t, code = owned(argument, env) unless affine_type?(t)
            interpolation_value(t, "&(#{code})")
          else
            reject(part, "unsupported interpolation")
          end
        end
        [:string, "format!(\"#{'{}' * pieces.size}\", #{pieces.join(', ')})"]
      when Prism::CaseMatchNode then result_match(node, env)
      when Prism::MatchPredicateNode then pattern_predicate(node, env)
      when Prism::CaseNode then case_expr(node, env)
      when Prism::HashNode then hash_literal(node, env)
      when Prism::ArrayNode
        return [[:vec,nil], "Vec::new()"] if node.elements.empty?
        elements = node.elements.map { |part| owned(part, env) }
        reject(node, "Results and native errors cannot be stored in arrays yet") if elements.any? { |element| affine_type?(element.first) }
        type = collection_element_type(elements.map(&:first))
        values = elements.each_with_index.map do |(item, value), index|
          collection_element(node.elements[index], type, item, value)
        end
        [[:vec, type], "vec![#{values.join(', ')}]"]
      when Prism::OrNode, Prism::AndNode then logical_expr(node, env)
      when Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode then logical_local_write(node, env)
      when Prism::IndexOrWriteNode, Prism::IndexAndWriteNode then logical_index_write(node, env)
      when Prism::ParenthesesNode
        body = node.body&.body
        reject(node, "expected one parenthesized expression") unless body&.one?
        type, value = raw_expr(body.first, env)
        [type, "(#{value})"]
      when Prism::CallNode
        stored = struct_field_mutation(node, env) { |call, scope| owned(call, scope) }
        return stored if stored
        checking_receiver(node, env) do |call, scope, binding|
          type, code = binding ? owned(call, scope) : call_expr(call, scope)
          binding ? [type, "{ #{binding} #{code} }"] : [type, code]
        end
      when Prism::BeginNode then rescued_fetch(node, env)
      when Prism::IndexOperatorWriteNode then hash_assignment_expr(node, env) || reject(node, "unsupported indexed assignment")
      when Prism::IfNode, Prism::UnlessNode then rule_expr(node,env)
      else reject(node, "unsupported expression #{node.type}")
      end
    end

    def symbol_value(text)
      @runtime[:symbol] ||= "#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)] struct R2rSymbol(&'static str);"
      [:symbol, "R2rSymbol(#{rust_string(text)})"]
    end

    def call_expr(node, env)
      record_class = record_class_expr(node, env)
      return record_class if record_class
      return safe_navigation_expr(node, env) if node.safe_navigation?
      return loop_call(node, env, value: true) if loop_call?(node)
      if node.name == :empty? && (test = borrowed_fetch_empty(node, env))
        return test
      end
      reject_callback_break(node)
      if (lowered = helper_block_expr(node, env))
        return lowered
      end
      output_expr(node, env) || inspection_expr(node, env) || result_expr(node, env) || hash_assignment_expr(node, env) || calendar_expr(node, env) || library_expr(node, env) || object_expr(node, env) || hash_expr(node, env) || set_expr(node, env) || parallel_map(node, env) || native_expr(node,env) || view_expr(node,env) || app_reader_expr(node,env) || record_expr(node,env) || enumerator_expr(node, env) || pipeline_expr(node, env) || data_expr(node,env) ||
        operator_expr(node,env) || helper_call(node,env) || conversion_expr(node,env) || unsupported_call(node,env)
    end

    def operator_expr(call, env)
      if call.receiver && call.name == :! && args(call).empty? && !call.block
        type, operand = owned(call.receiver, env)
        type_mismatch(call.receiver, :bool, type, context: "operand of !") unless type == :bool
        return [:bool, "!(#{operand})"]
      end
      if call.receiver && call.name == :-@ && args(call).empty? && !call.block
        type, operand = owned(call.receiver, env)
        return [:float, "-(#{operand})"] if type == :float
        reject(call, "expected integer operand") unless type == :int
        return [:int, checked_runtime_value(call, "(#{operand}).checked_neg()", "integer outside i64 range")]
      end
      ops = %i[>= > < <= == != + - * / %]
      return unless call.receiver && ops.include?(call.name)
      reject(call, "expected one operand") unless args(call).one? && !call.block
      comparison = borrowed_string_equality(call, env)
      return comparison if comparison
      a, left = owned(call.receiver, env)
      b, right = owned(args(call).first, env)
      binary_operation(call, call.name, [a, left], [b, right])
    end

    def compound_local(node, env, discard: false)
      reject(node, "only local += is supported") unless node.binary_operator == :+
      reject(node, "unbound local #{node.name}") unless env.key?(node.name)
      type = env.fetch(node.name)
      return string_append(node, env, discard: discard) if type == :string
      if type == [:ref, :string]
        reject(node, "cannot rebind this borrowed String here; copy it to a local before using +=")
      end
      reject(node, "local += requires numeric or String operands") unless [:int, :u64, :float].include?(type)
      name = var(node.name)
      result, value = binary_operation(node, :+, [type, name], owned(node.value, env))
      reject(node, "incompatible local reassignment") unless result == type
      [type, mark(node, "{ #{name} = #{value}; #{name} }")]
    end

    def binary_operation(node, operator, left_term, right_term)
      a, left = left_term
      b, right = right_term
      unless %i[== !=].include?(operator)
        require_present(node, a, operator)
        require_present(node, b, operator)
      end
      if operator == :+ && a == :string && b == :string
        return [:string, "{ let mut r2r_left = #{left}; let r2r_right = #{right}; r2r_left.push_str(&r2r_right); r2r_left }"]
      end
      if operator == :%
        reject(node, "modulo requires Integer operands") unless a == :int && b == :int
        @runtime[:integer_modulo] = <<~RUST
          fn r2r_integer_modulo(left: i64, right: i64, site: &str) -> i64 {
              if right == 0 { panic!("{}integer modulo by zero", site); }
              if right == -1 { return 0; }
              let remainder = left % right;
              if remainder != 0 && ((remainder < 0) != (right < 0)) { remainder + right } else { remainder }
          }
        RUST
        return [:int, "r2r_integer_modulo(#{left}, #{right}, #{runtime_site(node)})"]
      end
      if %i[== !=].include?(operator)
        if (optional_value?(a) && b == :nil) || (a == :nil && optional_value?(b))
          check = operator == :== ? "is_none" : "is_some"
          target = a == :nil ? "r2r_right" : "r2r_left"
          return [:bool, "{ let r2r_left = #{left}; let r2r_right = #{right}; #{target}.#{check}() }"]
        end
        records = record_equality(operator, [a, left], [b, right])
        return [:bool, records] if records
        (a, left), (b, right) = equality_terms([[a, left], [b, right]])
        return [:bool, "(#{left} #{operator} #{right})"] if a == b && (a == :json || (a.is_a?(Array) && a.first == :option))
      end
      if [a,b].include?(:float) && [a,b].all? { |t| [:int, :float].include?(t) }
        result = %i[+ - * /].include?(operator) ? :float : :bool
        return [result, "(((#{left}) as f64) #{operator} ((#{right}) as f64))"]
      end
      if operator == :/ && a == :int && b == :int
        @runtime[:integer_division] = <<~RUST
          fn r2r_integer_division(left: i64, right: i64, site: &str) -> i64 {
              if right == 0 { panic!("{}integer division by zero", site); }
              let quotient = left.checked_div(right).unwrap_or_else(|| panic!("{}integer division overflow (outside i64 range)", site));
              let remainder = left % right;
              if remainder != 0 && ((remainder < 0) != (right < 0)) { quotient - 1 } else { quotient }
          }
        RUST
        return [:int, "r2r_integer_division(#{left}, #{right}, #{runtime_site(node)})"]
      end
      reject(node, "division requires numeric operands") if operator == :/
      unless a == b && ([:int,:u64,:string,:bool].include?(a) || (a == :symbol && %i[== !=].include?(operator)))
        reject(node, "Operator #{operator} cannot combine #{type_name(a)} and #{type_name(b)}; incompatible operands.", kind: :type_mismatch)
      end
      if (checked = {:+ => :checked_add, :- => :checked_sub, :* => :checked_mul}[operator])
        reject(node, "expected integer arithmetic") unless [:int, :u64].include?(a)
        [a, checked_runtime_value(node, "(#{left}).#{checked}(#{right})", "integer outside #{rust_type(a)} range")]
      else
        [:bool, "(#{left} #{operator} #{right})"]
      end
    end

    def conversion_expr(call, env)
      entries = @conversions.candidates(call.name, :expression)
      return nil if entries.empty? || !call.receiver
      reject(call, "conversion #{call.name} takes no arguments or block") unless args(call).empty? && !call.block
      type, receiver = borrowing(call.receiver, env)
      entry = conversion_entry(call, entries, type)
      return nil unless entry
      code = entry.lower.call(receiver)
      reject(call, "conversion #{call.name} must produce Rust code") unless code.is_a?(String) && !code.empty?
      [entry.result, mark(call, code)]
    end

    def conversion_statement(call, env)
      entries = @conversions.candidates(call.name, :iteration)
      return nil if entries.empty? || !call.receiver || !call.block
      reject(call, "unsupported safe navigation") if call.safe_navigation?
      reject(call, "conversion #{call.name} takes no arguments") unless args(call).empty?
      names, body = block_parts(call, 2)
      type, receiver = borrowing(call.receiver, env)
      entry = conversion_entry(call, entries, type)
      reject(call, "iteration #{call.name} requires an Array") if !entry && entries.any? { |candidate| candidate.receiver == :array }
      return nil unless entry
      reject(call, "iteration #{call.name} requires an Array") unless type.is_a?(Array) && type.first == :vec && type.last
      item, index = names.map { |name| var(name) }
      inner = env.merge(names[0] => [:ref, type.last], names[1] => :int)
      compiled_body = body.map { |part| statement(part, inner) }.join("\n")
      code = entry.lower.call(receiver, item, index, compiled_body)
      reject(call, "conversion #{call.name} must produce Rust code") unless code.is_a?(String) && !code.empty?
      code
    end

    def conversion_entry(call, entries, type)
      matches = entries.select { |entry| entry.receiver == type ||
        (entry.receiver == :array && type.is_a?(Array) && type.first == :vec) }
      reject(call, "ambiguous conversion #{call.name} for #{type.inspect}") if matches.length > 1
      matches.first
    end

    def local_assignment(node, env)
      reject(node, "cannot reassign a helper block parameter") if env[node.name].is_a?(HelperBlockScope)
      inspected = inspection_assignment(node, env)
      return mark(node, inspected) if inspected
      alias_code = owned_assignment(node, env) || borrowed_alias(node, env)
      return mark(node, alias_code) unless alias_code.nil?
      previous = env[node.name]
      previous_iteration_target = @iteration_return_target
      begin
        @iteration_return_target = iteration_call(node.value)
        type, value = shared_expression(node.value, env) || owned(node.value, env)
      ensure
        @iteration_return_target = previous_iteration_target
      end
      return mark(node, bind_owned(node, type, value, previous, env)) if affine_type?(type)
      type_mismatch(node.value, value_type(previous), type, context: "local #{node.name}") if affine_type?(previous)
      previous = previous.last if previous.is_a?(Array) && previous.first == :shared
      if type.is_a?(Array) && previous.is_a?(Array) && type.first == previous.first
        type[1] ||= previous[1] if type.first == :vec
        if type.first == :hash && type[3] == previous[3]
          type[1] ||= previous[1]
          type[2] ||= previous[2]
        end
      end
      reference = direct_local_reference(node.value)
      if type.is_a?(Array) && (type.first == :vec || (@persistent_locals && type.first == :hash)) &&
          @shared_candidates[node]&.include?(node.name) && !private_array?(node, env)
        if reference
          source = env[reference.name]
          reject(node, "cannot share a borrowed array parameter") unless source.is_a?(Array) && source.first == :shared
          value = "std::rc::Rc::clone(&#{var(reference.name)})"
        else
          value = "std::rc::Rc::new(std::cell::RefCell::new(#{value}))"
        end
        type = [:shared, type]
      end
      type_mismatch(node.value, env[node.name], type, context: "local #{node.name}") if env.key?(node.name) && env[node.name] != type
      declaration = env.key?(node.name) ? "" : "let mut "
      env[node.name] = type
      hint = collection_annotation(type) unless declaration.empty?
      "#{declaration}#{var(node.name)}#{hint} = #{value};"
    end

    def statement(node, env)
      return plain_statement(node, env) unless node.is_a?(Prism::CallNode) && node.receiver
      stored = struct_field_mutation(node, env) { |call, scope| [:nil, "{ #{plain_statement(call, scope)} }"] }
      return mark(node, "#{stored.last};") if stored
      checking_receiver(node, env) do |call, scope, binding|
        binding ? mark(node, "{ #{binding} #{statement(call, scope)} }") : plain_statement(call, scope)
      end
    end

    def plain_statement(node, env)
      return mark(node, "#{discarded_expr(node, env)};") if node.is_a?(Prism::CallNode) && node.safe_navigation?
      return mark(node, loop_call(node, env, value: false).last) if loop_call?(node)
      reject_callback_break(node) if node.is_a?(Prism::CallNode)
      hash_write = header_assignment(node, env) || hash_statement(node, env)
      return mark(node, hash_write) if hash_write
      capture = capture_assignment(node, env)
      return capture if capture
      return mark(node, destructure_statement(node, env)) if node.is_a?(Prism::MultiWriteNode)
      if node.is_a?(Prism::CallNode) && (expanded = rewrite_statement(node, env))
        return expanded
      end
      code = case node
      when Prism::OrNode, Prism::AndNode then logical_expr(node, env, discard: true).last
      when Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode then logical_local_statement(node, env)
      when Prism::IndexOrWriteNode, Prism::IndexAndWriteNode then "#{logical_index_write(node, env).last};"
      when Prism::LocalVariableOperatorWriteNode
        "#{compound_local(node, env, discard: true).last};"
      when Prism::LocalVariableWriteNode then local_assignment(node, env)
      when Prism::InstanceVariableWriteNode, Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableAndWriteNode, Prism::InstanceVariableOperatorWriteNode,
           Prism::CallOrWriteNode, Prism::CallAndWriteNode, Prism::CallOperatorWriteNode
        "#{discarded_expr(node, env)};"
      when Prism::MatchWriteNode then reject(node, "regular expression named captures are not supported")
      when Prism::NextNode
        reject(node, "expected next without a value") if node.arguments
        "continue;"
      when Prism::YieldNode then "#{invoke_helper_block(node, env, env[HELPER_BLOCK]).last};"
      when Prism::CallNode
        if inspection_call(node)
          inspection_statement(node, env)
        elsif node.receiver.nil? && %i[puts warn print].include?(node.name)
          "#{output_expr(node, env).last};"
        elsif !node.receiver && %i[abort exit].include?(node.name) && args(node).one? && !node.block
          type, value = owned(args(node).first, env)
          if node.name == :abort
            reject(node, "abort expects a String") unless type == :string
            "{ eprintln!(\"{}\", #{value}); std::process::exit(1); }"
          else
            reject(node, "exit expects an integer") unless type == :int
            "std::process::exit((#{value}) as i32);"
          end
        else
          data_statement(node,env) || conversion_statement(node,env) || "#{discarded_expr(node, env)};"
        end
      else rule_statement(node,env) || reject(node, "unsupported statement #{node.type}")
      end
      mark(node,code)
    end

    def mark(node, code)
      @origins << location_for(node)
      "\u0001#{@origins.size}\u0002#{code}\u0001/\u0002"
    end

    def result(source, definitions: [], inspection: nil, local_types: {}, class_members: {}, live_owned: [])
      mapping = {}
      locations = {}
      stack = []
      lines = source.lines.map.with_index(1) do |line, index|
        current = stack.last
        line = line.gsub(/\u0001(\d+|\/)\u0002/) do
          if $1 == "/"
            stack.pop
          else
            current = @origins.fetch(Integer($1) - 1)
            stack << current
          end
          ""
        end
        if current
          locations[index] = current
          mapping[index] = current.last if current.first == @path
        end
        line
      end
      Program::Result.new(source: lines.join + "\n", mapping: mapping, notes: {}, ruby_lines: File.readlines(@path, encoding: "UTF-8"), locations: locations,
        dependencies: @dependencies.dup, package_root: @package_root, tests: @test_metadata,
        definitions: definitions.map { |item| item.gsub(/\u0001(\d+|\/)\u0002/, "") },
        inspection: inspection&.gsub(/\u0001(\d+|\/)\u0002/, ""),
        local_types: local_types, class_members: class_members, live_owned: live_owned)
    end

    def reject(node, reason, kind: :unsupported, repair: nil)
      path, line = location_for(node)
      site = node.is_a?(Prism::CallNode) && node.message_loc || node.location
      offset = site.start_offset unless @source_origins.key?(node)
      repair = nil unless @locations.key?(node) && !@source_origins.key?(node)
      raise Unsupported.new(reason, path: path, line: line, offset: offset, kind: kind, repair: repair)
    end
  end
end
