# Parsed once, then shared by the Toasty, SQL, query and procedure emitters.
module RustyRuby::Topcoat::Models
  Field = Data.define(:type, :default, :since)
  Model = Struct.new(:name, :stem, :fields, :parents, :children, :limits, :seeds, :search, :node, :since) do
    attr_writer :table
    def table = @table || "#{stem}s"
    def noun = stem.split("_").last
    def display_name = stem.tr("_", " ").capitalize
  end
  TYPES = {string: "String", integer: "i32", nonnegative_integer: "i64", boolean: "bool", id: "u32"}.freeze
  RESERVED = %w[as async await break const continue crate dyn else enum extern false fn for if impl in
                let loop match mod move mut pub ref return self static struct super trait true type
                unsafe use where while yield gen].freeze

  private

  def identifier(node)
    unless node.is_a?(Prism::SymbolNode) && node.unescaped.match?(/\A[a-z][a-z_0-9]*\z/) &&
        !RESERVED.include?(node.unescaped)
      fail_at(node, "expected a field name")
    end
    node.unescaped.to_sym
  end

  def parse_models(nodes)
    @models = {}
    @resource_model = nil
    @roster_sql = {}
    @roster_rules = {}
    nodes.each do |node|
      unless node.constant_path.is_a?(Prism::ConstantReadNode) && node.superclass.is_a?(Prism::ConstantReadNode) &&
          node.superclass.name == :ApplicationRecord && node.body.is_a?(Prism::StatementsNode)
        fail_at(node, "expected a named ApplicationRecord")
      end
      name = node.constant_path.name
      stem = name.to_s.gsub(/([a-z0-9])([A-Z])/, '\1_\2').downcase
      unless stem.match?(/\A[a-z][a-z0-9_]*\z/) && !@models.values.any? { |m| m.stem == stem }
        fail_at(node, "invalid or duplicate model #{name}")
      end
      @models[name] = Model.new(name, stem, {id: Field.new(:id, nil, 1)}, {}, {}, {}, [], nil, node, 1)
    end
    @models.each_value { |m| parse_model(m) }
    @models.each_value do |m|
      m.parents.each_value do |parent|
        fail_at(m.node, "parent must exist before its child") if parent.since > m.since
        fail_at(m.node, "missing has_many :#{m.table} on #{parent.name}") unless parent.children.key?(m.table.to_sym)
      end
      m.children.each_value do |child|
        fail_at(m.node, "missing belongs_to :#{m.stem} on #{child.name}") unless child.parents.key?(m.stem.to_sym)
      end
    end
  end

  def parse_model(model)
    search = []
    model.node.body.body.each_with_index do |entry, index|
      fail_at(entry, "expected model declaration") unless call?(entry) && !entry.block
      values = args(entry)
      if entry.name == :introduced_in && index.zero? && values.one?
        model.since = migration_version(values.first)
        next
      end
      if entry.name == :seed && values.one?
        model.seeds << keywords(values.first, entry)
        next
      end
      fail_at(entry, "missing field") if values.empty?
      key = identifier(values.first)
      case entry.name
      when :resource_table
        fail_at(entry, "expected a single resource table") unless values.one? && !@resource_model && @models.one?
        model.table = key.to_s
        @resource_model = model
      when :roster_validation
        register_roster_rule(model, entry, key)
      when :roster_sql
        sql = values.last
        unless resource_model?(model) && %i[create read update delete].include?(key) &&
            !@roster_sql.key?(key) && values.size == 2 && sql.is_a?(Prism::StringNode)
          fail_at(entry, "expected one literal statement per roster action")
        end
        @roster_sql[key] = sql.unescaped
      when :attribute
        parse_attribute(model, entry, key)
      when :belongs_to, :has_many
        fail_at(entry, "expected one association name") unless values.one?
        many = entry.name == :has_many
        target = @models.values.find { |m| (many ? m.table : m.stem) == key.to_s }
        fail_at(entry, "unknown association #{key}") unless target
        relations = many ? model.children : model.parents
        if relations.key?(key) || (!many && model.fields.key?(:"#{key}_id"))
          fail_at(entry, "duplicate association or foreign key")
        end
        relations[key] = target
        model.fields[:"#{key}_id"] = Field.new(:id, nil, model.since) unless many
      when :validates
        fail_at(entry, "duplicate validation") if model.limits.key?(key)
        model.limits[key] = validation_limit(entry, key)
      when :searchable
        fail_at(entry, "duplicate searchable declaration") unless search.empty?
        search = values.map { |v| identifier(v) }
      else
        fail_at(entry, "unknown model declaration")
      end
    end
    (model.limits.keys + search).each do |key|
      field = model.fields[key]
      fail_at(model.node, "#{key} must be a string") unless field&.type == :string
      fail_at(model.node, "search requires an initial column") if search.include?(key) && field.since != model.since
    end
    names = model.fields.keys + model.parents.keys + model.children.keys
    search.each { |k| names << :"search_#{k}" }
    fail_at(model.node, "duplicate model field") unless names.uniq == names
    model.search = search
  end

  def parse_attribute(model, entry, key)
    values = args(entry)
    fail_at(entry, "expected name, type and optional keywords") unless (2..3).cover?(values.size)
    type = identifier(values[1])
    options = values[2] ? keywords(values[2], entry) : {}
    unless %i[string integer nonnegative_integer boolean].include?(type) && (options.keys - %i[default since]).empty?
      fail_at(entry, "expected string, integer, nonnegative_integer or boolean with default: or since:")
    end
    version = options[:since] ? migration_version(options[:since]) : model.since
    fail_at(entry, "column predates model") if version < model.since
    fail_at(entry, "new columns require a default") if version > model.since && !options[:default]
    fail_at(entry, "duplicate field #{key}") if model.fields.key?(key)
    typed_literal(options[:default], type) if options[:default]
    model.fields[key] = Field.new(type, options[:default], version)
  end

  def migration_version(value)
    unless value.is_a?(Prism::IntegerNode) && (1..1_000_000).cover?(value.value)
      fail_at(value, "expected a positive migration version")
    end
    value.value
  end

  def typed_literal(node, type)
    valid = case type
    when :string then node.is_a?(Prism::StringNode)
    when :nonnegative_integer then node.is_a?(Prism::IntegerNode) && (0...2**63).cover?(node.value)
    when :integer then node.is_a?(Prism::IntegerNode) && (-2**31...2**31).cover?(node.value)
    when :id then node.is_a?(Prism::IntegerNode) && (1...2**32).cover?(node.value)
    when :boolean then node.is_a?(Prism::TrueNode) || node.is_a?(Prism::FalseNode)
    end
    fail_at(node, "expected #{type} literal") unless valid
    return "#{node.value}i64" if type == :nonnegative_integer
    type == :id ? "#{node.value}u32" : literal(node)
  end

  # Previously generated crew starters predate resource_table.
  def resource_model?(model)
    model && model.equal?(@resource_model || @models[:CrewMember])
  end

  def validate_shared_roster
    model = @resource_model || @models[:CrewMember]
    unless @models.one? && model && model.parents.empty? && model.children.empty? &&
        model.fields.size > 1 && model.fields.values.drop(1).all? { |f| %i[string nonnegative_integer].include?(f.type) }
      raise ArgumentError, "--database requires a single shared resource model"
    end
  end

  # Compare names and SQLite types, independent of the physical column order.
  # Identifiers have already been checked by parse_model.
  def shared_roster_sql(model)
    columns = model.fields.map do |key, field|
      type = field.type == :string ? "TEXT" : "INTEGER"
      "(name='#{key}' AND upper(type)='#{type}' AND pk=#{key == :id ? 1 : 0})"
    end
    schema = <<~SQL
      SELECT name FROM sqlite_schema WHERE type='table' AND name='#{model.table}'
        AND (SELECT count(*) FROM pragma_table_xinfo('#{model.table}')) = #{columns.length}
        AND (SELECT count(*) FROM pragma_table_xinfo('#{model.table}')
             WHERE hidden=0 AND (#{columns.join(" OR ")})) = #{columns.length}
    SQL
    keys = model.fields.keys - [:id]
    assign = keys.map { |key| %Q("#{key}" = ?) }
    previous = keys.map do |key|
      model.fields[key].type == :string ? %Q("#{key}" COLLATE BINARY = ?) : %Q(CAST("#{key}" AS TEXT) = ?)
    end
    update = @roster_sql[:update] || %Q(UPDATE "#{model.table}" SET #{assign.join(", ")} WHERE id = ? AND #{previous.join(" AND ")})
    <<~RUST
      const ROSTER_SCHEMA: &str = #{rust_string(schema)};
      const ROSTER_UPDATE: &str = #{rust_string(update)};
      const EXPECTED_ROSTER: &str = "Expected native #{model.table}(#{model.fields.keys.join(', ')})";
    RUST
  end

  def search_column(model, key)
    !@shared_roster && model.search.include?(key) ? "search_#{key}" : key
  end

  def rust_model(m)
    fields = m.fields.map do |key, field|
      # Toasty 0.11 narrows SQLite auto keys. Native IDs are assigned by the other apps.
      next "#[key] id: i64," if @shared_roster && key == :id
      prefix = key == :id ? "#[key] #[auto] " : field.type == :id ? "#[index] " : ""
      type = TYPES.fetch(field.type)
      "#{prefix}#{key}: #{type},"
    end
    m.search.each { |k| fields << "search_#{k}: String," } unless @shared_roster
    m.parents.each { |key, p| fields << "#[belongs_to] #{key}: toasty::Deferred<#{p.name}>," }
    m.children.each { |key, c| fields << "#[has_many] #{key}: toasty::Deferred<Vec<#{c.name}>>," }
    <<~RUST
      #{shared_roster_sql(m) if @shared_roster}
      #[derive(Debug, toasty::Model)]
      #[table = "#{m.table}"]
      struct #{m.name} {
          #{fields.join("\n    ")}
      }
    RUST
  end
end
