// Generated from the shared CrewMember resource.
mod tests {
    use super::*;

    async fn save(db: &mut Db, values: &[&str]) -> toasty::Result<String> {
        let before = CrewMember::get_by_id(db, 1).await?;
        store_save_member(
            db,
            1,
            values[0].to_string(),
            values[1].to_string(),
            values[2].to_string(),
            values[3].to_string(),
            before.name.to_string(),
            before.role.to_string(),
            before.department.to_string(),
            before.hours.to_string(),
        )
        .await
    }

    #[tokio::test]
    async fn validation_is_atomic_and_integers_are_canonical() -> toasty::Result<()> {
        let mut db = open_board(":memory:").await?;
        let valid = ["Updated", "Updated", "Updated", "21"];
        let mut draft = valid;
        draft[0] = "  ";
        assert!(!save(&mut db, &draft).await?.is_empty());
        let mut draft = valid;
        draft[1] = "  ";
        assert!(!save(&mut db, &draft).await?.is_empty());
        let mut draft = valid;
        draft[2] = "  ";
        assert!(!save(&mut db, &draft).await?.is_empty());
        let mut draft = valid;
        draft[3] = "  ";
        assert!(!save(&mut db, &draft).await?.is_empty());
        for invalid in ["", "-1", "-0", "+1", "02", "1.5", "2h", "9223372036854775808"] {
            draft[3] = invalid;
            assert!(!save(&mut db, &draft).await?.is_empty());
        }
        let original = CrewMember::get_by_id(&mut db, 1).await?;
        assert_eq!(original.name, "Ada");
        assert_eq!(original.role, "Engineer");
        assert_eq!(original.department, "Engineering");
        assert_eq!(original.hours, 12);
        for value in [0, i64::MAX] {
            let text = value.to_string();
            let mut draft = valid;
            draft[3] = &text;
            assert!(save(&mut db, &draft).await?.is_empty());
            assert_eq!(CrewMember::get_by_id(&mut db, 1).await?.hours, value);
        }
        Ok(())
    }

    #[tokio::test]
    async fn save_and_reopen_records() -> toasty::Result<()> {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("records.sqlite3");
        let path = file.to_str().unwrap();
        let mut db = open_board(path).await?;
        let values = [" Updated ", " Updated ", " Updated ", " 21 "];
        assert!(save(&mut db, &values).await?.is_empty());
        drop(db);
        let mut db = open_board(path).await?;
        let saved = CrewMember::get_by_id(&mut db, 1).await?;
        assert_eq!(saved.name, "Updated");
        assert_eq!(saved.search_name, "updated");
        assert_eq!(saved.role, "Updated");
        assert_eq!(saved.search_role, "updated");
        assert_eq!(saved.department, "Updated");
        assert_eq!(saved.search_department, "updated");
        assert_eq!(saved.hours, 21);
        assert_eq!(CrewMember::all().count().exec(&mut db).await?, 3);
        Ok(())
    }

    #[tokio::test]
    async fn create_and_delete_by_id_only_if_unchanged() -> toasty::Result<()> {
        let mut db = open_board(":memory:").await?;
        let before = CrewMember::all().count().exec(&mut db).await?;
        let result = store_create_member(
            &mut db,
            "Record test".into(),
            "Record test".into(),
            "Record test".into(),
            "46".into(),
        ).await?;
        assert!(result.is_empty());
        let saved = CrewMember::all().order_by(CrewMember::fields().id().desc()).first().exec(&mut db).await?.unwrap();
        let stale = store_delete_member(
            &mut db,
            saved.id,
            "Stale".to_string(),
            saved.role.to_string(),
            saved.department.to_string(),
            saved.hours.to_string(),
        ).await?;
        assert!(!stale.is_empty());
        assert_eq!(CrewMember::all().count().exec(&mut db).await?, before + 1);
        let removed = store_delete_member(
            &mut db,
            saved.id,
            saved.name.to_string(),
            saved.role.to_string(),
            saved.department.to_string(),
            saved.hours.to_string(),
        ).await?;
        assert!(removed.is_empty());
        assert_eq!(CrewMember::all().count().exec(&mut db).await?, before);
        Ok(())
    }
}
