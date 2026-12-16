require_relative "app_strings"

module RustyRuby
  # Completion catalog for the interactive subset, not CRuby's method table.
  module ReceiverMethods
    SCALARS = {
      string: %w[upcase downcase capitalize strip sub gsub center ljust include? chars chomp delete_prefix delete_suffix empty? end_with? length lines rjust split squeeze start_with? to_f to_i to_s tr],
      int: %w[to_f to_s times upto even? odd? zero? positive? abs clamp between? floor ceil], float: %w[round to_f to_s abs clamp between? floor ceil], bool: %w[to_s], symbol: %w[to_s], io_error: %w[message],
      time: %w[to_i], date: %w[to_s]
    }.freeze
    ARRAYS = %w[clear collect collect_concat compact compact! filter_map count any? all? none? delete delete_at detect each each_cons each_slice each_with_index each_with_object empty? enum_for fetch filter find first flat_map flatten group_by inject last length map max_by min_by partition pop push reduce reject reverse select shift sort_by sum take to_enum unshift zip].freeze
    ENUMERATORS = %w[each each_with_index with_index entries to_a map collect next rewind select filter filter_map reject].freeze
    HASHES = %w[clear compact delete delete_if dig each each_with_index empty? fetch keep_if key? keys length merge merge! replace slice sort_by store transform_keys transform_values update values].freeze
    SETS = %w[add delete difference empty? include? intersection length size to_a union].freeze

    BLOCK_CHAINS = %w[tap then yield_self].freeze

    def self.for(type, classes)
      return [] if type.is_a?(Array) && type.first == :moved
      type = type[1] if type.is_a?(Array) && type.first == :owned
      type = type.last while type.is_a?(Array) && %i[ref shared].include?(type.first)
      methods = specific_methods(type, classes)
      return methods if type.is_a?(Array) && %i[result surface native].include?(type.first)
      return methods if type == :io_error || type.nil?
      methods + BLOCK_CHAINS
    end

    def self.specific_methods(type, classes)
      return SCALARS.fetch(type) { classes.fetch(type, []) } unless type.is_a?(Array)

      case type.first
      when :result then %w[ok? err? value! expect]
      when :hash then HASHES
      when :enumerator
        type[4] == 1 ? ENUMERATORS + %w[flat_map collect_concat min_by max_by group_by sum] : ENUMERATORS
      when :set then SETS
      when :range then %w[count detect each each_with_index filter find map reject select step sum]
      when :object then classes.fetch(type.last, [])
      when :option then %i[string symbol int u64 bool float].include?(type.last) ? %w[nil? to_s] : %w[nil?]
      when :vec
        names = ARRAYS.dup
        names << "join" if AppStrings.join_element_supported?(type.last)
        names << "to_set" if %i[int string symbol bool].include?(type.last)
        names << "include?" if %i[string int bool u64].include?(type.last)
        names << "tally" if %i[int string symbol].include?(type.last)
        names << "uniq" if %i[int string bool u64].include?(type.last)
        names.concat(%w[sort min max]) if %i[int string].include?(type.last)
        names
      else []
      end
    end
  end
end
