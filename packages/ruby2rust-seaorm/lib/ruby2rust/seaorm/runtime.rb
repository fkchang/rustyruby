require_relative "hooks"

module Ruby2Rust
  module SeaORM
    class Runtime
      TYPES = {"integer" => "i64", "string" => "String", "boolean" => "bool"}.freeze
      SQL_TYPES = {"integer" => "INTEGER", "string" => "TEXT", "boolean" => "BOOLEAN"}.freeze

      def initialize(schema)
        @schema = schema
      end

      def source
        common = File.read(File.join(__dir__, "_runtime.rs"))
        common.sub("    // CONFIGURATION") { File.read(File.join(__dir__, "_configuration.rs")) }.sub("    // GENERATED TABLE MODULES FOLLOW") { @schema.tables.map { |table| table_source(table) }.join("\n") }
      end

      def ddl
        @schema.tables.map do |table|
          columns = table.columns.map do |column|
            if column.primary_key
              "\"#{column.name}\" INTEGER PRIMARY KEY AUTOINCREMENT"
            else
              "\"#{column.name}\" #{SQL_TYPES.fetch(column.type)} NOT NULL#{' UNIQUE' if column.unique}"
            end
          end
          table.relationships.fetch("belongs_to", []).each do |name|
            target = @schema.tables.find { |candidate| candidate.model_name&.gsub(/([a-z])([A-Z])/, '\\1_\\2')&.downcase == name }
            raise ArgumentError, "unknown belongs_to #{name}" unless target
            foreign_key = table.columns.find { |column| column.name == "#{name}_id" && column.type == "integer" }
            raise ArgumentError, "belongs_to #{name} requires integer #{name}_id" unless foreign_key
            columns << "FOREIGN KEY (\"#{foreign_key.name}\") REFERENCES \"#{target.name}\" (\"#{target.primary_key.name}\")"
          end
          "CREATE TABLE \"#{table.name}\" (#{columns.join(', ')})"
        end
      end

      private

      def table_source(table)
        <<~RUST
          pub mod #{table.name} {
              use super::*;
              use sea_orm::{ActiveModelTrait, EntityTrait, QueryFilter, QueryOrder, QuerySelect, Set};
              use sea_orm::entity::prelude::*;

              #[sea_orm::model]
              #[derive(Clone, Debug, PartialEq, Eq, DeriveEntityModel)]
              #[sea_orm(table_name = "#{table.name}")]
              pub struct Model {
          #{indent(table.columns.map { |column| "#{'#[sea_orm(primary_key)] ' if column.primary_key}pub #{column.name}: #{TYPES.fetch(column.type)}," }.join("\n"), 8)}
              }

              impl ActiveModelBehavior for ActiveModel {}

              #[derive(Clone)]
              pub struct Row<'a> {
                  pub model: Model,
                  pub connection: Connection<'a>,
          #{indent(table.fields.map { |column| "dirty_#{column.name}: bool," }.join("\n"), 8)}
              }

              impl<'a> Row<'a> {
                  fn new(model: Model, connection: Connection<'a>) -> Self {
                      Self { model, connection, #{table.fields.map { |field| "dirty_#{field.name}: false" }.join(', ')} }
                  }
          #{indent(table.fields.map { |column| setter(column) }.join("\n\n"), 4)}

                  pub fn save(&self) -> impl std::future::Future<Output = Outcome<Self>> + 'a {
                      let snapshot = self.clone();
                      async move { snapshot.persist().await }
                  }

                  pub fn before_save(&mut self) {
          #{indent(Hooks.new(table).source, 12)}
                  }

                  pub async fn save_in_place(&mut self) -> Outcome<bool> {
                      self.before_save();
                      match self.clone().persist().await.checked() {
                          Ok(saved) => { *self = saved; Outcome::success(true) },
                          Err(error) => Outcome::failure(error),
                      }
                  }

                  async fn persist(self) -> Outcome<Self> {
                      if let Err(error) = self.connection.validate() {
                          return self.connection.complete(Err(error));
                      }
                      if !(#{table.fields.map { |field| "self.dirty_#{field.name}" }.join(' || ')}) {
                          return Outcome::found(self);
                      }
                      let mut active: ActiveModel = self.model.clone().into();
          #{indent(table.fields.map { |column| "if self.dirty_#{column.name} { active.#{column.name} = Set(self.model.#{column.name}.clone()); }" }.join("\n"), 12)}
                      let result = match &self.connection {
                          Connection::Pool(db, _) => active.update(*db).await,
                          Connection::Transaction(db, _) => active.update(*db).await,
                      }.map_err(Error::backend).map(|model| Self::new(model, self.connection.clone()));
                      self.connection.complete(result)
                  }
              }

              #[derive(Clone)]
              pub enum Filter {
          #{indent(table.columns.map { |column| "#{camel(column.name)}(#{TYPES.fetch(column.type)})," }.join("\n"), 8)}
              }

              #[derive(Clone)]
              pub struct QueryRelation<'a> {
                  pub connection: Connection<'a>,
                  filters: Vec<Filter>,
                  order: Option<(Column, bool)>,
                  limit: Option<u64>,
                  invalid: Option<Error>,
              }

              #[derive(Clone)]
              pub struct List<'a> { pub rows: Vec<Row<'a>> }

              impl<'a> List<'a> {
                  pub fn first(&self) -> Outcome<Row<'a>> {
                      self.rows.first().cloned().map_or_else(Outcome::missing, Outcome::found)
                  }

                  pub fn fetch(&self, index: i64) -> Outcome<Row<'a>> {
                      usize::try_from(index).ok().and_then(|index| self.rows.get(index))
                          .cloned().map_or_else(|| Outcome::failure(Error::new("index_out_of_bounds",
                              format!("row index {index} outside list of {} rows", self.rows.len()))), Outcome::found)
                  }
              }

              impl<'a> QueryRelation<'a> {
                  pub fn pool(store: &'a Store) -> Self {
                      Self::new(Connection::Pool(&store.db, store.runtime_state.clone()))
                  }

                  pub fn transaction(tx: &'a Transaction<'_>) -> Self {
                      Self::new(Connection::Transaction(tx.db, tx.state.clone()))
                  }

                  pub fn new(connection: Connection<'a>) -> Self {
                      Self { connection, filters: Vec::new(), order: None, limit: None, invalid: None }
                  }

                  pub fn filtered(&self, additional: Vec<Filter>) -> Self {
                      let mut next = self.clone();
                      next.filters.extend(additional);
                      next
                  }

                  pub fn ordered(&self, column: String, direction: String) -> Self {
                      let mut next = self.clone();
                      let selected = match column.as_str() {
          #{indent(table.columns.map { |column| "\"#{column.name}\" => Some(Column::#{camel(column.name)})," }.join("\n"), 16)}
                          _ => None,
                      };
                      if let Some(selected) = selected {
                          match direction.as_str() {
                              "asc" => next.order = Some((selected, true)),
                              "desc" => next.order = Some((selected, false)),
                              _ => next.invalid = Some(Error::new("invalid_query", "order direction must be asc or desc")),
                          }
                      } else {
                          next.invalid = Some(Error::new("invalid_query", format!("unknown order column {column}")));
                      }
                      next
                  }

                  pub fn limited(&self, count: i64) -> Self {
                      let mut next = self.clone();
                      if count < 0 {
                          next.invalid = Some(Error::new("invalid_query", "limit must be nonnegative"));
                      } else {
                          next.limit = Some(count as u64);
                      }
                      next
                  }

                  fn query(&self) -> sea_orm::Select<Entity> {
                      let mut query = Entity::find();
                      for filter in &self.filters {
                          query = match filter {
          #{indent(table.columns.map { |column| "Filter::#{camel(column.name)}(value) => query.filter(COLUMN.#{column.name}.eq(value.clone()))," }.join("\n"), 20)}
                          };
                      }
                      if let Some((column, ascending)) = self.order {
                          query = if ascending { query.order_by_asc(column) } else { query.order_by_desc(column) };
                      }
                      if let Some(limit) = self.limit { query = query.limit(limit); }
                      query
                  }

                  fn invalid(&self) -> Result<(), Error> {
                      self.connection.validate()?;
                      if let Some(error) = &self.invalid { return Err(error.clone()); }
                      Ok(())
                  }

                  pub fn create(&self, #{table.fields.map { |column| "#{column.name}: #{TYPES.fetch(column.type)}" }.join(', ')})
                      -> impl std::future::Future<Output = Outcome<Row<'a>>> + 'a {
                      let connection = self.connection.clone();
                      async move {
                          if let Err(error) = connection.validate() { return connection.complete(Err(error)); }
                          let mut draft = Row::new(Model { #{table.primary_key.name}: 0, #{table.fields.map(&:name).join(', ')} }, connection.clone());
                          draft.before_save();
          #{indent(table.fields.map { |column| "let #{column.name} = draft.model.#{column.name};" }.join("\n"), 16)}
                          let active = ActiveModel { #{table.fields.map { |column| "#{column.name}: Set(#{column.name})" }.join(', ')}, ..Default::default() };
                          let result = match &connection {
                              Connection::Pool(db, _) => active.insert(*db).await,
                              Connection::Transaction(db, _) => active.insert(*db).await,
                          }.map_err(Error::backend).map(|model| Row::new(model, connection.clone()));
                          connection.complete(result)
                      }
                  }

                  pub fn find(&self, id: i64) -> impl std::future::Future<Output = Outcome<Row<'a>>> + 'a {
                      let connection = self.connection.clone();
                      async move {
                          if let Err(error) = connection.validate() { return connection.complete(Err(error)); }
                          let result = match &connection {
                              Connection::Pool(db, _) => Entity::find_by_id(id).one(*db).await,
                              Connection::Transaction(db, _) => Entity::find_by_id(id).one(*db).await,
                          }.map_err(Error::backend).and_then(|model| model.ok_or_else(|| Error::new("not_found", format!("#{table.name} id {id} not found"))))
                              .map(|model| Row::new(model, connection.clone()));
                          connection.complete(result)
                      }
                  }

                  pub fn first_matching(&self) -> impl std::future::Future<Output = Outcome<Row<'a>>> + 'a {
                      let relation = self.clone();
                      async move {
                          if let Err(error) = relation.invalid() { return relation.connection.complete(Err(error)); }
                          let result = match &relation.connection {
                              Connection::Pool(db, _) => relation.query().one(*db).await,
                              Connection::Transaction(db, _) => relation.query().one(*db).await,
                          }.map_err(Error::backend).map(|model| model.map(|item| Row::new(item, relation.connection.clone())));
                          relation.connection.optional(result)
                      }
                  }

                  pub fn to_a(&self) -> impl std::future::Future<Output = Outcome<List<'a>>> + 'a {
                      let relation = self.clone();
                      async move {
                          if let Err(error) = relation.invalid() { return relation.connection.complete(Err(error)); }
                          let result = match &relation.connection {
                              Connection::Pool(db, _) => relation.query().all(*db).await,
                              Connection::Transaction(db, _) => relation.query().all(*db).await,
                          }.map_err(Error::backend).map(|models| List { rows: models.into_iter()
                              .map(|model| Row::new(model, relation.connection.clone())).collect() });
                          match result {
                              Ok(list) => Outcome::success(list),
                              Err(error) => relation.connection.complete(Err(error)),
                          }
                      }
                  }
              }
          }
        RUST
      end

      def setter(column)
        "pub fn set_#{column.name}(&mut self, value: #{TYPES.fetch(column.type)}) {\n    self.model.#{column.name} = value;\n    self.dirty_#{column.name} = true;\n}"
      end

      def camel(name)
        name.split("_").map(&:capitalize).join
      end

      def indent(value, count)
        value.lines.map { |line| "#{' ' * count}#{line}" }.join.rstrip
      end
    end
  end
end
