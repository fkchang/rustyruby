module RustyRuby
  # Explicit, typed extensions to the application compiler. A conversion file
  # is evaluated in this registry, so it can use expression and iteration as
  # a small DSL without changing the Ruby program being translated.
  class Conversions
    Entry = Struct.new(:kind, :method, :receiver, :result, :lower, keyword_init: true)

    # A surface is a trusted adapter for a family of Rust values. Tags belong
    # to this surface, even when two adapters use the same Ruby-facing name.
    class NativeSurface
      Operation = Struct.new(:name, :on, :args, :keywords, :receiver_mode, :result, :yielded, :block_arity, :scope,
        :requires, :exclusive, :execution, :contextual, :lower, keyword_init: true)
      TYPES = %i[string int u64 bool unit].freeze

      attr_reader :path, :version, :crate_name, :requirement, :operations, :dependencies, :helper_items, :implicit_name, :lifecycle, :lifecycle_owner, :execution_lowering

      def initialize(path, version, package: nil, features: nil, default_features: nil)
        @path = path
        @version = version
        @crate_name = path.split('::').first
        @requirement = Conversions.requirement(version, package: package,
          features: features, default_features: default_features)
        @operations = Hash.new { |hash, key| hash[key] = [] }
        @dependencies = {}
        @scoped_results = []
        @owned_results = []
        @helper_items = nil
        @type_aliases = {}
      end

      def execution_lowering(&lower)
        @execution_lowering = lower if lower
        @execution_lowering
      end

      def application_model(name, owner: nil, &lifecycle)
        @lifecycle_owner = owner || lifecycle
        @implicit_name = name.to_sym
        @lifecycle = lifecycle
      end

      def rust_items(source)
        raise ArgumentError, 'surface Rust items already declared' if @helper_items
        raise ArgumentError, 'expected nonempty Rust items' unless source.is_a?(String) && !source.empty?
        @helper_items = source
      end

      def dependency(crate, version:, package: nil, features: nil, default_features: nil)
        unless crate.is_a?(String) && crate.match?(/\A[a-zA-Z_][a-zA-Z_0-9-]*\z/)
          raise ArgumentError, "invalid crate dependency #{crate.inspect}"
        end
        requirement = Conversions.requirement(version, package: package,
          features: features, default_features: default_features)
        previous = crate == crate_name ? self.requirement : @dependencies[crate]
        if previous && previous != requirement
          raise ArgumentError, "conflicting versions for crate #{crate}"
        end
        @dependencies[crate] = requirement unless crate == crate_name
        self
      end

      def operation(name, on:, args:, kwargs: {}, receiver_mode: nil, yields: nil, returns: nil,
        scope: [], requires: [], exclusive: [], execution: false, block_arity: 1, contextual: false, &lower)
        raise ArgumentError, 'operation name must be a symbol' unless name.is_a?(Symbol)
        raise ArgumentError, 'operation receiver must be a symbol' unless on.is_a?(Symbol)
        raise ArgumentError, 'operation args must be an array of types' unless args.is_a?(Array)
        raise ArgumentError, 'operation requires yields: or returns:' if yields.nil? && returns.nil?
        raise ArgumentError, 'operation requires a lowering block' unless lower
        raise ArgumentError, 'operation keywords must be a Hash' unless kwargs.is_a?(Hash)
        keywords = kwargs.transform_keys do |key|
          raise ArgumentError, "invalid keyword #{key.inspect}" unless key.is_a?(Symbol)
          key
        end.transform_values do |spec|
          raise ArgumentError, "invalid keyword type #{spec.inspect}" if spec.is_a?(Array) && spec.length != 2
          type, optional = spec.is_a?(Array) ? spec : [spec, nil]
          raise ArgumentError, "invalid keyword type #{spec.inspect}" unless type.is_a?(Symbol) && [nil, :optional].include?(optional)
          [type, optional == :optional]
        end
        [scope, requires, exclusive].each do |capabilities|
          raise ArgumentError, 'capabilities must be symbol arrays' unless
            capabilities.is_a?(Array) && capabilities.all? { |capability| capability.is_a?(Symbol) }
        end
        (args + keywords.values.map(&:first) + [yields, returns].compact).each do |type|
          raise ArgumentError, "invalid surface type #{type.inspect}" unless type.is_a?(Symbol) && type != :class
        end
        raise ArgumentError, "surface type #{yields} cannot be both yielded and returned" if yields && yields == returns
        raise ArgumentError, "invalid operation receiver #{on}" if on == :unit
        if keywords.any? && on != :class && !%i[borrow move].include?(receiver_mode)
          raise ArgumentError, "keyword operation #{name} requires receiver_mode: :borrow or :move"
        end
        entries = @operations[name]
        raise ArgumentError, "ambiguous surface operation #{name} on #{on}" if entries.any? { |entry| entry.on == on }
        raise ArgumentError, "surface type #{yields} is both yielded and returned" if yields && @owned_results.include?(yields)
        raise ArgumentError, "surface type #{returns} is both yielded and returned" if returns && @scoped_results.include?(returns)
        @scoped_results << yields if yields
        @owned_results << returns if returns
        entries << Operation.new(name: name, on: on, args: args.dup.freeze,
          keywords: keywords.freeze, receiver_mode: receiver_mode, result: returns || :unit, yielded: yields, block_arity: block_arity,
          scope: scope.freeze, requires: requires.freeze, exclusive: exclusive.freeze, execution: execution, contextual: contextual, lower: lower)
        self
      end

      def type_alias(name, path:, kind:)
        @type_aliases[name] = [:surface, path, kind]
      end

      def tag(kind)
        return @type_aliases[kind] if @type_aliases.key?(kind)
        TYPES.include?(kind) ? kind : [:surface, path, kind]
      end

      def scoped?(kind)
        @scoped_results.include?(kind)
      end
    end

    attr_reader :native_types

    def self.requirement(version, package: nil, features: nil, default_features: nil)
      if version.is_a?(Hash) && version.keys == [:path] && version[:path].is_a?(String) && !version[:path].empty?
        raise ArgumentError, 'path dependency cannot combine package/features metadata' if package || features || !default_features.nil?
        return version.dup.freeze
      end
      raise ArgumentError, 'expected a crate version' unless version.is_a?(String) && !version.empty?
      if package && !(package.is_a?(String) && package.match?(/\A[a-zA-Z_][a-zA-Z_0-9-]*\z/))
        raise ArgumentError, "invalid crate package #{package.inspect}"
      end
      if features && !(features.is_a?(Array) && features.all? { |feature| feature.is_a?(String) && feature.match?(/\A[a-zA-Z_][a-zA-Z_0-9-]*\z/) })
        raise ArgumentError, "invalid crate features #{features.inspect}"
      end
      raise ArgumentError, 'default_features must be boolean' unless default_features.nil? || [true, false].include?(default_features)
      return version unless package || features || !default_features.nil?
      {version: version, **(package ? {package: package} : {}),
        **(features ? {features: features.uniq.freeze} : {}),
        **(default_features.nil? ? {} : {default_features: default_features})}
    end

    EntryPoint = Struct.new(:methods, :dependencies, :lower)
    attr_reader :entry_point

    # An application DSL can collect top-level declarations and own main().
    def program_entry(*methods, dependencies:, &lower)
      raise ArgumentError, "program entry already registered" if @entry_point
      raise ArgumentError, "expected methods and a program builder" unless
        methods.any? && methods.all? { |method| method.is_a?(Symbol) } && lower
      @entry_point = EntryPoint.new(methods, dependencies, lower)
    end

    def initialize
      @native_types = {}
      @entries = Hash.new { |hash, key| hash[key] = [] }
      @statement_rewrites = {}
      @loaded_plugins = {}
      @explicit_plugins = {}
      @loading_plugins = []
    end

    def load_binding(path, application_root: nil)
      previous_root = @application_root
      @application_root = application_root
      load_plugin(path)
    ensure
      @application_root = previous_root
    end

    def application_root = @application_root

    def load(spec)
      path = resolve(spec)
      raise ArgumentError, "duplicate conversion plugin #{path}" if @explicit_plugins.key?(path)
      load_plugin(path)
      @explicit_plugins[path] = true
      self
    end

    # Plugins can share a dependency without registering its bindings twice.
    # Relative dependency paths are resolved beside the declaring plugin.
    def use_plugin(spec)
      if spec.is_a?(String) && spec.start_with?("./", "../") && !@loading_plugins.empty?
        spec = File.expand_path(spec, File.dirname(@loading_plugins.last))
      end
      load_plugin(resolve(spec))
      self
    end

    def native_type(path, version:, signatures:, &definition)
      require_relative "native_binding"
      unless path.is_a?(String) && path.match?(/\A[a-z_][a-z0-9_]*(?:::[A-Za-z_][A-Za-z0-9_]*)+\z/)
        raise ArgumentError, "expected a qualified Rust type path"
      end
      raise ArgumentError, "duplicate native type #{path}" if native_types.key?(path)
      raise ArgumentError, "expected a native binding definition" unless definition
      filename = File.expand_path(signatures, File.dirname(definition.source_location.first))
      binding = NativeBinding.new(path, version, filename)
      binding.instance_eval(&definition)
      binding.verify!
      native_types[path] = binding
    end

    def native_surface(path, version: nil, crate_path: nil, package: nil, features: nil, default_features: nil, &definition)
      unless path.is_a?(String) && path.match?(/\A[a-z_][a-z0-9_]*(?:::[A-Za-z_][A-Za-z0-9_]*)+\z/)
        raise ArgumentError, 'expected a qualified Rust surface path'
      end
      raise ArgumentError, "duplicate native type #{path}" if native_types.key?(path)
      raise ArgumentError, 'expected a native surface definition' unless definition
      if crate_path
        raise ArgumentError, 'choose version or crate_path, not both' if version
        directory = File.realpath(crate_path)
        raise ArgumentError, 'crate_path must contain Cargo.toml' unless File.file?(File.join(directory, 'Cargo.toml'))
        version = {path: directory}
      else
        raise ArgumentError, 'expected a crate version or crate_path' unless version.is_a?(Hash) || (version.is_a?(String) && !version.empty?)
      end
      surface = NativeSurface.new(path, version, package: package,
        features: features, default_features: default_features)
      surface.instance_eval(&definition)
      native_types[path] = surface
    end

    # Add operations to a surface supplied by another plugin. The operation
    # registry still enforces unique method/receiver pairs across plugins.
    def extend_surface(path, &definition)
      surface = native_types[path]
      raise ArgumentError, "unknown native surface #{path}" unless surface.is_a?(NativeSurface)
      raise ArgumentError, 'expected a native surface extension' unless definition
      surface.instance_eval(&definition)
      surface
    end

    def expression(method, receiver:, returns:, &lower)
      add(:expression, method, receiver, returns, lower)
    end

    def iteration(method, receiver:, yields:, &lower)
      unless yields.is_a?(Array) && yields.length == 2 && yields.first == :element && yields.last == :int
        raise ArgumentError, "iteration yields must be [:element, :int]"
      end
      add(:iteration, method, receiver, yields, lower)
    end

    # Rewrite a complete call used as a statement into ordinary Ruby source.
    # The callback receives the original Prism call and a line emitter.
    def rewrite_statement(method, receiver_call: nil, &rewrite)
      raise ArgumentError, "rewrite method must be a symbol" unless method.is_a?(Symbol)
      raise ArgumentError, "receiver call must be a symbol" unless receiver_call.nil? || receiver_call.is_a?(Symbol)
      raise ArgumentError, "statement rewrite requires a block" unless rewrite
      entries = (@statement_rewrites[method] ||= [])
      if entries.any? { |entry| entry.first.nil? || receiver_call.nil? || entry.first == receiver_call }
        raise ArgumentError, "overlapping statement rewrite for #{method}"
      end
      entries << [receiver_call, rewrite]
      self
    end

    def statement_rewrite(call)
      return nil unless call.is_a?(Prism::CallNode)
      entries = @statement_rewrites[call.name]
      entries&.find do |receiver_call, _rewrite|
        receiver_call.nil? || (call.receiver.is_a?(Prism::CallNode) &&
          call.receiver.receiver.nil? && call.receiver.name == receiver_call)
      end&.last
    end

    def statement_rewrite?(call)
      !statement_rewrite(call).nil?
    end

    def registered?(method)
      @entries.key?(method.to_sym)
    end

    def candidates(method, kind)
      @entries.fetch(method.to_sym, []).select { |entry| entry.kind == kind }
    end

    private

    def load_plugin(path)
      if (index = @loading_plugins.index(path))
        cycle = (@loading_plugins.drop(index) + [path]).join(" -> ")
        raise ArgumentError, "conversion plugin dependency cycle: #{cycle}"
      end
      return if @loaded_plugins.key?(path)
      @loading_plugins << path
      begin
        instance_eval(File.read(path, encoding: "UTF-8"), path, 1)
        @loaded_plugins[path] = true
      ensure
        @loading_plugins.pop
      end
    end

    def add(kind, method, receiver, result, lower)
      raise ArgumentError, "conversion method must be a symbol" unless method.is_a?(Symbol)
      raise ArgumentError, "conversion requires a lowering block" unless lower
      validate_type(receiver, receiver: true)
      validate_type(result) if kind == :expression
      entries = @entries[method]
      if entries.any? { |entry| entry.kind == kind && entry.receiver == receiver }
        raise ArgumentError, "ambiguous conversion for #{method} on #{receiver.inspect}"
      end
      entries << Entry.new(kind: kind, method: method, receiver: receiver, result: result, lower: lower)
      self
    end

    def validate_type(type, receiver: false)
      return if %i[int bool string].include?(type)
      return if receiver && type == :array
      return validate_type(type.last) if type.is_a?(Array) && type.length == 2 && type.first == :vec
      raise ArgumentError, "unsupported conversion type #{type.inspect}"
    end

    def resolve(spec)
      raise ArgumentError, "conversion path must be a String" unless spec.is_a?(String) && !spec.empty?
      filename = spec.end_with?(".rb") ? spec : "#{spec}.rb"
      # An explicit path is relative to the process working directory. Feature
      # paths (including gem_name/conversions) search RubyGems and $LOAD_PATH.
      explicit = spec.start_with?("./", "../", "/")
      paths = explicit ? [filename] : [filename, *$LOAD_PATH.map { |dir| File.join(dir, filename) }]
      paths.concat(Gem.find_files(filename)) if !explicit && defined?(Gem)
      found = paths.find { |path| File.file?(path) }
      raise ArgumentError, "cannot load conversion #{spec}" unless found
      File.realpath(found)
    end
  end
end
