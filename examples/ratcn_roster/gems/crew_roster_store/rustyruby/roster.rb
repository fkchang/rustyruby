require "csv"
require "rustyruby/seaorm/ruby_schema"
require "rustyruby/seaorm/runtime"

schema = RustyRuby::SeaORM::RubySchema.load(File.join(application_root, "schema.rb"))
table = schema.tables.first
columns = table&.columns&.map { |column| [column.name, column.type, column.primary_key == true] }
unless schema.tables.length == 1 && table.name == "crew_members" &&
    columns == [["id", "integer", true], ["name", "string", false], ["role", "string", false], ["hours", "integer", false]]
  raise ArgumentError, "expected the Crew Roster schema"
end

sample = CSV.read(File.join(application_root, "sample_crew.csv"), headers: true)
raise ArgumentError, "expected name,role,hours roster columns" unless sample.headers == %w[name role hours]
quote = lambda do |text|
  '"' + text.codepoints.map { |cp| cp.between?(32, 126) && ![34, 92].include?(cp) ? cp.chr : "\\u{#{cp.to_s(16)}}" }.join + '"'
end
rows = sample.map do |row|
  name, role, hours = row.fields
  unless [name, role].all? { |value| value && !value.strip.empty? && !value.match?(/[[:cntrl:]]/) } &&
      hours&.match?(/\A[0-9]+\z/) && hours.to_i <= (2**63 - 1)
    raise ArgumentError, "invalid crew roster seed"
  end
  "(#{quote.call(name)}, #{quote.call(role)}, #{hours.to_i})"
end
ddl = RustyRuby::SeaORM::Runtime.new(schema).ddl.map(&quote).join(", ")
source = File.read(File.join(__dir__, "roster.rs"))
source = source.sub("/* SCHEMA */") { ddl }.sub("/* SAMPLE */") { rows.join(", ") }

native_surface "rusqlite::Roster", version: "=0.31.0", features: ["bundled"] do
  dependency "tempfile", version: "=3.27.0"
  rust_items source

  operation :run, on: :class, args: [], yields: :store do |_, _, store, body|
    <<~RUST
      match crew_roster::launch() {
        Ok(Some(#{store})) => { #{body} }
        Ok(None) => {}
        Err(error) => { eprintln!("roster: {error}"); std::process::exit(1); }
      }
    RUST
  end

  operation :each_member, on: :store, args: [], yields: :member do |store, _, member, body|
    "for #{member} in &#{store}.members { #{body} }"
  end

  operation :id, on: :member, args: [], returns: :string do |member, _|
    "#{member}.id.to_string()"
  end

  operation :name, on: :member, args: [], returns: :string do |member, _|
    "#{member}.name.clone()"
  end

  operation :role, on: :member, args: [], returns: :string do |member, _|
    "#{member}.role.clone()"
  end

  operation :hours, on: :member, args: [], returns: :int do |member, _|
    "#{member}.hours"
  end

  operation :save, on: :store, args: [:string, :string, :string, :int, :string, :string, :int], returns: :string do |store, (id, before_name, before_role, before_hours, name, role, hours)|
    <<~RUST
      #{store}.save(&(#{id}), (&(#{before_name}), &(#{before_role}), #{before_hours}),
        (&(#{name}), &(#{role}), #{hours})).err().unwrap_or_default()
    RUST
  end
end
