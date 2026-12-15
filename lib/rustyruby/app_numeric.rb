module RustyRuby
  module AppNumeric
    METHODS = %i[abs clamp between? floor ceil].freeze

    def numeric_expr(call, env)
      return unless call.receiver && METHODS.include?(call.name)
      expected = %i[clamp between?].include?(call.name) ? 2 : 0
      reject(call, "#{call.name} requires #{expected} arguments and no block") unless args(call).size == expected && !call.block
      type, source = owned(call.receiver, env)
      reject(call.receiver, "#{call.name} requires Integer or Float") unless %i[int float].include?(type)
      return numeric_unary(call, type, source) if expected.zero?
      numeric_bounds(call, env, type, source)
    end

    private

    def numeric_unary(call, type, source)
      case call.name
      when :abs
        return [:float, "(#{source}).abs()"] if type == :float
        [:int, checked_runtime_value(call, "(#{source}).checked_abs()", 'Integer#abs outside i64 range')]
      when :floor, :ceil
        return [:int, source] if type == :int
        rounded = "r2r_value.#{call.name}()"
        bounds = "r2r_rounded.is_finite() && r2r_rounded >= -9223372036854775808.0 && r2r_rounded < 9223372036854775808.0"
        conversion = checked_runtime_value(call, "(#{bounds}).then(|| r2r_rounded as i64)", "Float##{call.name} result outside i64 range")
        [:int, "{ let r2r_value = #{source}; let r2r_rounded = #{rounded}; #{conversion} }"]
      end
    end

    def numeric_bounds(call, env, type, source)
      low_type, low = owned(args(call)[0], env)
      high_type, high = owned(args(call)[1], env)
      type_mismatch(args(call)[0], type, low_type, context: "#{call.name} lower bound") unless low_type == type
      type_mismatch(args(call)[1], type, high_type, context: "#{call.name} upper bound") unless high_type == type
      if call.name == :between?
        if type == :float
          failure = "panic!(\"{}Float#between? comparison undefined for NaN\", #{runtime_site(call)})"
          code = "{ let r2r_value = #{source}; let r2r_low = #{low}; let r2r_high = #{high}; if r2r_value.partial_cmp(&r2r_low).is_none() { #{failure}; } if r2r_value < r2r_low { false } else { if r2r_value.partial_cmp(&r2r_high).is_none() { #{failure}; } r2r_value <= r2r_high } }"
          return [:bool, code]
        end
        return [:bool, "{ let r2r_value = #{source}; let r2r_low = #{low}; let r2r_high = #{high}; r2r_value >= r2r_low && r2r_value <= r2r_high }"]
      end
      nan = type == :float ? "if r2r_value.is_nan() || r2r_low.is_nan() || r2r_high.is_nan() { panic!(\"{}Float#clamp comparison undefined for NaN\", #{runtime_site(call)}); }" : ""
      code = "{ let r2r_value = #{source}; let r2r_low = #{low}; let r2r_high = #{high}; #{nan} if r2r_low > r2r_high { panic!(\"{}clamp lower bound exceeds upper bound\", #{runtime_site(call)}); } if r2r_value < r2r_low { r2r_low } else if r2r_value > r2r_high { r2r_high } else { r2r_value } }"
      [type, code]
    end
  end
end
