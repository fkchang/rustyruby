mod tests {
    use super::*;

    #[tokio::test]
    async fn rename_only_the_selected_book_and_refresh_search() -> toasty::Result<()> {
        let mut db = open_board(":memory:").await?;
        for _ in 0..2 {
            store_add_book(&mut db, "Same".into()).await?;
        }
        let pair = Book::all()
            .filter(Book::fields().title().eq("Same"))
            .exec(&mut db)
            .await?;
        assert_eq!(pair.len(), 2);
        let id = pair[1].id;
        store_finish_book(&mut db, id).await?;
        for invalid in ["  ".into(), "é".repeat(121)] {
            assert!(!store_rename_book(&mut db, id, invalid).await?.is_empty());
            let saved = Book::get_by_id(&mut db, id).await?;
            assert_eq!(
                (saved.title.as_str(), saved.search_title.as_str()),
                ("Same", "same")
            );
        }
        assert!(
            !store_rename_book(&mut db, 0, "Missing".into())
                .await?
                .is_empty()
        );
        let title = "É".repeat(120);
        assert!(
            store_rename_book(&mut db, id, format!("  {title} "))
                .await?
                .is_empty()
        );
        let saved = Book::get_by_id(&mut db, id).await?;
        assert_eq!(saved.title, title);
        assert_eq!(saved.search_title, title.to_lowercase());
        assert!(saved.read);
        assert_eq!(saved.author_id, pair[1].author_id);
        assert_eq!(Book::get_by_id(&mut db, pair[0].id).await?.title, "Same");
        Ok(())
    }

    #[tokio::test]
    async fn upgrade_existing_catalog_and_load_both_directions() -> toasty::Result<()> {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("library.sqlite3");
        let path = file.to_str().unwrap();
        let mut db = Db::builder()
            .models(toasty::models!(crate::*))
            .connect(&format!("sqlite:{path}"))
            .await?;
        MigrationSet::new(&FILES[..1]).apply(&db).await?;
        toasty::sql::statement("INSERT INTO books (title, search_title, author_id, year) VALUES ('Test', 'test', 2, 2000)")
            .exec(&mut db).await?;
        drop(db);

        let mut db = open_board(path).await?;
        let books = Book::all()
            .filter(Book::fields().read().eq(false))
            .include(Book::fields().author())
            .order_by(Book::fields().year().desc())
            .limit(2)
            .exec(&mut db)
            .await?;
        assert_eq!(books.len(), 2);
        assert_eq!(books[0].title, "Test");
        assert_eq!(books[0].author.get().name, "Octavia E. Butler");
        assert_eq!(books[1].title, "Kindred");
        store_finish_book(&mut db, books[0].id).await?;
        store_add_book(&mut db, "Earthsea".into()).await?;
        drop(db);

        let mut db = open_board(path).await?;
        let authors = Author::all()
            .include(Author::fields().books())
            .order_by(Author::fields().id().asc())
            .exec(&mut db)
            .await?;
        assert_eq!(authors.len(), 2);
        assert_eq!(authors[0].books.get().len(), 3);
        assert!(
            authors[1]
                .books
                .get()
                .iter()
                .any(|book| book.title == "Test" && book.read)
        );
        toasty::sql::statement("UPDATE __toasty_migrations SET name='other' WHERE id=1")
            .exec(&mut db)
            .await?;
        drop(db);
        assert!(open_board(path).await.is_err());
        Ok(())
    }
}
