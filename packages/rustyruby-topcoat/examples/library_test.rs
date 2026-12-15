mod tests {
    use super::*;

    async fn filtered_page(
        db: &mut Db,
        read: Option<bool>,
        number: usize,
        order: toasty::stmt::OrderByExpr,
    ) -> toasty::Result<(Vec<Book>, usize, usize)> {
        let base = Book::all().filter(
            Book::fields()
                .search_title()
                .like_with_escape(search_pattern("serial"), '!'),
        );
        let filtered = match read {
            Some(value) => base.filter(Book::fields().read().eq(value)),
            None => base,
        };
        Ok(fetch_page!(
            db,
            filtered,
            |rows| {
                rows.include(Book::fields().author())
                    .order_by(order)
                    .order_by(Book::fields().id().asc())
            },
            number,
            2,
        ))
    }

    async fn unread_page(
        db: &mut Db,
        number: usize,
        order: toasty::stmt::OrderByExpr,
    ) -> toasty::Result<(Vec<Book>, usize, usize)> {
        filtered_page(db, Some(false), number, order).await
    }

    #[tokio::test]
    async fn bulk_changes_only_confirmed_rows_and_rejects_stale_pages() -> toasty::Result<()> {
        let mut db = open_board(":memory:").await?;
        for title in ["Serial C", "Serial A", "Serial B"] {
            store_add_book(&mut db, title.into()).await?;
        }
        let order = || Book::fields().search_title().asc();
        let (rows, _, _) = unread_page(&mut db, 1, order()).await?;
        let ids: Vec<_> = rows.iter().map(|row| row.id).collect();
        async fn apply(
            db: &mut Db,
            ids: Vec<u32>,
            mask: u64,
            page: usize,
        ) -> toasty::Result<String> {
            store_bulk_reading_list(
                db,
                ids,
                mask,
                true,
                "serial".into(),
                "unread".into(),
                "title_asc".into(),
                page,
            )
            .await
        }
        for (snapshot, mask, page) in [
            (ids.clone(), 0, 1),
            (ids.clone(), 4, 1),
            (ids.clone(), 1, 0),
            (ids.clone(), 1, 2),
            (vec![ids[0], ids[0]], 3, 1),
            (vec![ids[0], 999], 3, 1),
        ] {
            assert!(!apply(&mut db, snapshot, mask, page).await?.is_empty());
        }
        assert!(
            unread_page(&mut db, 1, order())
                .await?
                .0
                .iter()
                .all(|row| !row.read)
        );
        // A second tab changes the order between selection and confirmation.
        store_rename_book(&mut db, ids[1], "Serial Z".into()).await?;
        assert!(!apply(&mut db, ids.clone(), 3, 1).await?.is_empty());
        assert!(!Book::get_by_id(&mut db, ids[0]).await?.read);
        assert!(!Book::get_by_id(&mut db, ids[1]).await?.read);
        let (current, _, _) = unread_page(&mut db, 1, order()).await?;
        let snapshot = current.iter().map(|book| book.id).collect();
        assert!(apply(&mut db, snapshot, 2, 1).await?.is_empty());
        assert!(!Book::get_by_id(&mut db, current[0].id).await?.read);
        assert!(Book::get_by_id(&mut db, current[1].id).await?.read);
        assert!(!Book::get_by_id(&mut db, ids[1]).await?.read);
        Ok(())
    }

    #[tokio::test]
    async fn apply_read_filter_before_counting_and_slicing_search_results() -> toasty::Result<()> {
        let mut db = open_board(":memory:").await?;
        for title in ["Serial C", "Serial B", "Serial A"] {
            store_add_book(&mut db, title.into()).await?;
        }
        let order = || Book::fields().search_title().asc();
        let (all, _, pages) = filtered_page(&mut db, None, 1, order()).await?;
        assert_eq!(pages, 2);
        assert_eq!(all[0].title, "Serial A");
        store_finish_book(&mut db, all[0].id).await?;
        let (unread, page, pages) = unread_page(&mut db, 2, order()).await?;
        assert_eq!((page, pages, unread.len()), (1, 1, 2));
        assert_eq!(unread[0].title, "Serial B");
        let (read, _, _) = filtered_page(&mut db, Some(true), 1, order()).await?;
        assert_eq!(read.len(), 1);
        assert_eq!(read[0].id, all[0].id);
        store_rename_book(&mut db, read[0].id, "Another title".into()).await?;
        let (read, _, _) = filtered_page(&mut db, Some(true), 1, order()).await?;
        assert!(read.is_empty());
        let (all, _, pages) = filtered_page(&mut db, None, 1, order()).await?;
        assert_eq!((pages, all.len()), (1, 2));
        Ok(())
    }

    #[tokio::test]
    async fn title_order_uses_folded_titles_then_stable_ids() -> toasty::Result<()> {
        let mut db = open_board(":memory:").await?;
        for title in ["serial Beta", "Serial alpha", "SERIAL BETA"] {
            store_add_book(&mut db, title.into()).await?;
        }
        let (first, _, pages) =
            unread_page(&mut db, 1, Book::fields().search_title().asc()).await?;
        let (last, _, _) = unread_page(&mut db, 2, Book::fields().search_title().asc()).await?;
        assert_eq!(pages, 2);
        assert_eq!(first[0].title, "Serial alpha");
        assert_eq!(first[1].title, "serial Beta");
        assert_eq!(last[0].title, "SERIAL BETA");
        let (descending, _, _) =
            unread_page(&mut db, 1, Book::fields().search_title().desc()).await?;
        assert_eq!(descending[0].id, first[1].id);
        assert_eq!(descending[1].id, last[0].id);
        store_rename_book(&mut db, last[0].id, "Serial A".into()).await?;
        let (updated, _, _) = unread_page(&mut db, 1, Book::fields().search_title().asc()).await?;
        assert_eq!(updated[0].id, last[0].id);
        Ok(())
    }

    #[tokio::test]
    async fn clamp_filtered_pages_after_edits_and_break_ties_by_id() -> toasty::Result<()> {
        let mut db = open_board(":memory:").await?;
        let (empty, current, pages) =
            unread_page(&mut db, usize::MAX, Book::fields().year().desc()).await?;
        assert!(empty.is_empty());
        assert_eq!((current, pages), (1, 1));
        for title in ["Serial C", "Serial A", "Serial B"] {
            store_add_book(&mut db, title.into()).await?;
        }
        let (first, current, pages) = unread_page(&mut db, 0, Book::fields().year().desc()).await?;
        assert_eq!((current, pages), (1, 2));
        assert_eq!(
            first.iter().map(|b| b.title.as_str()).collect::<Vec<_>>(),
            ["Serial C", "Serial A"]
        );
        let (last, current, pages) =
            unread_page(&mut db, usize::MAX, Book::fields().year().desc()).await?;
        assert_eq!((current, pages), (2, 2));
        assert_eq!(last.len(), 1);
        assert_eq!(last[0].title, "Serial B");
        assert_eq!(last[0].author.get().name, "Ursula K. Le Guin");
        store_rename_book(&mut db, last[0].id, "Different".into()).await?;
        let (remaining, current, pages) =
            unread_page(&mut db, 2, Book::fields().year().desc()).await?;
        assert_eq!((current, pages), (1, 1));
        assert_eq!(remaining.len(), 2);
        assert_eq!(remaining[0].id, first[0].id);
        assert_eq!(remaining[1].id, first[1].id);
        Ok(())
    }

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
