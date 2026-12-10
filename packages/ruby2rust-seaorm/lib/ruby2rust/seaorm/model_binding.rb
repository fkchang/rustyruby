module Ruby2Rust
  module SeaORM
    class ModelBinding
      def initialize(registry, schema)
        @registry, @schema = registry, schema
      end

      def register
        register_database
        @schema.tables.each do |table|
          next unless table.model_name
          owner = self
          @registry.native_surface("sea_orm::#{table.model_name}", version: "=2.0.4", package: "sea-orm",
            default_features: false, features: %w[sqlx-sqlite runtime-tokio macros]) do
            application_model(table.model_name, owner: owner) { |body| owner.lifecycle(body) }
            dependency "tokio", version: "=1.54.1", features: %w[macros rt]
            execution_lowering { |code, async| owner.execute(code, async) }
            owner.operations(self, table)
          end
        end
      end

      def register_database
        owner = self
        @registry.native_surface("sea_orm::Database", version: "=2.0.4", package: "sea-orm",
          default_features: false, features: %w[sqlx-sqlite runtime-tokio macros]) do
          application_model(:Database, owner: owner) { |body| owner.lifecycle(body) }
          dependency "tokio", version: "=1.54.1", features: %w[macros rt]
          execution_lowering { |code, async| owner.execute(code, async) }
          operation :transaction, on: :class, args: [], yields: :transaction_scope, block_arity: 0,
            returns: :unit, requires: [:application], scope: %i[application async result transaction database_override],
            exclusive: [:transaction], execution: true do |_receiver, _args, _param, body|
            <<~RUST
              async {
                  let result: Result<(), r2r_seaorm::Error> = async {
                      let (db, runtime) = r2r_model_connection.pool_parts()?;
                      let lease = r2r_seaorm::TransactionLease::acquire(runtime)?;
                      let transaction = r2r_seaorm::begin(db).await?;
                      let state = std::rc::Rc::new(r2r_seaorm::TransactionState::new());
                      lease.bind(state.clone());
                      let result: Result<(), r2r_seaorm::Error> = async {
                          let r2r_model_connection = r2r_seaorm::Connection::Transaction(&transaction, state.clone());
                          #{body}
                          Ok(())
                      }.await;
                      if result.is_err() || state.rollback_only.get() {
                          r2r_seaorm::rollback(transaction).await?;
                          result?;
                          return Err(r2r_seaorm::Error::new("rolled_back", "transaction marked for rollback"));
                      }
                      r2r_seaorm::commit(transaction).await
                  }.await;
                  match result { Ok(()) => r2r_seaorm::Outcome::success(()), Err(error) => r2r_seaorm::Outcome::failure(error) }
              }
            RUST
          end
          operation :await, on: :scope, args: [], yields: :await_scope, block_arity: 0, returns: :unit,
            requires: [:application], scope: %i[application async result], exclusive: [:async] do |_receiver, _args, _param, body|
            "{ r2r_runtime.block_on(async { #{body} Ok::<(), r2r_seaorm::Error>(()) })?; }"
          end
          operation :install_schema, on: :class, args: [], returns: :unit,
            requires: [:application], execution: true do |_receiver, _args|
            statements = Runtime.new(owner.schema).ddl.map(&:inspect).join(", ")
            "r2r_seaorm::install_schema(&r2r_model_connection, &[#{statements}])"
          end
          operation :with, on: :class, args: [:string], yields: :database, returns: :unit,
            requires: [:application], scope: %i[application async result database_override], exclusive: [:async], execution: false do |_receiver, args, db, body|
            <<~RUST
              {
                  r2r_runtime.block_on(async {
                      let #{db} = r2r_seaorm::Store::open(#{args.first}).await?;
                      let r2r_model_connection = r2r_seaorm::Connection::Pool(&#{db}.db, #{db}.runtime_state.clone());
                      let result: Result<(), r2r_seaorm::Error> = async { #{body} Ok(()) }.await;
                      let close = #{db}.close().await;
                      result.and(close)
                  })?
              }
            RUST
          end
        end
      end

      attr_reader :schema

      def execute(code, capabilities)
        @needs_default = true unless capabilities.include?(:database_override)
        wait = capabilities.include?(:async) ? "(#{code}).await" : "r2r_runtime.block_on(#{code})"
        "(#{wait}).checked()?"
      end

      def lifecycle(body)
        unless @needs_default
          return <<~RUST
            let r2r_runtime = tokio::runtime::Builder::new_current_thread().enable_all().build().expect("application runtime");
            let result: Result<(), r2r_seaorm::Error> = (|| { #{body} Ok(()) })();
            if let Err(error) = result { r2r_seaorm::fatal::<()>(error); }
          RUST
        end
        <<~RUST
          let r2r_runtime = tokio::runtime::Builder::new_current_thread().enable_all().build().expect("application runtime");
          let r2r_config = r2r_seaorm::configuration().unwrap_or_else(r2r_seaorm::fatal);
          let r2r_store = r2r_runtime.block_on(r2r_seaorm::Store::open_with_pool(r2r_config.url, r2r_config.pool)).unwrap_or_else(r2r_seaorm::fatal);
          let r2r_result: Result<(), r2r_seaorm::Error> = (|| {
              let r2r_model_connection = r2r_seaorm::Connection::Pool(&r2r_store.db, r2r_store.runtime_state.clone());
              #{body}
              Ok(())
          })();
          let r2r_close = r2r_runtime.block_on(r2r_store.close());
          if let Err(error) = r2r_result.and(r2r_close) { r2r_seaorm::fatal::<()>(error); }
        RUST
      end

      def query_operations(surface, table, default_relation)
        filters = table.columns.to_h { |column| [column.name.to_sym, [Binding::TYPES.fetch(column.type), :optional]] }
        [:class, :relation].each do |kind|
          surface.operation :where, on: kind, args: [], kwargs: filters, receiver_mode: :borrow,
            returns: :relation, requires: [:application], contextual: true do |receiver, _args, kwargs, capabilities|
            @needs_default = true if kind == :class && !capabilities.include?(:database_override)
            relation = kind == :class ? default_relation : receiver
            values = kwargs.map { |key, value| "r2r_seaorm::#{table.name}::Filter::#{key.to_s.split('_').map(&:capitalize).join}(#{value})" }
            "(#{relation}).filtered(vec![#{values.join(', ')}])"
          end
        end
        surface.operation :to_a, on: :relation, args: [], returns: :list,
          requires: [:application], execution: true do |relation, _args|
          "{ let relation = &(#{relation}); relation.connection.check_context(&r2r_model_connection)?; relation.to_a() }"
        end
        surface.operation :length, on: :list, args: [], returns: :int do |list, _args|
          "(#{list}).rows.len() as i64"
        end
        surface.operation :fetch, on: :list, args: [:int], returns: :record do |list, args|
          "(#{list}).fetch(#{args.first}).checked()?"
        end
      end

      def associations(surface, table)
        table.relationships.each do |kind, names|
          names.each do |name|
            target = @schema.tables.find do |candidate|
              kind == "has_many" ? candidate.name == name : candidate.model_name&.gsub(/([a-z])([A-Z])/, '\\1_\\2')&.downcase == name
            end
            raise ArgumentError, "unknown #{kind} #{name}" unless target
            tag = :"association_#{name}"
            surface.type_alias(tag, path: "sea_orm::#{target.model_name}", kind: kind == "has_many" ? :relation : :record)
            surface.operation name.to_sym, on: :record, args: [], returns: tag,
              requires: [:application], execution: kind == "belongs_to" do |row, _args|
              relation = "r2r_seaorm::#{target.name}::QueryRelation::new((#{row}).connection.clone())"
              if kind == "belongs_to"
                "{ let record = &(#{row}); record.connection.check_context(&r2r_model_connection)?; r2r_seaorm::#{target.name}::QueryRelation::new(record.connection.clone()).find(record.model.#{name}_id) }"
              else
                key = table.model_name.gsub(/([a-z])([A-Z])/, '\\1_\\2').downcase + "_id"
                raise ArgumentError, "has_many #{name} requires inverse #{key}" unless target.columns.any? { |column| column.name == key }
                "#{relation}.filtered(vec![r2r_seaorm::#{target.name}::Filter::#{key.split('_').map(&:capitalize).join}((#{row}).model.#{table.primary_key.name})])"
              end
            end
          end
        end
      end

      def operations(surface, table)
        relation = "r2r_seaorm::#{table.name}::QueryRelation::new(r2r_model_connection.clone())"
        fields = table.fields.to_h { |column| [column.name.to_sym, Binding::TYPES.fetch(column.type)] }
        surface.operation :create, on: :class, args: [], kwargs: fields, returns: :record,
          requires: [:application], execution: true do |_receiver, _args, kwargs|
          "#{relation}.create(#{fields.keys.map { |key| kwargs.fetch(key) }.join(', ')})"
        end
        surface.operation :find, on: :class, args: [:int], returns: :record,
          requires: [:application], execution: true do |_receiver, args|
          "#{relation}.find(#{args.first})"
        end
        query_operations(surface, table, relation)
        associations(surface, table)
        table.columns.each do |column|
          surface.operation column.name.to_sym, on: :record, args: [], returns: Binding::TYPES.fetch(column.type) do |row, _args|
            "(#{row}).model.#{column.name}.clone()"
          end
        end
        table.fields.each do |column|
          surface.operation :"#{column.name}=", on: :record, args: [Binding::TYPES.fetch(column.type)], returns: :unit do |row, args|
            "(#{row}).set_#{column.name}(#{args.first})"
          end
        end
        surface.operation :save, on: :record, args: [], returns: :bool,
          requires: [:application], execution: true do |row, _args|
          "{ let record = &mut (#{row}); record.connection.check_context(&r2r_model_connection)?; record.save_in_place() }"
        end
      end
    end
  end
end
