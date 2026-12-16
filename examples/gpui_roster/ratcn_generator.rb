require "erb"

module CrewRosterRatcn
  def self.render(resource)
    fields = resource.fields
    computed = resource.respond_to?(:computed_fields) ? resource.computed_fields : []
    highlights = resource.respond_to?(:highlights) ? resource.highlights : []
    validations = resource.respond_to?(:validations) ? resource.validations : []
    names = (fields + computed).map(&:name)
    model = resource.model
    members = ([:id] + names).map(&:inspect).join(", ")
    crew_member = model == "CrewMember"
    record_file = crew_member ? "crew_member" : "record"
    sample_file = crew_member ? "sample_crew.csv" : "sample.csv"
    collection_label = crew_member ? "roster" : resource.table.tr("_", " ")
    record_label = model.gsub(/([A-Z]+)([A-Z][a-z])/, '\1 \2').gsub(/([a-z0-9])([A-Z])/, '\1 \2').downcase
    action_label = crew_member ? "member" : record_label
    text_fields = fields.select { |field| field.type == :string }
    display_field = text_fields.find { |field| field.name == :name } ||
      text_fields.find { |field| field.name == :title } || text_fields.first
    metadata = fields.map { |field| [field.name, field.type] }
    policy = resource.actions
    raise ArgumentError, "deletion requires confirmation" if policy.include?(:delete) && !resource.confirm?(:delete)
    sql = policy.to_h { |action| [action, resource.sql_for(action)] }
    screen = resource.screen if resource.respond_to?(:screen)
    report = screen.report if screen.respond_to?(:report)
    field_by_name = fields.to_h { |field| [field.name, field] }
    table_columns = screen ? screen.columns.map { |name| field_by_name.fetch(name) } : fields + computed
    search_fields = screen ? screen.search_fields.map { |name| field_by_name.fetch(name) } : fields.select(&:searchable)
    sections = screen ? screen.sections.map { |section| [section.title, section.fields.map { |name| field_by_name.fetch(name) }] } : [[nil, fields]]
    details = screen ? screen.details.map { |name| computed.find { |field| field.name == name } } : []
    template = File.read(File.join(__dir__, "ratcn_app.rb.erb"))
    app = ERB.new(template, trim_mode: "-").result_with_hash(fields: fields, computed: computed, highlights: highlights, validations: validations, model: model,
      record_file: record_file, record_label: record_label, action_label: action_label, display_field: display_field,
      screen: screen, table_columns: table_columns, search_fields: search_fields, sections: sections, details: details, report: report,
      create: policy.include?(:create), update: policy.include?(:update), delete: policy.include?(:delete),
      confirm_delete: resource.confirm?(:delete))
    {
      "schema.rb" => resource.schema_rb,
      sample_file => resource.csv,
      "app.rb" => app,
      "#{record_file}.rb" => "# Generated from the shared resource.\n#{model} = Data.define(#{members})\n",
      "gems/crew_roster_store/rustyruby/rules.rs" => rules(fields, computed, validations, report),
      "gems/crew_roster_store/rustyruby/fields.rb" =>
        "# Generated from the shared resource.\nmodule CrewRosterFields\n  TABLE = #{resource.table.inspect}\n  SAMPLE_FILE = #{sample_file.inspect}\n  RECORD_LABEL = #{record_label.inspect}\n  COLLECTION_LABEL = #{collection_label.inspect}\n  FIELDS = #{metadata.inspect}.freeze\n  SQL = #{sql.inspect}.freeze\n  REPORT = #{!report.nil?}\nend\n"
    }
  end

  def self.rules(fields, computed, validations, report)
    helpers = []
    helpers.concat(computed.map(&:rust_source)) if report || !validations.empty?
    helpers.concat(validations.map(&:rust_source))
    helpers << report.rust_source if report
    source = helpers.empty? ? "" : "#{helpers.join("\n")}\n"
    "// Generated from the shared resource.\n#{source}#{validation_rules(fields, validations)}"
  end

  def self.validation_rules(fields, validations)
    if validations.empty?
      return "fn validate_values(_: &[Value]) -> Result<(), String> { Ok(()) }\n"
    end

    checks = validations.map do |rule|
      arguments = []
      declarations = rule.inputs.flat_map do |input|
        index = fields.index { |field| field.name == input }
        field = fields.fetch(index)
        integer = field.type == :integer
        arguments << (integer ? "*#{input}" : "#{input}.as_str()")
        tag = integer ? "Integer" : "Text"
        lines = ["        let Some(Value::#{tag}(#{input})) = values.get(#{index}) else { return Err(\"Invalid roster values\".into()); };"]
        if integer && !field.min.nil?
          lines << "        if *#{input} < #{field.min} { return Err(\"Invalid roster values\".into()); }"
        end
        lines
      end
      message = '"' + rule.message.codepoints.map { |cp| cp.between?(32, 126) && ![34, 92].include?(cp) ? cp.chr : "\\u{#{cp.to_s(16)}}" }.join + '"'
      ["    {", *declarations,
        "        if #{rule.name}(#{arguments.join(', ')}) { return Err(#{message}.into()); }", "    }"].join("\n") + "\n"
    end
    "fn validate_values(values: &[Value]) -> Result<(), String> {\n#{checks.join}    Ok(())\n}\n"
  end
end
