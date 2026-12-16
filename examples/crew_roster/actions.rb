module CrewRoster
  # Only persisted columns participate in writes and stale-record checks.
  module Actions
    SUPPORTED = %i[create read update delete].freeze

    def actions(*names, confirm: [])
      return @actions if names.empty?
      raise ArgumentError, "actions already declared" if @actions
      unless names.include?(:read) && names.uniq == names && (names - SUPPORTED).empty?
        raise ArgumentError, "expected unique CRUD actions including read"
      end
      unless confirm == (names.include?(:delete) ? [:delete] : [])
        raise ArgumentError, "deletion requires explicit confirmation"
      end
      @confirmations = confirm.dup.freeze
      @actions = names.freeze
    end

    def confirm?(action)
      @confirmations.include?(action)
    end

    def sql_for(action)
      raise ArgumentError, "undeclared action #{action}" unless actions.include?(action)
      columns = fields.map { |field| %("#{field.name}") }
      table_name = %("#{table}")
      original = fields.zip(columns).map do |field, column|
        "#{column}#{' COLLATE BINARY' if field.type == :string} = ?"
      end
      predicates = (['"id" = ?'] + original).join(" AND ")
      case action
      when :create
        values = Array.new(columns.size, "?").join(", ")
        "INSERT INTO #{table_name} (#{columns.join(', ')}) VALUES (#{values})"
      when :read
        "SELECT \"id\", #{columns.join(', ')} FROM #{table_name} ORDER BY \"id\""
      when :update
        assignments = columns.map { |column| "#{column} = ?" }.join(", ")
        "UPDATE #{table_name} SET #{assignments} WHERE #{predicates}"
      when :delete
        "DELETE FROM #{table_name} WHERE #{predicates}"
      end
    end
  end
end
