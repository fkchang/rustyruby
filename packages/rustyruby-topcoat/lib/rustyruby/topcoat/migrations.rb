require "digest"

module RustyRuby::Topcoat::Migrations
  private

  def migrations
    steps = Hash.new { |h, version| h[version] = [] }
    @models.each_value do |m|
      columns = ["id INTEGER PRIMARY KEY AUTOINCREMENT"]
      m.fields.each do |key, field|
        next if key == :id
        column = %Q("#{key}" #{field.type == :string ? 'TEXT' : 'INTEGER'} NOT NULL)
        column << " DEFAULT #{sql_value(field.default)}" if field.default
        if field.type == :id
          parent = m.parents.fetch(key.to_s.delete_suffix("_id").to_sym)
          column << %Q( REFERENCES "#{parent.table}"(id))
        end
        if field.since == m.since
          columns << column
        else
          steps[field.since] << %Q(ALTER TABLE "#{m.table}" ADD COLUMN #{column})
        end
      end
      m.search.each { |k| columns << %Q("search_#{k}" TEXT NOT NULL) }
      steps[m.since] << %Q(CREATE TABLE "#{m.table}" (#{columns.join(', ')}))
      m.parents.each_key do |key|
        steps[m.since] << %Q(CREATE INDEX "#{m.table}_#{key}_idx" ON "#{m.table}" ("#{key}_id"))
      end
    end
    @models.each_value do |m|
      m.seeds.each { |seed| steps[m.since] << seed_sql(m, seed) }
    end
    steps.sort.map do |version, statements|
      sql = statements.join(";\n-- #[toasty::breakpoint]\n") + ";"
      name = "#{version}_#{Digest::SHA256.hexdigest(sql)[0, 16]}"
      %Q(MigrationFile::new(#{version}, "#{name}", #{rust_string(sql)}),)
    end.join("\n")
  end

  def sql_value(value)
    case value
    when Prism::StringNode then sql_string(value.unescaped)
    when Prism::IntegerNode then value.value.to_s
    when Prism::TrueNode then "1"
    when Prism::FalseNode then "0"
    end
  end

  def sql_string(text)
    raise ArgumentError, "invalid migration literal" if text.include?("\0") || text.include?("-- #[toasty::breakpoint]")
    "'#{text.gsub("'", "''")}'"
  end

  def seed_sql(m, values)
    fields = m.fields.select { |key, field| key == :id || field.since == m.since }
    fail_at(m.node, "unknown seed column") unless (values.keys - fields.keys).empty?
    row = {}
    fields.each do |key, field|
      next if key == :id && !values.key?(:id)
      value = values[key] || field.default
      fail_at(m.node, "missing seed field #{key}") unless value
      typed_literal(value, field.type)
      row[key] = sql_value(value)
      row[:"search_#{key}"] = sql_string(value.unescaped.downcase) if m.search.include?(key)
    end
    keys = row.keys.map { |key| %Q("#{key}") }.join(", ")
    %Q(INSERT INTO "#{m.table}" (#{keys}) VALUES (#{row.values.join(', ')}))
  end
end
