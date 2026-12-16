module CrewRoster
  # Rows arrive after search and the selected filter. The UI supplies the
  # grouping value and hours without depending on their display positions.
  class Report
    attr_reader :title, :filter, :filter_label, :group_by, :group_label, :metrics, :labels

    def initialize(resource, title, filter:, group_by:, metrics:)
      predicate = resource.computed_fields.find { |field| field.name == filter }
      group = resource.fields.find { |field| field.name == group_by }
      unless predicate&.type == :boolean && predicate.inputs == [:hours]
        raise ArgumentError, "report filter requires a computed Boolean on hours"
      end
      raise ArgumentError, "report grouping requires a text field" unless group&.type == :string
      raise ArgumentError, "report needs a title" unless title.is_a?(String) && !title.strip.empty?
      raise ArgumentError, "expected distinct report metrics" if metrics.empty? || metrics.uniq != metrics
      @title = title
      @filter = filter
      @filter_label = predicate.label
      @group_by = group_by
      @group_label = group.label
      @metrics = metrics.dup.freeze
      @labels = metrics.map do |key|
        next "Members" if key == :count
        field = (resource.fields + resource.computed_fields).find { |candidate| candidate.name == key }
        unless field&.type == :integer && (key == :hours || (field.respond_to?(:inputs) && field.inputs == [:hours]))
          raise ArgumentError, "unsupported report metric #{key}"
        end
        field.label
      end.freeze
      freeze
    end

    def rust_source
      terms = metrics.map do |key|
        case key
        when :count then "1_i128"
        when :hours then "i128::from(hours)"
        else "i128::from(#{key}(hours))"
        end
      end
      names = labels.map { |name| rust_string(name) }.join(", ")
      <<~RUST
        pub fn roster_includes(mode: &str, hours: i64) -> bool {
            match mode {
                "all" => true,
                "overtime" => #{filter}(hours),
                "regular" => !#{filter}(hours),
                _ => false,
            }
        }

        pub fn roster_report(rows: &[(String, i64)], grouped: bool) -> Vec<String> {
            const LABELS: [&str; #{metrics.size}] = [#{names}];
            let mut total = [0_i128; LABELS.len()];
            let mut groups = std::collections::BTreeMap::new();
            for (group, hours) in rows {
                let hours = *hours;
                let amounts = [#{terms.join(", ")}];
                for (slot, amount) in total.iter_mut().zip(amounts) { *slot += amount; }
                if grouped {
                    let subtotal = groups.entry(group.as_str()).or_insert([0_i128; LABELS.len()]);
                    for (slot, amount) in subtotal.iter_mut().zip(amounts) { *slot += amount; }
                }
            }
            let report_line = |name: &str, values: &[i128]| {
                let mut line = name.to_owned();
                for (label, value) in LABELS.iter().zip(values) {
                    line.push_str(&format!(" · {label} {value}"));
                }
                line
            };
            let mut lines = vec![report_line("Total", &total)];
            for (group, values) in groups { lines.push(report_line(group, &values)); }
            lines
        }
      RUST
    end

    private

    def rust_string(text)
      '"' + text.codepoints.map { |n| n.between?(32, 126) && ![34, 92].include?(n) ? n.chr : "\\u{#{n.to_s(16)}}" }.join + '"'
    end
  end
end
