require_relative "../contract"

class StateContract < Contract
  Snapshot = Data.define(:left, :right) do
    def self.capture(left, right)
      copy = left.dup.freeze
      new(copy, left.equal?(right) ? copy : right.dup.freeze)
    end

    def shared?
      left.equal?(right)
    end
  end

  def contract(name, &block)
    super
    unless name == :replace_and_read && parameters == [:left, :right, :value] && requirements.empty?
      raise ArgumentError, "expected replace_and_read(left, right, value) with guarantees only"
    end
  end

  def ensures(description, &predicate)
    guarantees << clause(description, predicate, %i[before after value result])
  end

  def observe(left, right, value)
    before = Snapshot.capture(left, right)
    result = Object.new.extend(@methods).public_send(name, left, right, value) { |v| v }
    after = Snapshot.capture(left, right)
    [after, result, violations([before, after, value], result)]
  end
end
