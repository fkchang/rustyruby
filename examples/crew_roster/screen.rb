require_relative "report"

module CrewRoster
  Section = Data.define(:title, :fields)

  # Logical layout for the three adapters. Keep display order independent
  # of the stored field order used to bind SQLite parameters.
  class Screen
    attr_reader :name, :title, :search_label, :search_fields, :columns, :sections, :details

    def initialize(resource, name, title:, &layout)
      @name = name
      @title = title
      unless name.is_a?(Symbol) && name.to_s.match?(/\A[a-z][a-z0-9_]*\z/) && title.is_a?(String) && !title.strip.empty?
        raise ArgumentError, "screen needs a name and title"
      end
      @stored = resource.fields.map(&:name)
      @sortable = resource.fields.select(&:sortable).map(&:name)
      @searchable = resource.fields.select(&:searchable).map(&:name)
      @computed = resource.computed_fields.map(&:name)
      @sections = []
      @resource = resource
      instance_eval(&layout) if layout
      @resource = nil
      search(label: "Search crew") unless @search_fields
      table unless @columns
      section("Member", *@stored) if sections.empty? && !@stored.empty?
      # Newly declared fields remain visible even before the layout is refined.
      unplaced = @stored - sections.flat_map(&:fields)
      section("Other", *unplaced) unless unplaced.empty?
      @sections.freeze
      @details ||= @computed.freeze
      freeze
    end

    def report(title = nil, **options)
      return @report if title.nil? && options.empty?
      raise ArgumentError, "duplicate report" if @report
      @report = Report.new(@resource, title, **options)
    end

    private

    def search(*fields, label:)
      raise ArgumentError, "duplicate search" if @search_fields
      raise ArgumentError, "search needs a label" unless label.is_a?(String) && !label.strip.empty?
      @search_label = label
      validate(fields, @searchable, "search")
      @search_fields = (fields.empty? ? @searchable : fields).freeze
    end

    def table(*fields)
      raise ArgumentError, "duplicate table" if @columns
      @columns = ordered(fields, @sortable, "table")
    end

    def section(title, *fields)
      if !title.is_a?(String) || title.strip.empty? || sections.any? { |s| s.title == title } || fields.empty?
        raise ArgumentError, "expected a unique section title and at least one field"
      end
      available = @stored - sections.flat_map(&:fields)
      validate(fields, available, "section #{title}")
      sections << Section.new(title, fields.freeze)
    end

    def summary(*fields)
      raise ArgumentError, "duplicate details" if @details
      @details = ordered(fields, @computed, "details")
    end

    def ordered(fields, available, part)
      validate(fields, available, part)
      (fields + (available - fields)).freeze
    end

    def validate(fields, available, part)
      return if fields.uniq == fields && (fields - available).empty?
      raise ArgumentError, "unknown, ineligible or repeated field in #{part}: #{fields.inspect}"
    end
  end
end
