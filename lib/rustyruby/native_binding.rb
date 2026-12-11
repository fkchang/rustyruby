module RustyRuby
  # The Ruby signatures describe the calls that a binding exposes. The two
  # Rust adapters below specify how to implement those signatures.
  class NativeBinding
    attr_reader :crate_name, :version, :methods, :fields

    def initialize(path, version, signature)
      require "rbs"
      @crate_name = path.split("::").first
      @version = version
      @methods = {}
      @fields = {}
      @signature = signature
      buffer = RBS::Buffer.new(name: signature, content: File.read(signature))
      declarations = RBS::Parser.parse_signature(buffer).last
      klass = declarations.first
      unless declarations.one? && klass.is_a?(RBS::AST::Declarations::Class) && klass.type_params.empty?
        raise ArgumentError, "#{signature}: expected one non-generic RBS class"
      end
      @ruby_type = klass.name.to_s
      @signatures = {}
      klass.members.each do |member|
        unless member.is_a?(RBS::AST::Members::MethodDefinition) && member.overloads.one? && !member.overloading?
          raise ArgumentError, "#{signature}: unsupported native binding signature"
        end
        key = [member.kind, member.name]
        raise ArgumentError, "#{signature}: duplicate signature #{member.name}" if @signatures.key?(key)
        @signatures[key] = member.overloads.first.method_type.to_s
      end
    rescue RBS::ParsingError => error
      raise ArgumentError, error.message
    end

    def result_optional(name, rust:)
      bind(@methods, :singleton, name, rust, "(String) -> #{@ruby_type}?")
    end

    def u64_field(name, rust: name)
      bind(@fields, :instance, name, rust, "() -> Integer")
    end

    def verify!
      return if @signatures.empty?
      raise ArgumentError, "#{@signature}: missing Rust adapter for #{@signatures.keys.first.last}"
    end

    private

    def bind(table, kind, name, rust, expected)
      actual = @signatures.delete([kind, name])
      unless actual == expected
        raise ArgumentError, "#{@signature}: #{name} requires #{expected}, found #{actual || 'no matching declaration'}"
      end
      unless /\A[a-zA-Z_][a-zA-Z_0-9]*\z/.match?(rust.to_s)
        raise ArgumentError, "invalid Rust identifier #{rust.inspect}"
      end
      table[name] = rust.to_s
    end
  end
end
