module RustyRuby
  module AppCalendar
    TIME_RUNTIME = <<~'RUST'
      #[allow(dead_code)]
      fn r2r_time_at(seconds: i64) -> Option<std::time::SystemTime> {
          let span = std::time::Duration::from_secs(seconds.unsigned_abs());
          if seconds < 0 { std::time::UNIX_EPOCH.checked_sub(span) }
          else { std::time::UNIX_EPOCH.checked_add(span) }
      }
      #[allow(dead_code)]
      fn r2r_time_shift(time: std::time::SystemTime, seconds: i64) -> Option<std::time::SystemTime> {
          let span = std::time::Duration::from_secs(seconds.unsigned_abs());
          if seconds < 0 { time.checked_sub(span) } else { time.checked_add(span) }
      }
      #[allow(dead_code)]
      fn r2r_time_seconds(time: std::time::SystemTime) -> Option<i64> {
          match time.duration_since(std::time::UNIX_EPOCH) {
              Ok(span) => i64::try_from(span.as_secs()).ok(),
              Err(error) => {
                  let span = error.duration();
                  let whole = i64::try_from(span.as_secs()).ok()?;
                  whole.checked_neg()?.checked_sub(i64::from(span.subsec_nanos() > 0))
              }
          }
      }
      #[allow(dead_code)]
      fn r2r_time_difference(left: std::time::SystemTime, right: std::time::SystemTime) -> f64 {
          match left.duration_since(right) {
              Ok(span) => span.as_secs_f64(),
              Err(error) => -error.duration().as_secs_f64(),
          }
      }
    RUST

    DATE_RUNTIME = <<~'RUST'
      #[allow(dead_code)]
      fn r2r_date_new(year: i64, month: i64, day: i64) -> Option<chrono::NaiveDate> {
          let year = i32::try_from(year).ok()?;
          let month = u32::try_from(month).ok()?;
          let day = u32::try_from(day).ok()?;
          chrono::NaiveDate::from_ymd_opt(year, month, day)
      }
      #[allow(dead_code)]
      fn r2r_date_shift(date: chrono::NaiveDate, days: i64) -> Option<chrono::NaiveDate> {
          let span = chrono::Days::new(days.unsigned_abs());
          if days < 0 { date.checked_sub_days(span) } else { date.checked_add_days(span) }
      }
    RUST

    UTC_RUNTIME = <<~'RUST'
      fn r2r_time_utc(parts: [i64; 6]) -> Option<std::time::SystemTime> {
          use chrono::TimeZone as _;
          let [year, month, day, hour, minute, second] = parts;
          let value = chrono::Utc.with_ymd_and_hms(i32::try_from(year).ok()?, u32::try_from(month).ok()?,
              u32::try_from(day).ok()?, u32::try_from(hour).ok()?, u32::try_from(minute).ok()?,
              u32::try_from(second).ok()?).single()?;
          r2r_time_at(value.timestamp())
      }
    RUST

    def calendar_expr(call, env)
      receiver = call.receiver
      return calendar_class_expr(call, env) if receiver.is_a?(Prism::ConstantReadNode) && %i[Time Date].include?(receiver.name)
      return unless receiver && !call.block && %i[to_i to_s + -].include?(call.name)
      type, = expr(receiver, env)
      base = type.is_a?(Array) && type.first == :ref ? type.last : type
      return unless %i[time date].include?(base)
      _, code = owned(receiver, env)
      base == :time ? calendar_time_expr(call, env, code) : calendar_date_expr(call, env, code)
    end

    def calendar_class_expr(call, env)
      receiver = call.receiver
      values = args(call)
      if receiver.name == :Time
        @runtime[:time] = TIME_RUNTIME
        case call.name
        when :now
          reject(call, "Time.now takes no arguments or block") unless values.empty? && !call.block
          return [:time, "std::time::SystemTime::now()"]
        when :at
          reject(call, "Time.at requires one Integer epoch") unless values.one? && !call.block
          number = calendar_integer(values.first, env)
          return [:time, checked_runtime_value(call, "r2r_time_at(#{number})", "Time.at outside supported range")]
        when :utc
          reject(call, "Time.utc requires year, month, day, and optional hour, minute, second") unless (3..6).cover?(values.size) && !call.block
          @dependencies["chrono"] ||= "=0.4.45"
          @runtime[:time_utc] = UTC_RUNTIME
          parts = values.map { |value| calendar_integer(value, env) } + ["0_i64"] * (6 - values.size)
          return [:time, checked_runtime_value(call, "r2r_time_utc([#{parts.join(', ')}])", "invalid UTC date or time")]
        end
      end
      if receiver.name == :Date
        reject(call, "Date requires require 'date'") unless @features.include?("date")
        @dependencies["chrono"] ||= "=0.4.45"
        @runtime[:date] = DATE_RUNTIME
        case call.name
        when :today
          reject(call, "Date.today takes no arguments or block") unless values.empty? && !call.block
          return [:date, "chrono::Local::now().date_naive()"]
        when :yesterday
          reject(call, "Date.yesterday takes no arguments or block") unless values.empty? && !call.block
          return [:date, checked_runtime_value(call, "chrono::Local::now().date_naive().pred_opt()", "Date.yesterday outside supported range")]
        when :new
          reject(call, "Date.new requires year, month, day") unless values.size == 3 && !call.block
          parts = values.map { |value| calendar_integer(value, env) }
          return [:date, checked_runtime_value(call, "r2r_date_new(#{parts.join(', ')})", "invalid calendar date")]
        end
      end
      reject(call, "unsupported #{receiver.name} method #{call.name}")
    end

    def calendar_time_expr(call, env, code)
      values = args(call)
      @runtime[:time] = TIME_RUNTIME
      return [:int, checked_runtime_value(call, "r2r_time_seconds(#{code})", "Time epoch outside i64 range")] if call.name == :to_i && values.empty?
      if %i[+ -].include?(call.name) && values.one?
        other_type, other = owned(values.first, env)
        return [:float, "r2r_time_difference(#{code}, #{other})"] if call.name == :- && other_type == :time
        type_mismatch(values.first, :int, other_type, context: "Time elapsed seconds") unless other_type == :int
        seconds = call.name == :- ? checked_runtime_value(call, "(#{other}).checked_neg()", "Time duration outside i64 range") : other
        return [:time, checked_runtime_value(call, "r2r_time_shift(#{code}, #{seconds})", "Time arithmetic outside supported range")]
      end
      reject(call, "unsupported Time operation #{call.name}")
    end

    def calendar_date_expr(call, env, code)
      values = args(call)
      @dependencies["chrono"] ||= "=0.4.45"
      @runtime[:date] = DATE_RUNTIME
      return [:string, "(#{code}).format(\"%Y-%m-%d\").to_string()"] if call.name == :to_s && values.empty?
      if %i[+ -].include?(call.name) && values.one?
        other_type, other = owned(values.first, env)
        return [:int, "(#{code}).signed_duration_since(#{other}).num_days()"] if call.name == :- && other_type == :date
        type_mismatch(values.first, :int, other_type, context: "Date calendar days") unless other_type == :int
        days = call.name == :- ? checked_runtime_value(call, "(#{other}).checked_neg()", "Date duration outside i64 range") : other
        return [:date, checked_runtime_value(call, "r2r_date_shift(#{code}, #{days})", "Date arithmetic outside supported range")]
      end
      reject(call, "unsupported Date operation #{call.name}")
    end

    def calendar_integer(node, env)
      type, code = owned(node, env)
      type_mismatch(node, :int, type, context: "calendar argument") unless type == :int
      code
    end
  end
end
