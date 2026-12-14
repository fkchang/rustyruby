mod tests {
    use super::*;

    async fn search(db: &mut Db, term: &str) -> toasty::Result<Vec<Task>> {
        Task::all()
            .filter(
                Task::fields()
                    .search_title()
                    .like_with_escape(search_pattern(term), '!'),
            )
            .order_by(Task::fields().id().asc())
            .exec(db)
            .await
    }

    #[tokio::test]
    async fn preserve_legacy_tasks() -> toasty::Result<()> {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("legacy.sqlite3");
        let path = file.to_str().unwrap();
        let mut db = Db::builder()
            .models(toasty::models!(crate::*))
            .connect(&format!("sqlite:{path}"))
            .await?;
        const LEGACY: MigrationSet = MigrationSet::new(&[MigrationFile::new(
            1,
            "001_tasks.sql",
            include_str!("001_tasks.sql"),
        )]);
        LEGACY.apply(&db).await?;
        store_create_task(&mut db, "Legacy row".into()).await?;
        drop(db);
        let mut db = open_board(path).await?;
        assert_eq!(search(&mut db, "legacy").await?[0].id, 58);
        assert_eq!(search(&mut db, "").await?.len(), 6);
        Ok(())
    }

    #[tokio::test]
    async fn migrate_and_reopen_without_reseeding() -> toasty::Result<()> {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("test board.sqlite3");
        let path = file.to_str().unwrap();
        let mut db = open_board(path).await?;
        assert_eq!(search(&mut db, "").await?.len(), 5);
        let title = "Café 50%_!";
        for _ in 0..2 {
            assert!(
                store_create_task(&mut db, format!("  {title} "))
                    .await?
                    .is_empty()
            );
        }
        let rows = search(&mut db, "CAFÉ").await?;
        assert_eq!(rows.len(), 2);
        assert_ne!(rows[0].id, rows[1].id);
        for _ in 0..2 {
            assert!(store_complete_task(&mut db, rows[1].id).await?.is_empty());
        }
        drop(db);

        let mut db = open_board(path).await?;
        assert_eq!(search(&mut db, "  ").await?.len(), 7);
        for term in ["%", "_", "!", "50%_!"] {
            let found = search(&mut db, term).await?;
            assert_eq!(found.len(), 2);
            assert_eq!(found[0].status, "To do");
            assert_eq!(found[1].title, title);
            assert_eq!(found[1].id, rows[1].id);
            assert_eq!(found[1].status, "Done");
        }
        Ok(())
    }

    #[tokio::test]
    async fn reject_invalid_writes() -> toasty::Result<()> {
        let mut db = open_board(":memory:").await?;
        for invalid in ["  ".into(), "é".repeat(100 + 1)] {
            assert!(!store_create_task(&mut db, invalid).await?.is_empty());
        }
        assert!(!store_complete_task(&mut db, 0).await?.is_empty());
        assert_eq!(search(&mut db, "").await?.len(), 5);
        assert!(
            store_create_task(&mut db, "é".repeat(100))
                .await?
                .is_empty()
        );
        Ok(())
    }
}
