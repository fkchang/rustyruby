require "csv"
require_relative "computed_field"
require_relative "actions"
require_relative "screen"

module CrewRoster
  Field = Data.define(:name, :type, :label, :required, :min, :searchable, :sortable)

  class Resource
    include ComputedFields
    include Actions
    attr_reader :model, :table, :fields, :rows

    def initialize(model, table:, &definition)
      raise ArgumentError, "invalid table name" unless table.match?(/\A[a-z][a-z0-9_]*\z/)
      @model = model
      @table = table
      @fields = []
      @rows = []
      @computed_fields = []
      @highlights = []
      @validations = []
      instance_eval(&definition)
      actions :read, :update unless @actions
      @screen = Screen.new(self, @screen_name || :crew, title: @screen_title || "Crew Roster", &@layout)
      @layout = nil
      @fields.freeze
      @rows.freeze
      @computed_fields.freeze
      @highlights.freeze
      @validations.freeze
      freeze
    end

    def screen(name = nil, title: nil, &layout)
      return @screen if name.nil? && !layout
      raise ArgumentError, "expected one screen declaration" if @layout || @screen || !name || !title || !layout
      @screen_name = name
      @screen_title = title
      @layout = layout
    end

    def schema_rb
      columns = fields.map { |field| "  #{field.type} :#{field.name}" }
      ["class #{model}", "  table :#{table}", "  integer :id, primary_key: true", *columns, "end"].join("\n") + "\n"
    end

    def csv
      keys = fields.map(&:name)
      CSV.generate do |output|
        output << keys
        rows.each { |row| output << row.values_at(*keys) }
      end
    end

    private

    def available_name?(name)
      name.is_a?(Symbol) && name != :id && name.to_s.match?(/\A[a-z][a-z0-9_]*\z/) &&
        (fields + computed_fields + validations).none? { |entry| entry.name == name }
    end

    def field(name, type, required: true, searchable: type == :string, sortable: true, min: nil, label: nil)
      raise ArgumentError, "invalid field #{name}" unless available_name?(name) && rows.empty?
      raise ArgumentError, "unsupported field type #{type}" unless %i[string integer].include?(type)
      fields << Field.new(name, type, label || name.to_s.tr("_", " ").capitalize, required, min, searchable, sortable)
    end

    def seed(**values)
      raise ArgumentError, "seed fields must match the resource" unless values.keys.sort == fields.map(&:name).sort
      fields.each do |field|
        value = values.fetch(field.name)
        valid = case field.type
        when :string then value.is_a?(String) && (!field.required || !value.strip.empty?)
        when :integer then value.is_a?(Integer) && value.between?(field.min || -(2**63), 2**63 - 1)
        end
        raise ArgumentError, "invalid seed for #{field.name}" unless valid
      end
      rows << {id: rows.length + 1, **values}.freeze
    end
  end
end
