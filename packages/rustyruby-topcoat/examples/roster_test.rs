mod tests {
    use super::*;

    #[tokio::test]
    async fn validation_is_atomic_and_hours_are_canonical() -> toasty::Result<()> {
        let mut db = open_board(":memory:").await?;
        for (name, role, hours) in [(" ", "Lead", "12"), ("Ada", " ", "4")] {
            assert!(
                !store_save_member(&mut db, 1, name.into(), role.into(), hours.into())
                    .await?
                    .is_empty()
            );
        }
        for hours in [
            "",
            " ",
            "-1",
            "-0",
            "+1",
            "02",
            "1.5",
            "2h",
            "9223372036854775808",
        ] {
            assert!(
                !store_save_member(&mut db, 1, "New".into(), "Lead".into(), hours.into())
                    .await?
                    .is_empty()
            );
        }
        let ada = CrewMember::get_by_id(&mut db, 1).await?;
        assert_eq!(
            (ada.name.as_str(), ada.role.as_str(), ada.hours),
            ("Ada", "Engineer", 12)
        );
        for hours in [0, i64::MAX] {
            assert!(
                store_save_member(&mut db, 1, "Ada".into(), "Lead".into(), hours.to_string())
                    .await?
                    .is_empty()
            );
            assert_eq!(CrewMember::get_by_id(&mut db, 1).await?.hours, hours);
        }
        Ok(())
    }

    #[tokio::test]
    async fn save_and_reopen_crew() -> toasty::Result<()> {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("crew.sqlite3");
        let path = file.to_str().unwrap();
        let mut db = open_board(path).await?;
        let rows = CrewMember::all()
            .order_by(CrewMember::fields().hours().asc())
            .exec(&mut db)
            .await?;
        assert_eq!(rows.iter().map(|r| r.hours).collect::<Vec<_>>(), [2, 7, 12]);
        assert!(
            store_save_member(
                &mut db,
                2,
                " Hopper ".into(),
                " Admiral ".into(),
                " 21 ".into()
            )
            .await?
            .is_empty()
        );
        drop(db);
        let mut db = open_board(path).await?;
        let saved = CrewMember::get_by_id(&mut db, 2).await?;
        assert_eq!(
            (saved.name.as_str(), saved.role.as_str(), saved.hours),
            ("Hopper", "Admiral", 21)
        );
        assert_eq!(
            (saved.search_name.as_str(), saved.search_role.as_str()),
            ("hopper", "admiral")
        );
        assert_eq!(CrewMember::all().count().exec(&mut db).await?, 3);
        Ok(())
    }
}
