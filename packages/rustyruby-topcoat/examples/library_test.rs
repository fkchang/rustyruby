mod tests {
    use super::*;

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
