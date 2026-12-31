module RustyRuby
  module AppHashTypes
    HASH_SCALARS = {String: :string, Symbol: :symbol, Integer: :int, Float: :float, Boolean: :bool}.freeze

    def hash_type_declaration?(node)
      node.is_a?(Prism::CallNode) && node.name == :of &&
        node.receiver.is_a?(Prism::ConstantReadNode) && node.receiver.name == :Hash
    end

    def declared_hash_type(node)
      reject(node, "expected Hash.of(KeyType, ValueType)") unless hash_type_declaration?(node) && args(node).size == 2 && !node.block
      key, value = args(node).map { |argument| declared_hash_member(argument) }
      reject(node, "hash key type must be String, Symbol, or Integer") unless [:string, :symbol, :int].include?(key)
      [:hash, key, value, false]
    end

    def declared_hash_member(node)
      return declared_hash_type(node) if hash_type_declaration?(node)
      if node.is_a?(Prism::ConstantReadNode) && (type = HASH_SCALARS[node.name])
        @runtime[:symbol] ||= "#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)] struct R2rSymbol(&'static str);" if type == :symbol
        return type
      end
      reject(node, "expected String, Symbol, Integer, Float, Boolean, or nested Hash.of type")
    end

    def typed_hash_constructor(call)
      return unless call.name == :new && hash_type_declaration?(call.receiver)
      type = declared_hash_type(call.receiver)
      reject(call, "typed Hash.new currently takes no default or block") unless args(call).empty? && !call.block
      @runtime[:hash] = AppHashes::HASH_RUNTIME
      [type, "R2rHash::<#{rust_type(type[1])}, #{rust_type(type[2])}>::new(None)"]
    end

    def fill_hash_type(type, expected)
      return unless type.is_a?(Array) && expected.is_a?(Array) &&
        type.first == :hash && expected.first == :hash && type[3] == expected[3]
      type[1] ||= expected[1]
      type[2] ||= expected[2]
      fill_hash_type(type[2], expected[2])
    end

    def hash_value_type?(type)
      return true if @records[type]&.fetch(:kind) == :data && @records[type][:types]&.all? { |t| HASH_SCALARS.value?(t) }
      return HASH_SCALARS.value?(type.last) if optional_value?(type)
      HASH_SCALARS.value?(type) || (type.is_a?(Array) && type.first == :hash &&
        [:string, :symbol, :int].include?(type[1]) && hash_value_type?(type[2]))
    end
  end
end
