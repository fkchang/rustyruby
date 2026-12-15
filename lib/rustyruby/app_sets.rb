module RustyRuby
  module AppSets
    SET_RUNTIME = <<~'RUST'
      #[derive(Clone, Debug)]
      struct R2rSet<T>(std::rc::Rc<std::cell::RefCell<R2rSetData<T>>>);
      #[derive(Debug)]
      struct R2rSetData<T> { entries: Vec<T>, indices: std::collections::HashSet<T> }
      #[allow(dead_code)]
      impl<T: Eq + std::hash::Hash + Clone> R2rSet<T> {
          fn new() -> Self {
              Self(std::rc::Rc::new(std::cell::RefCell::new(R2rSetData {
                  entries: Vec::new(), indices: std::collections::HashSet::new()
              })))
          }
          fn from_vec(values: Vec<T>) -> Self {
              let result = Self::new();
              for value in values { result.add(value); }
              result
          }
          fn add(&self, value: T) -> Self {
              let mut data = self.0.borrow_mut();
              if data.indices.insert(value.clone()) { data.entries.push(value); }
              self.clone()
          }
          fn delete(&self, value: &T) -> Self {
              let mut data = self.0.borrow_mut();
              if data.indices.remove(value) { data.entries.retain(|entry| entry != value); }
              self.clone()
          }
          fn contains(&self, value: &T) -> bool { self.0.borrow().indices.contains(value) }
          fn len(&self) -> usize { self.0.borrow().entries.len() }
          fn to_vec(&self) -> Vec<T> { self.0.borrow().entries.clone() }
          fn union(&self, other: &Self) -> Self {
              let result = Self::from_vec(self.to_vec());
              for value in other.to_vec() { result.add(value); }
              result
          }
          fn intersection(&self, other: &Self) -> Self {
              if self.len() < other.len() {
                  Self::from_vec(self.to_vec().into_iter().filter(|value| other.contains(value)).collect())
              } else {
                  Self::from_vec(other.to_vec().into_iter().filter(|value| self.contains(value)).collect())
              }
          }
          fn difference(&self, other: &Self) -> Self {
              Self::from_vec(self.to_vec().into_iter().filter(|value| !other.contains(value)).collect())
          }
      }
    RUST

    def set_element?(type)
      [:int, :string, :symbol, :bool].include?(type)
    end

    def set_expr(call, env)
      if call.name == :new && call.receiver.is_a?(Prism::ConstantReadNode) && call.receiver.name == :Set
        reject(call, "Set requires require 'set'") unless @features.include?("set")
        reject(call, 'Set.new expects one typed Array and no block') unless args(call).one? && !call.block
        type, values = owned(args(call).first, env)
        reject(call, 'Set.new expects an Array of Integer, String, Symbol, or Boolean') unless type.is_a?(Array) && type.first == :vec && set_element?(type.last)
        @runtime[:set] = SET_RUNTIME
        return [[:set, type.last], "R2rSet::from_vec(#{values})"]
      end
      return unless call.receiver
      if call.name == :to_set
        reject(call, "to_set requires require 'set'") unless @features.include?("set")
        type, values = owned(call.receiver, env)
        return unless type.is_a?(Array) && type.first == :vec
        reject(call, 'Array#to_set expects no arguments or block') unless args(call).empty? && !call.block
        reject(call, 'Array#to_set supports Integer, String, Symbol, or Boolean elements') unless set_element?(type.last)
        @runtime[:set] = SET_RUNTIME
        return [[:set, type.last], "R2rSet::from_vec(#{values})"]
      end
      return unless %i[add << delete include? size length empty? to_a union intersection difference | & -].include?(call.name)
      type, receiver = borrowing(call.receiver, env)
      return unless type.is_a?(Array) && type.first == :set
      @runtime[:set] = SET_RUNTIME
      reject(call, 'Set operations do not take a block') if call.block
      member = type.last
      case call.name
      when :add, :<<, :delete, :include?
        reject(call, "Set##{call.name} expects one value") unless args(call).one?
        actual, value = owned(args(call).first, env)
        type_mismatch(args(call).first, member, actual, context: 'set element') unless actual == member
        return [:bool, "(#{receiver}).contains(&(#{value}))"] if call.name == :include?
        return [type, "(#{receiver}).#{call.name == :delete ? 'delete' : 'add'}(&(#{value}))"] if call.name == :delete
        [type, "(#{receiver}).add(#{value})"]
      when :size, :length, :empty?, :to_a
        reject(call, "Set##{call.name} takes no arguments") unless args(call).empty?
        return [:int, "(#{receiver}).len() as i64"] if [:size, :length].include?(call.name)
        return [:bool, "(#{receiver}).len() == 0"] if call.name == :empty?
        [[:vec, member], "(#{receiver}).to_vec()"]
      when :union, :intersection, :difference, :|, :&, :-
        reject(call, "Set##{call.name} expects one Set") unless args(call).one?
        other_type, other = borrowing(args(call).first, env)
        type_mismatch(args(call).first, type, other_type, context: 'set operand') unless other_type == type
        method = {union: 'union', intersection: 'intersection', difference: 'difference', :| => 'union', :& => 'intersection', :- => 'difference'}.fetch(call.name)
        [type, "(#{receiver}).#{method}(#{other})"]
      else
        reject(call, "unsupported Set method #{call.name}")
      end
    end
  end
end
