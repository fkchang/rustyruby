module GpuiSpike
  module DatabaseSource
    def database_source
      table = @table.name
      fields = @table.fields.map(&:name)
      extract = fields.map { |field| "#{field}: row.model.#{field}.clone()," }.join
      setters = fields.map { |field| "row.set_#{field}(draft.values.#{field}.clone());" }.join
      <<~RUST
        #[derive(Clone, Debug, PartialEq, Eq)]
        struct FormRecord { id: i64, values: FormValues }

        fn record_values(row: &r2r_seaorm::#{table}::Row<'_>) -> FormRecord {
          FormRecord { id: row.model.#{@table.primary_key.name}, values: FormValues { #{extract} } }
        }

        async fn load_records(store: &r2r_seaorm::Store, ids: Vec<i64>) -> Result<Vec<FormRecord>, DbFailure> {
          let query = r2r_seaorm::#{table}::QueryRelation::pool(store);
          let mut records = Vec::new();
          for id in ids {
            let row = query.find(id).await.checked().map_err(|error| DbFailure::database(error, Some(id), 0))?;
            records.push(record_values(&row));
          }
          Ok(records)
        }

        async fn save_records(store: &r2r_seaorm::Store, drafts: Vec<FormRecord>) -> Result<Vec<FormRecord>, DbFailure> {
          let lease = r2r_seaorm::TransactionLease::acquire(store.runtime_state.clone())
            .map_err(|error| DbFailure::database(error, None, 0))?;
          let transaction = store.begin().await.map_err(|error| DbFailure::database(error, None, 0))?;
          let state = std::rc::Rc::new(r2r_seaorm::TransactionState::new());
          lease.bind(state.clone());
          let mut saved = Vec::new();
          let outcome: Result<(), DbFailure> = async {
            let query = r2r_seaorm::#{table}::QueryRelation::new(r2r_seaorm::Connection::Transaction(&transaction, state.clone()));
            for draft in drafts {
              let mut row = query.find(draft.id).await.checked()
                .map_err(|error| DbFailure::database(error, Some(draft.id), saved.len()))?;
              #{setters}
              row.save_in_place().await.checked()
                .map_err(|error| DbFailure::database(error, Some(draft.id), saved.len()))?;
              saved.push(record_values(&row));
            }
            Ok(())
          }.await;
          if let Err(mut failure) = outcome {
            match r2r_seaorm::rollback(transaction).await {
              Ok(()) => failure.rolled_back = true,
              Err(error) => failure.message.push_str(&format!("; rollback failed: {}", error.message)),
            }
            return Err(failure);
          }
          r2r_seaorm::commit(transaction).await.map_err(|error| DbFailure::database(error, None, saved.len()))?;
          Ok(saved)
        }
      RUST
    end
  end
end
