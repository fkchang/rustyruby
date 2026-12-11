require "tmpdir"
require_relative "../packages/rustyruby-seaorm/lib/rustyruby/seaorm/ruby_schema"

Dir.mktmpdir("rustyruby-sqlite-schema-") do |directory|
  path = File.join(directory, "schema.rb")
  marker = File.join(directory, "executed")
  File.write(path, <<~RUBY)
    class Contact
      table :contacts
      integer :id, primary_key: true
      string :email, unique: true
      File.write(#{marker.inspect}, "ran")
    end
  RUBY
  begin
    RustyRuby::SeaORM::RubySchema.load(path)
    raise "accepted executable schema code"
  rescue ArgumentError => error
    raise error unless error.message.include?("expected integer or string or boolean declaration")
  end
  raise "executed schema code" if File.exist?(marker)

  File.write(path, <<~RUBY)
    class Contact
      table :contacts
      integer :id, primary_key: true
      string :email, unique: true
    end
  RUBY
  schema = RustyRuby::SeaORM::RubySchema.load(path)
  raise "model class lost" unless schema.tables.first.model_name == "Contact"
  raise "wrong table" unless schema.tables.map(&:name) == ["contacts"]
  raise "wrong fields" unless schema.tables.first.columns.map(&:name) == %w[id email]

  File.write(path, File.read(path).sub("unique: true", "unique: ENV.fetch('FLAG')"))
  begin
    RustyRuby::SeaORM::RubySchema.load(path)
    raise "accepted dynamic schema flag"
  rescue ArgumentError => error
    raise error unless error.message.include?("literal boolean")
  end

  File.write(path, <<~RUBY)
    class Company
      table :companies
      integer :id, primary_key: true
      string :name
      has_many :contacts
    end
    class Contact
      table :contacts
      integer :id, primary_key: true
      string :company_id
      belongs_to :company
    end
  RUBY
  begin
    RustyRuby::SeaORM::RubySchema.load(path)
    raise "accepted noninteger association foreign key"
  rescue ArgumentError => error
    raise error unless error.message.include?("requires integer contacts.company_id")
  end

  begin
    RustyRuby::SeaORM::RubySchema.load(File.join(directory, "missing.rb"))
    raise "accepted missing schema"
  rescue ArgumentError => error
    raise error unless error.message.include?("missing schema.rb")
  end
end

puts "SQLite schema checks passed"
