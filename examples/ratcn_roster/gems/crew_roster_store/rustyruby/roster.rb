require "csv"
require "rustyruby/seaorm/ruby_schema"
require "rustyruby/seaorm/runtime"

require_relative "fields"

schema = RustyRuby::SeaORM::RubySchema.load(File.join(application_root, "schema.rb"))
table = schema.tables.first
fields = CrewRosterFields::FIELDS
unless schema.tables.one? && table.name == CrewRosterFields::TABLE &&
    table.columns.map { |column| [column.name.to_sym, column.type.to_sym] } == [[:id, :integer], *fields] &&
    table.primary_key.name == "id"
  raise ArgumentError, "expected the generated resource schema"
end

sample = CSV.read(File.join(application_root, CrewRosterFields::SAMPLE_FILE), headers: true)
names = fields.map { |name, _| name.to_s }
raise ArgumentError, "unexpected roster seed columns" unless sample.headers == names
quote = lambda do |text|
  '"' + text.codepoints.map { |cp| cp.between?(32, 126) && ![34, 92].include?(cp) ? cp.chr : "\\u{#{cp.to_s(16)}}" }.join + '"'
end
rows = sample.map do |row|
  values = fields.map do |name, type|
    value = row.fetch(name.to_s)
    if type == :string && value && !value.match?(/[[:cntrl:]]/)
      "Value::Text(#{quote.call(value)}.into())"
    elsif type == :integer && value&.match?(/\A-?[0-9]+\z/) && value.to_i.between?(-(2**63), 2**63 - 1)
      "Value::Integer(#{value.to_i})"
    else
      raise ArgumentError, "invalid resource seed for #{name}"
    end
  end
  "vec![#{values.join(', ')}]"
end

table_name = CrewRosterFields::TABLE
record_label = CrewRosterFields::RECORD_LABEL
collection_label = CrewRosterFields::COLLECTION_LABEL
sql = CrewRosterFields::SQL
quoted_names = names.map { |name| %("#{name}") }
ddl = RustyRuby::SeaORM::Runtime.new(schema).ddl.map(&quote).join(", ")
expected = table.columns.map do |column|
  key = column.primary_key == true
  "(#{quote.call(column.name)}, #{quote.call(column.type == "integer" ? "INTEGER" : "TEXT")}, #{!key}, #{key}, 0)"
end.join(", ")
seed_insert = sql[:create] ||
  "INSERT INTO #{table_name} (#{quoted_names.join(', ')}) VALUES (#{(['?'] * names.size).join(', ')})"
source = File.read(File.join(__dir__, "roster.rs"), encoding: "UTF-8")
source = source.sub("/* RULES */") { File.read(File.join(__dir__, "rules.rs"), encoding: "UTF-8") }
{ "SCHEMA" => ddl, "SAMPLE" => rows.join(", "), "EXPECTED" => expected,
  "TABLE" => quote.call(table_name), "RECORD" => quote.call(record_label),
  "RECORD_CAPITALIZED" => quote.call(record_label.capitalize), "COLLECTION" => quote.call(collection_label), "INSERT" => quote.call(seed_insert), "SELECT" => quote.call(sql.fetch(:read)),
  "UPDATE" => quote.call(sql.fetch(:update, "")), "DELETE" => quote.call(sql.fetch(:delete, "")) }.each do |key, value|
  marker = "/* #{key} */"
  marker = marker.inspect if %w[TABLE RECORD RECORD_CAPITALIZED COLLECTION INSERT SELECT UPDATE DELETE].include?(key)
  source = source.sub(marker) { value }
end

native_surface "rusqlite::Roster", version: "=0.31.0", features: ["bundled"] do
  dependency "tempfile", version: "=3.27.0"
  rust_items source

  operation :run, on: :class, args: [], yields: :store do |_, _, store, body|
    <<~RUST
      match crew_roster::launch() {
        Ok(Some(#{store})) => { #{body} }
        Ok(None) => {}
        Err(error) => { eprintln!("{}: {error}", #{quote.call(collection_label)}); std::process::exit(1); }
      }
    RUST
  end

  if CrewRosterFields::REPORT
    operation :report_includes, on: :class, args: [:string, :int], returns: :bool do |_, (mode, hours)|
      "crew_roster::roster_includes(&(#{mode}), #{hours})"
    end

    operation :collect_report, on: :class, args: [], yields: :report_rows do |_, _, rows, body|
      "{ let mut #{rows} = Vec::<(String, i64)>::new(); #{body} }"
    end

    operation :add, on: :report_rows, args: [:string, :int], returns: :unit do |rows, (group, hours)|
      "#{rows}.push((#{group}, #{hours}));"
    end

    operation :summary, on: :report_rows, args: [:bool], returns: :string do |rows, (grouped)|
      "crew_roster::roster_report(&#{rows}, #{grouped}).join(\"\\n\")"
    end
  end

  %i[each_record each_member].each do |method|
    operation method, on: :store, args: [], yields: :member do |store, _, record, body|
      "for #{record} in &#{store}.members { #{body} }"
    end
  end

  operation :id, on: :member, args: [], returns: :string do |member, _|
    "#{member}.id.to_string()"
  end

  fields.each_with_index do |(name, type), index|
    operation name, on: :member, args: [], returns: type == :string ? :string : :int do |member, _|
      "#{member}.#{type}(#{index})"
    end
  end

  field_types = fields.map { |_, type| type == :string ? :string : :int }
  bound_values = lambda do |values|
    values.each_with_index.map do |value, index|
      kind = field_types.fetch(index % field_types.size) == :string ? "Text" : "Integer"
      "rusqlite::types::Value::#{kind}(#{value})"
    end
  end

  if sql.key?(:update)
    operation :save, on: :store, args: [:string, *field_types, *field_types], returns: :string do |store, (id, *values)|
      before, after = bound_values.call(values).each_slice(field_types.size).map { |half| half.join(", ") }
      "#{store}.save(&(#{id}), vec![#{before}], vec![#{after}]).err().unwrap_or_default()"
    end
  end

  if sql.key?(:create)
    operation :create, on: :store, args: field_types, returns: :created_member do |store, values|
      "#{store}.create(vec![#{bound_values.call(values).join(', ')}])"
    end

    operation :id, on: :created_member, args: [], returns: :string do |result, _|
      "#{result}.as_ref().map(ToString::to_string).unwrap_or_default()"
    end

    operation :error, on: :created_member, args: [], returns: :string do |result, _|
      "#{result}.as_ref().err().cloned().unwrap_or_default()"
    end
  end

  if sql.key?(:delete)
    operation :delete, on: :store, args: [:string, *field_types], returns: :string do |store, (id, *before)|
      "#{store}.delete(&(#{id}), vec![#{bound_values.call(before).join(', ')}]).err().unwrap_or_default()"
    end
  end
end
