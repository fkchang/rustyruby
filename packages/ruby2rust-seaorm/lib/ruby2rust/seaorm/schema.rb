module Ruby2Rust
  module SeaORM
    class Schema
      RUST_RESERVED = %w[abstract as async await become box break const continue crate do dyn else enum extern false final fn for gen if impl in let loop macro match mod move mut override priv pub ref return self Self static struct super trait true try type typeof union unsafe unsized use virtual where while yield].freeze
      TABLE_OPERATIONS = %w[run install_schema transaction request_rollback].freeze
      ROW_OPERATIONS = %w[save].freeze
      Column = Struct.new(:name, :type, :primary_key, :unique, keyword_init: true)
      Table = Struct.new(:name, :columns, keyword_init: true) do
        def fields = columns.reject(&:primary_key)
        def primary_key = columns.find(&:primary_key)
      end

      attr_reader :tables

      def initialize(data)
        raise ArgumentError, "schema requires tables" unless data.is_a?(Hash) && data["tables"].is_a?(Array) && !data["tables"].empty?
        validate_keys(data, %w[tables], "schema")
        @tables = data.fetch("tables").map { |table| parse_table(table) }
        raise ArgumentError, "duplicate schema table" unless tables.map(&:name).uniq.size == tables.size
      end

      private

      def parse_table(data)
        raise ArgumentError, "table requires name and columns" unless data.is_a?(Hash) && data["columns"].is_a?(Array)
        validate_keys(data, %w[name columns], "table")
        name = identifier(data["name"])
        raise ArgumentError, "table name #{name} collides with a database operation" if TABLE_OPERATIONS.include?(name)
        columns = data.fetch("columns").map { |column| parse_column(column, name) }
        raise ArgumentError, "#{name} requires one integer primary key and at least one field" unless
          columns.size > 1 && columns.count(&:primary_key) == 1 && columns.find(&:primary_key).type == "integer"
        raise ArgumentError, "duplicate column in #{name}" unless columns.map(&:name).uniq.size == columns.size
        collision = columns.map(&:name).find { |column| ROW_OPERATIONS.include?(column) }
        raise ArgumentError, "column #{collision} in #{name} collides with a record operation" if collision
        Table.new(name: name, columns: columns)
      end

      def parse_column(data, table)
        raise ArgumentError, "invalid column in #{table}" unless data.is_a?(Hash) && %w[integer string boolean].include?(data["type"])
        validate_keys(data, %w[name type primary_key unique], "column in #{table}")
        %w[primary_key unique].each do |flag|
          next unless data.key?(flag)
          raise ArgumentError, "#{flag} in #{table} must be boolean" unless [true, false].include?(data[flag])
        end
        Column.new(name: identifier(data["name"]), type: data.fetch("type"),
          primary_key: data["primary_key"] == true, unique: data["unique"] == true)
      end

      def validate_keys(data, allowed, label)
        unknown = data.keys - allowed
        raise ArgumentError, "#{label} has unknown key #{unknown.first}" unless unknown.empty?
      end

      def identifier(value)
        raise ArgumentError, "invalid schema identifier #{value.inspect}" unless value.is_a?(String) && value.match?(/\A[a-z][a-z0-9_]*\z/)
        raise ArgumentError, "reserved Rust schema identifier #{value}" if RUST_RESERVED.include?(value)
        value
      end
    end
  end
end
