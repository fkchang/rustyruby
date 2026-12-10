require_relative "model_binding"

module Ruby2Rust
  module SeaORM
    class Binding
      TYPES = {"integer" => :int, "string" => :string, "boolean" => :bool}.freeze

      def initialize(registry, schema)
        @registry = registry
        @schema = schema
        @runtime = Runtime.new(schema)
      end

      def register
        owner = self
        @registry.native_surface("sea_orm::Store", version: "=2.0.4", package: "sea-orm",
          default_features: false, features: %w[sqlx-sqlite runtime-tokio macros]) do
          dependency "tokio", version: "=1.54.1", features: %w[macros rt]
          rust_items owner.runtime_source
          owner.common_operations(self)
          owner.schema_operations(self)
        end
        ModelBinding.new(@registry, @schema).register
      end

      def runtime_source = @runtime.source

      def common_operations(surface)
        surface.operation :run, on: :class, args: [:string], yields: :db,
          returns: :unit_outcome, scope: %i[async result runtime_owner], exclusive: [:runtime_owner] do |_receiver, args, db, body|
          <<~RUST
            {
                if tokio::runtime::Handle::try_current().is_ok() {
                    r2r_seaorm::Outcome::failure(r2r_seaorm::Error::new("nested_runtime", "Store.run cannot own a runtime inside an active runtime"))
                } else {
                let r2r_runtime = tokio::runtime::Builder::new_current_thread().enable_all().build();
                let r2r_outcome: r2r_seaorm::Outcome<()> = match r2r_runtime {
                    Err(error) => r2r_seaorm::Outcome::failure(r2r_seaorm::Error::new("runtime", error.to_string())),
                    Ok(runtime) => runtime.block_on(async {
                        match r2r_seaorm::Store::open(#{args.fetch(0)}).await {
                            Err(error) => r2r_seaorm::Outcome::failure(error),
                            Ok(#{db}) => {
                                let r2r_body: Result<(), r2r_seaorm::Error> = async {
                                    #{body}
                                    Ok(())
                                }.await;
                                let r2r_close = #{db}.close().await;
                                match (r2r_body, r2r_close) {
                                    (Err(error), _) => r2r_seaorm::Outcome::failure(error),
                                    (_, Err(error)) => r2r_seaorm::Outcome::failure(error),
                                    _ => r2r_seaorm::Outcome::success(()),
                                }
                            }
                        }
                    }),
                };
                r2r_outcome
                }
            }
          RUST
        end

        surface.operation :install_schema, on: :db, args: [], returns: :unit_future do |db, _args|
          statements = @runtime.ddl.map(&:inspect).join(", ")
          "(#{db}).install_schema(&[#{statements}])"
        end

        surface.operation :transaction, on: :db, args: [], yields: :tx,
          returns: :transaction_future, scope: %i[async result transaction runtime_owner],
          requires: [:async], exclusive: [:transaction] do |db, _args, tx, body|
          <<~RUST
            async {
                match r2r_seaorm::TransactionLease::acquire((#{db}).runtime_state.clone()) {
                  Err(error) => r2r_seaorm::Outcome::failure(error),
                  Ok(r2r_lease) => {
                    let r2r_result = async {
                        match (#{db}).begin().await {
                            Err(error) => r2r_seaorm::Outcome::failure(error),
                            Ok(r2r_transaction) => {
                                let r2r_state = std::rc::Rc::new(r2r_seaorm::TransactionState::new());
                                r2r_lease.bind(r2r_state.clone());
                                let #{tx} = r2r_seaorm::Transaction {
                                    db: &r2r_transaction,
                                    state: r2r_state.clone(),
                                };
                                let r2r_body: Result<(), r2r_seaorm::Error> = async {
                                    #{body}
                                    Ok(())
                                }.await;
                                drop(#{tx});
                                if r2r_body.is_err() || r2r_state.rollback_only.get() {
                                    let r2r_reason = r2r_state.reason.borrow().clone();
                                    let r2r_rollback = r2r_transaction.rollback().await;
                                    match (r2r_body, r2r_rollback) {
                                        (Err(error), _) => r2r_seaorm::Outcome::failure(error),
                                        (_, Err(error)) => r2r_seaorm::Outcome::failure(r2r_seaorm::Error::backend(error)),
                                        _ => r2r_seaorm::Outcome::failure(r2r_seaorm::Error::new("rolled_back", r2r_reason.unwrap_or_else(|| "transaction failed".to_owned()))),
                                    }
                                } else {
                                    match r2r_transaction.commit().await {
                                        Ok(()) => r2r_seaorm::Outcome::success(()),
                                        Err(error) => r2r_seaorm::Outcome::failure(r2r_seaorm::Error::backend(error)),
                                    }
                                }
                            }
                        }
                    }.await;
                    r2r_result
                  }
                }
            }
          RUST
        end

        surface.operation :request_rollback, on: :tx, args: [:string], returns: :unit do |tx, args|
          "(#{tx}).request_rollback(#{args.fetch(0)})"
        end

        await_operation(surface, :unit_future, :unit_outcome)
        await_operation(surface, :transaction_future, :unit_outcome)
        outcome_operations(surface, :unit_outcome, :unit)
      end

      def schema_operations(surface)
        @schema.tables.each { |table| table_operations(surface, table) }
      end

      def table_operations(surface, table)
        name = table.name
        relation = :"#{name}_relation"
        row = :"#{name}_row"
        list = :"#{name}_list"
        row_future = :"#{name}_row_future"
        list_future = :"#{name}_list_future"
        row_outcome = :"#{name}_row_outcome"
        list_outcome = :"#{name}_list_outcome"
        surface.operation name.to_sym, on: :db, args: [], returns: relation do |db, _args|
          "r2r_seaorm::#{name}::QueryRelation::pool(&(#{db}))"
        end
        surface.operation name.to_sym, on: :tx, args: [], returns: relation do |tx, _args|
          "r2r_seaorm::#{name}::QueryRelation::transaction(&(#{tx}))"
        end
        fields = table.fields.to_h { |column| [column.name.to_sym, TYPES.fetch(column.type)] }
        filters = table.columns.to_h { |column| [column.name.to_sym, [TYPES.fetch(column.type), :optional]] }
        surface.operation :create, on: relation, args: [], kwargs: fields, receiver_mode: :borrow, returns: row_future do |relation_code, _args, kwargs|
          "(#{relation_code}).create(#{fields.keys.map { |key| kwargs.fetch(key) }.join(', ')})"
        end
        surface.operation :find, on: relation, args: [:int], returns: row_future do |relation_code, args|
          "(#{relation_code}).find(#{args.fetch(0)})"
        end
        surface.operation :where, on: relation, args: [], kwargs: filters, receiver_mode: :borrow, returns: relation do |relation_code, _args, kwargs|
          "(#{relation_code}).filtered(vec![#{filter_values(name, kwargs)}])"
        end
        surface.operation :find_by, on: relation, args: [], kwargs: filters, receiver_mode: :borrow, returns: row_future do |relation_code, _args, kwargs|
          raise ArgumentError, "find_by requires at least one field" if kwargs.empty?
          "(#{relation_code}).filtered(vec![#{filter_values(name, kwargs)}]).first_matching()"
        end
        surface.operation :order, on: relation, args: %i[string string], returns: relation do |relation_code, args|
          "(#{relation_code}).ordered(#{args.fetch(0)}, #{args.fetch(1)})"
        end
        surface.operation :limit, on: relation, args: [:int], returns: relation do |relation_code, args|
          "(#{relation_code}).limited(#{args.fetch(0)})"
        end
        surface.operation :to_a, on: relation, args: [], returns: list_future do |relation_code, _args|
          "(#{relation_code}).to_a()"
        end
        surface.operation :first, on: list, args: [], returns: row_outcome do |list_code, _args|
          "(#{list_code}).first()"
        end
        surface.operation :fetch, on: list, args: [:int], returns: row_outcome do |list_code, args|
          "(#{list_code}).fetch(#{args.fetch(0)})"
        end
        surface.operation :length, on: list, args: [], returns: :int do |list_code, _args|
          "(#{list_code}).rows.len() as i64"
        end
        table.columns.each do |column|
          surface.operation column.name.to_sym, on: row, args: [], returns: TYPES.fetch(column.type) do |row_code, _args|
            "(#{row_code}).model.#{column.name}.clone()"
          end
        end
        table.fields.each do |column|
          surface.operation :"#{column.name}=", on: row, args: [TYPES.fetch(column.type)], returns: :unit do |row_code, args|
            "(#{row_code}).set_#{column.name}(#{args.fetch(0)})"
          end
        end
        surface.operation :save, on: row, args: [], returns: row_future do |row_code, _args|
          "(#{row_code}).save()"
        end
        await_operation(surface, row_future, row_outcome)
        await_operation(surface, list_future, list_outcome)
        outcome_operations(surface, row_outcome, row)
        outcome_operations(surface, list_outcome, list)
      end

      def await_operation(surface, future, outcome)
        surface.operation :await, on: future, args: [], returns: outcome, requires: [:async] do |future_code, _args|
          "(#{future_code}).await"
        end
      end

      def outcome_operations(surface, kind, value)
        {ok?: "ok", found?: "is_found", not_found?: "not_found",
          backend_error?: "backend_error"}.each do |method, rust|
          surface.operation method, on: kind, args: [], returns: :bool do |outcome, _args|
            "(#{outcome}).#{rust}()"
          end
        end
        {error_kind: "error_kind", error_message: "error_message"}.each do |method, rust|
          surface.operation method, on: kind, args: [], returns: :string do |outcome, _args|
            "(#{outcome}).#{rust}()"
          end
        end
        surface.operation :value!, on: kind, args: [], returns: value, requires: [:result] do |outcome, _args|
          "(#{outcome}).checked()?"
        end
      end

      def filter_values(name, values)
        values.map { |key, value| "r2r_seaorm::#{name}::Filter::#{key.to_s.split('_').map(&:capitalize).join}(#{value})" }.join(", ")
      end
    end
  end
end
