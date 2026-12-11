#[cfg(test)]
mod seaorm_cancellation {
    use super::r2r_seaorm::{users::QueryRelation, Store, Transaction,
        TransactionLease, TransactionState};
    use std::{cell::Cell, rc::Rc};

    #[test]
    fn dropping_transaction_after_insert_rolls_back() {
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all().build().unwrap();
        runtime.block_on(async {
            let path = format!("/tmp/rustyruby-seaorm/cancel-{}.sqlite", std::process::id());
            let url = format!("sqlite://{path}?mode=rwc");
            let store = Rc::new(Store::open(url.clone()).await.unwrap());
            assert!(store.install_schema(&[
                "CREATE TABLE users (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE, active BOOLEAN NOT NULL)"
            ]).await.ok());

            let inserted_id = Rc::new(Cell::new(0));
            let local = tokio::task::LocalSet::new();
            local.run_until(async {
                let task_store = Rc::clone(&store);
                let ready = Rc::clone(&inserted_id);
                let task = tokio::task::spawn_local(async move {
                    let lease = TransactionLease::acquire(task_store.runtime_state.clone()).unwrap();
                    let transaction = task_store.begin().await.unwrap();
                    let state = Rc::new(TransactionState::new());
                    lease.bind(state.clone());
                    let tx = Transaction {
                        db: &transaction,
                        state,
                    };
                    let created = QueryRelation::transaction(&tx)
                        .create("cancelled".to_owned(), true).await;
                    ready.set(created.checked().unwrap().model.id);
                    std::future::pending::<()>().await;
                    transaction.commit().await.unwrap();
                });
                while inserted_id.get() == 0 {
                    tokio::task::yield_now().await;
                }
                task.abort();
                assert!(task.await.unwrap_err().is_cancelled());
            }).await;

            assert!(!store.runtime_state.active_transaction.get());
            assert!(store.runtime_state.transaction_state.borrow().is_none());
            assert!(QueryRelation::pool(&store).find(inserted_id.get()).await.not_found());
            Rc::try_unwrap(store).ok().expect("task released store").close().await.unwrap();
            let reopened = Store::open(url).await.unwrap();
            assert!(QueryRelation::pool(&reopened).find(inserted_id.get()).await.not_found());
            reopened.close().await.unwrap();
        });
    }
}
