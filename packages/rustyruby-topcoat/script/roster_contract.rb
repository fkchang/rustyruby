# The checkout generates complete portable files. Installed apps need only Topcoat.
require "erb"
require_relative "../../../examples/crew_roster/resource"

module RosterContract
  RESOURCE = CrewRoster::RESOURCE
  SOURCE = File.expand_path("../examples/roster.rb", __dir__)
  HELPERS = File.expand_path("../examples/roster_computed.rs", __dir__)
  TEST = File.expand_path("../examples/roster_test.rs", __dir__)
  module_function

  def field_type(field)
    return :string if field.type == :string
    return :nonnegative_integer if field.type == :integer && field.min == 0 && field.required
    raise "Unsupported roster field #{field.name} (expected text or required nonnegative integer)"
  end

  def screen_report(resource)
    screen = resource.screen if resource.respond_to?(:screen)
    screen.report if screen.respond_to?(:report)
  end

  def report_clause(resource, report)
    predicate = resource.computed_fields.find { |field| field.name == report.filter }
    unless predicate&.type == :boolean && predicate.inputs.one?
      raise "The roster report needs a boolean filter with one hours input"
    end
    ".roster_report(title: #{report.title.dump}, group_by: #{report.group_by.inspect}, " \
      "group_label: #{report.group_label.dump}, filter_label: #{report.filter_label.dump}, " \
      "input: #{predicate.inputs.first.inspect})"
  end

  def source(resource = RESOURCE)
    unless resource.model == "CrewMember" && resource.table == "crew_members"
      raise "Expected the shared CrewMember resource"
    end
    fields = resource.fields
    keys = fields.map(&:name)
    search = fields.select(&:searchable)
    screen = resource.screen if resource.respond_to?(:screen)
    by_key = fields.to_h { |field| [field.name, field] }
    columns = screen ? screen.columns : fields.select(&:sortable).map(&:name)
    sort = columns.map { |key| by_key.fetch(key) }
    title = screen&.title || "Crew Roster"
    screen_name = screen&.name || :crew
    raise "Search requires text fields" unless search.any? && search.all? { |f| f.type == :string }
    names = search.map { |field| field.label.downcase }
    caption = "Search by " + (names.one? ? names.first : "#{names[0...-1].join(', ')} or #{names.last}")
    caption = screen.search_label if screen
    declarations = fields.map { |field| "  attribute :#{field.name}, :#{field_type(field)}" }
    fields.each do |field|
      declarations << "  validates :#{field.name}, presence: true" if field.type == :string && field.required
    end
    validations = resource.respond_to?(:validations) ? resource.validations : []
    validations.each do |rule|
      declarations << "  roster_validation :#{rule.name}, field: :#{rule.field}, message: #{rule.message.dump}, inputs: #{rule.inputs.inspect}"
    end
    declarations << "  searchable #{search.map { |field| field.name.inspect }.join(', ')}"
    seeds = resource.rows.map do |row|
      "  seed " + [:id, *keys].map { |key| "#{key}: #{row.fetch(key).inspect}" }.join(", ")
    end
    scope = screen ? ", fields: #{screen.search_fields.inspect}" : ""
    query = "#{resource.model}.search(query#{scope})"
    query << ".sortable(#{sort.map { |f| "#{f.name}: :asc" }.join(', ')})" if sort.any?
    report = screen_report(resource)
    query << report_clause(resource, report) if report
    inputs = if screen
      screen.sections.flat_map do |section|
        controls = section.fields.map { |key| "  text_field :#{key}, #{by_key.fetch(key).label.dump}" }
        ["fieldset #{section.title.dump} do", *controls, "end"]
      end
    else
      fields.map { |field| "text_field :#{field.name}, #{field.label.dump}" }
    end
    highlights = resource.respond_to?(:highlights) ? resource.highlights : []
    warnings = highlights.to_h do |highlight|
      predicate = resource.computed_fields.find { |field| field.name == highlight.predicate }
      unless predicate&.type == :boolean && highlight.tone == :warning
        raise "Expected a warning on a boolean computed field"
      end
      [highlight.predicate, highlight.label]
    end
    details = resource.computed_fields
    if screen
      by_name = details.to_h { |field| [field.name, field] }
      details = screen.details.map { |key| by_name.fetch(key) }
    end
    computed = details.map do |field|
      args = field.inputs.map { |key| "member.#{key}" }
      args << "warning: #{warnings[field.name].dump}" if warnings.key?(field.name)
      "      computed_value :#{field.name}, :#{field.type}, #{field.label.dump}, #{args.join(', ')}"
    end
    params = keys.map { |key| "#{key}: String" }.join(", ")
    attributes = keys.map { |key| "#{key}:" }.join(", ")
    template = ERB.new(File.read(File.join(__dir__, "roster.rb.erb")), trim_mode: "-")
    template.result_with_hash(resource:, fields:, declarations:, seeds:, params:, attributes:,
                              caption:, query:, inputs:, computed:, title:, screen_name:, columns: screen ? columns : keys)
  end

  def native_test(resource = RESOURCE)
    template = ERB.new(File.read(File.join(__dir__, "roster_test.rs.erb")), trim_mode: "-")
    template.result_with_hash(fields: resource.fields, model: resource.model, rows: resource.rows, actions: resource.actions)
  end

  def outputs
    rules = RESOURCE.respond_to?(:validations) ? RESOURCE.validations : []
    functions = [*RESOURCE.computed_fields, *rules, screen_report(RESOURCE)].compact
    helpers = functions.map { |field| field.rust_source.rstrip }.join("\n\n")
    {SOURCE => source, TEST => native_test, HELPERS => helpers.empty? ? "" : helpers + "\n"}
  end
end

if $PROGRAM_NAME == __FILE__
  abort "Usage: ruby script/roster_contract.rb [--write]" unless ARGV.empty? || ARGV == ["--write"]
  RosterContract.outputs.each do |path, content|
    next if File.file?(path) && File.binread(path) == content.b
    abort "Run ruby script/roster_contract.rb --write" if ARGV.empty?
    File.binwrite(path, content)
  end
  puts "Topcoat starter matches the shared Crew Roster resource"
end
