require "rustyruby/desktop"
module RustyRuby::Desktop
  class DatabaseGenerator
    include Syntax
    def initialize(editors) = @editors = editors

    def emit
      converters = @editors.map { |editor| converter(editor) }.join
      list = @editors.map do |editor|
        "let rows = r2r_seaorm::#{editor.table.name}::QueryRelation::pool(store).ordered(#{quote(editor.title)}.into(), \"asc\".into()).to_a().await.checked().map_err(DbError::from)?; records.extend(rows.rows.iter().map(detach_#{editor.table.name}));"
      end.join
      cases = @editors.map { |editor| save_case(editor) }.join
      deletes = @editors.filter_map { |editor| delete_case(editor) if editor.crud.include?('delete') }.join
      deletion = if deletes.empty?
        <<~RUST
          async fn delete_record(_: &r2r_seaorm::Store, _: Record) -> DbResult {
            Err(DbError::new("permission", "Deletion is unavailable for this model."))
          }
        RUST
      else
        <<~RUST
          async fn delete_record(store: &r2r_seaorm::Store, before: Record) -> DbResult {
            use sea_orm::{ConnectionTrait, DbBackend, Statement};
            let (sql, values): (&str, Vec<sea_orm::Value>) = match before.model {
              #{deletes}
              _ => return Err(DbError::new("permission", "Deletion is unavailable for this model.")),
            };
            let statement = Statement::from_sql_and_values(DbBackend::Sqlite, sql, values);
            let result = store.db.execute_raw(statement).await.map_err(r2r_seaorm::Error::backend).map_err(DbError::from)?;
            if result.rows_affected() != 1 {
              return Err(DbError::new("conflict", "This record changed outside this editor. Refresh, then close and reopen the record before deleting."));
            }
            Ok(vec![before])
          }
        RUST
      end
      converters + <<~RUST
        #{deletion}
        async fn list_records(store: &r2r_seaorm::Store) -> DbResult {
          let mut records = Vec::new(); #{list} Ok(records)
        }
        async fn save_records(store: &r2r_seaorm::Store, changes: Vec<Change>) -> DbResult {
          save_records_observed(store, changes, None).await
        }
        async fn save_records_observed(store: &r2r_seaorm::Store, changes: Vec<Change>, job: Option<&ImportJob>) -> DbResult {
          let total = changes.len();
          for change in &changes {
            let definition = find_spec(change.model).ok_or_else(|| DbError::new("validation", "Unknown model"))?;
            if !(if change.before.is_some() { definition.crud.update } else { definition.crud.create }) {
              return Err(DbError::new("permission", "Saving is unavailable for this editor."));
            }
            if let Some(message) = change.values.errors(definition).into_values().next() {
              return Err(DbError::new("validation", message));
            }
            if change.before.as_ref().is_some_and(|record| record.model != change.model) {
              return Err(DbError::new("validation", "Record and editor model differ."));
            }
          }
          let lease = r2r_seaorm::TransactionLease::acquire(store.runtime_state.clone()).map_err(DbError::from)?;
          let tx = store.begin().await.map_err(DbError::from)?;
          let state = std::rc::Rc::new(r2r_seaorm::TransactionState::new()); lease.bind(state.clone());
          let outcome: DbResult = async {
            let mut saved = Vec::new();
            for change in changes {
              if let Some(job) = job { job.check()?; }
              let connection = r2r_seaorm::Connection::Transaction(&tx, state.clone());
              let record = match change.model { #{cases} _ => return Err(DbError::new("validation", "Unknown model")) };
              saved.push(record);
              if let Some(job) = job { job.report(saved.len(), total, format!("Writing {} of {total} records...", saved.len())); }
            }
            if let Some(job) = job { job.check()?; job.report(total, total, "Committing import...".into()); job.check()?; }
            Ok(saved)
          }.await;
          match outcome {
            Ok(records) => { r2r_seaorm::commit(tx).await.map_err(DbError::from)?; Ok(records) }
            Err(mut error) => {
              if let Err(rollback) = r2r_seaorm::rollback(tx).await { error.kind = "rollback".into(); error.message.push_str(&format!(" Rollback failed: {}", rollback.message)); }
              Err(error)
            }
          }
        }
      RUST
    end

    private

    def delete_case(editor)
      table = editor.table
      predicates = [%("#{table.primary_key.name}" = ?)]
      bindings = ['before.id.into()']
      table.fields.each do |field|
        column = %("#{field.name}")
        column += ' COLLATE BINARY' if field.type == 'string'
        predicates << "#{column} = ?"
        value = case field.type
        when 'boolean' then "before.values.flag(#{quote(field.name)})"
        when 'integer' then "before.values.text(#{quote(field.name)}).parse::<i64>().map_err(|_| DbError::new(\"validation\", \"Invalid stored integer\"))?"
        else "before.values.text(#{quote(field.name)}).to_owned()"
        end
        bindings << "#{value}.into()"
      end
      sql = %(DELETE FROM "#{table.name}" WHERE #{predicates.join(' AND ')})
      "#{quote(table.model_name)} => (#{quote(sql)}, vec![#{bindings.join(', ')}]),"
    end

    def converter(editor)
      entries = editor.table.fields.map do |field|
        value = field.type == 'boolean' ? "Value::Flag(row.model.#{field.name})" : "Value::Text(row.model.#{field.name}.to_string())"
        "(#{quote(field.name)}, #{value})"
      end.join(',')
      <<~RUST
        fn detach_#{editor.table.name}(row: &r2r_seaorm::#{editor.table.name}::Row<'_>) -> Record {
          Record { model: #{quote(editor.table.model_name)}, id: row.model.#{editor.table.primary_key.name}, values: Values(std::collections::BTreeMap::from([#{entries}])) }
        }
      RUST
    end

    def save_case(editor)
      table = editor.table.name
      arguments = editor.table.fields.map do |field|
        key = quote(field.name)
        case field.type
        when 'boolean' then "change.values.flag(#{key})"
        when 'integer' then "change.values.text(#{key}).trim().parse::<i64>().map_err(|_| DbError::new(\"validation\", \"Invalid integer\"))?"
        else "change.values.text(#{key}).to_owned()"
        end
      end
      setters = editor.table.fields.zip(arguments).map { |field, arg| "row.set_#{field.name}(#{arg});" }.join
      <<~RUST
        #{quote(editor.table.model_name)} => {
          let query = r2r_seaorm::#{table}::QueryRelation::new(connection);
          let row = if let Some(before) = change.before {
            let mut row = query.find(before.id).await.checked().map_err(DbError::from)?;
            if detach_#{table}(&row) != before { return Err(DbError::new("conflict", "This record changed outside this editor. Your edits are preserved. Refresh the list, then close and reopen it to load the saved version.")); }
            #{setters}
            row.save_in_place().await.checked().map_err(DbError::from)?; row
          } else { query.create(#{arguments.join(',')}).await.checked().map_err(DbError::from)? };
          detach_#{table}(&row)
        },
      RUST
    end
  end
end
