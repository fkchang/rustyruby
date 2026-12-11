#[cfg(test)]
mod contact_tests {
    const CONTACT_SEED: &str = "INSERT INTO contacts(name,email,notifications) VALUES ('Ada Lovelace','ada@example.test',1), ('Grace Hopper','grace@example.test',0);";
    use super::{support::*, Intent, Values, Value, spec, valid_email};
    use gpui_kit::TestAppContext;
    use gpui_kit::test::TestWindowExt;

    #[test]
    fn practical_email_and_name_validation() {
        for email in ["ada@example.test", "first.last+tag@example.co.uk"] { assert!(valid_email(email)); }
        for email in ["", "a", "@example.test", "a@@example.test", "a@localhost", "a@-bad.test", "a b@example.test", "a..b@example.test"] { assert!(!valid_email(email), "{email}"); }
        let mut values = Values::defaults(spec("Contact"));
        values.0.insert("name", Value::Text("   ".into()));
        values.0.insert("email", Value::Text("a@example.test".into()));
        assert!(!values.valid(spec("Contact")));
    }

    #[gpui_kit::test]
    fn search_dedup_create_update_and_revert(cx: &mut TestAppContext) {
        let fixture = Fixture::new(CONTACT_SEED);
        let (app, cx) = start(cx, &fixture);
        edit(cx, "search", "GRACE");
        cx.update(|_, cx| assert_eq!(app.read(cx).filtered(cx).iter().map(|r| r.id).collect::<Vec<_>>(), [2]));
        open(&app, cx, "Contact", 2); open(&app, cx, "Contact", 2);
        cx.update(|_, cx| assert_eq!(app.read(cx).editors.len(), 1));
        edit(cx, "name", "Unsaved name"); click(cx, "revert-record");
        cx.update(|_, cx| assert_eq!(app.read(cx).active_editor().unwrap().view.read(cx).values().text("name"), "Grace Hopper"));
        click(cx, "new-record"); click(cx, "save-record");
        cx.update(|_, cx| {
            let app = app.read(cx);
            assert!(app.error); assert!(!app.busy);
            assert!(!app.active_editor().unwrap().view.read(cx).errors.get("name").unwrap().is_empty());
        });
        edit(cx, "name", "  Matz  "); edit(cx, "email", " MATZ@example.test ");
        click(cx, "save-record"); settle(&app, cx);
        cx.update(|_, cx| {
            let app = app.read(cx); let editor = app.active_editor().unwrap();
            assert!(!editor.dirty(cx)); assert_eq!(editor.baseline.as_ref().unwrap().id, 3);
            assert_eq!(editor.view.read(cx).values().text("email"), "matz@example.test");
        });
        edit(cx, "name", "Matz Updated");
        cx.update(|window, cx| window.press("cmd-s", cx)); settle(&app, cx);
        assert_eq!(fixture.read("contacts"), r#"[[1, "Ada Lovelace", "ada@example.test", 1], [2, "Grace Hopper", "grace@example.test", 0], [3, "Matz Updated", "matz@example.test", 0]]"#);
        click(cx, "close-editor");
        assert!(!cx.has_pending_prompt());
        open(&app, cx, "Contact", 3);
        cx.update(|_, cx| assert_eq!(app.read(cx).active_editor().unwrap().view.read(cx).values().text("name"), "Matz Updated"));
    }

    #[gpui_kit::test]
    fn closing_dirty_tab_cancel_discard_and_save(cx: &mut TestAppContext) {
        let fixture = Fixture::new(CONTACT_SEED);
        let original = fixture.read("contacts");
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Contact", 1); edit(cx, "name", "Draft");
        cx.update(|window, cx| window.press("cmd-w", cx)); cx.run_until_parked();
        answer(&app, cx, "Cancel");
        cx.update(|_, cx| assert_eq!(app.read(cx).active_editor().unwrap().view.read(cx).values().text("name"), "Draft"));
        click(cx, "close-editor"); answer(&app, cx, "Discard");
        cx.update(|_, cx| assert!(app.read(cx).editors.is_empty()));
        assert_eq!(fixture.read("contacts"), original);
        open(&app, cx, "Contact", 1); edit(cx, "name", "Saved on close");
        click(cx, "close-editor"); answer(&app, cx, "Save");
        cx.update(|_, cx| assert!(app.read(cx).editors.is_empty()));
        assert!(fixture.read("contacts").contains("Saved on close"));
    }

    #[gpui_kit::test]
    fn failed_close_save_keeps_draft_and_tab_open(cx: &mut TestAppContext) {
        let fixture = Fixture::new(CONTACT_SEED);
        let original = fixture.read("contacts");
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Contact", 1); edit(cx, "email", "grace@example.test");
        click(cx, "close-editor"); answer(&app, cx, "Save");
        cx.update(|_, cx| {
            let app = app.read(cx);
            assert_eq!(app.editors.len(), 1); assert!(app.error);
            assert_eq!(app.active_editor().unwrap().view.read(cx).values().text("email"), "grace@example.test");
            assert!(app.active_editor().unwrap().dirty(cx)); assert!(!app.exit_ready);
        });
        assert_eq!(fixture.read("contacts"), original);
    }

    #[gpui_kit::test]
    fn quit_cancel_then_save_all_is_atomic_and_preserves_failed_edits(cx: &mut TestAppContext) {
        let fixture = Fixture::new(CONTACT_SEED);
        let original = fixture.read("contacts");
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Contact", 1); edit(cx, "name", "Ada edited"); edit(cx, "email", "shared@example.test");
        open(&app, cx, "Contact", 2); edit(cx, "name", "Grace edited"); edit(cx, "email", "shared@example.test");
        cx.update(|window, cx| window.press("cmd-q", cx)); cx.run_until_parked();
        answer(&app, cx, "Cancel");
        cx.update(|_, cx| assert!(!app.read(cx).exit_ready));
        cx.update(|window, cx| window.press("cmd-q", cx)); cx.run_until_parked();
        answer(&app, cx, "Save");
        assert_eq!(fixture.read("contacts"), original);
        cx.update(|_, cx| {
            let app = app.read(cx); assert!(!app.exit_ready); assert_eq!(app.editors.len(), 2);
            assert!(app.editors.iter().all(|editor| editor.dirty(cx)));
        });
        edit(cx, "email", "grace.new@example.test");
        cx.update(|window, cx| window.press("cmd-q", cx)); cx.run_until_parked();
        answer(&app, cx, "Save");
        cx.update(|_, cx| { assert!(app.read(cx).exit_ready); assert!(app.read(cx).editors.iter().all(|e| !e.dirty(cx))); });
        assert_eq!(fixture.read("contacts"), r#"[[1, "Ada edited", "shared@example.test", 1], [2, "Grace edited", "grace.new@example.test", 0]]"#);
    }

    #[gpui_kit::test]
    fn quit_discard_does_not_persist_and_invalid_save_cannot_quit(cx: &mut TestAppContext) {
        let fixture = Fixture::new("");
        let (app, cx) = start(cx, &fixture);
        click(cx, "new-record"); edit(cx, "email", "invalid");
        cx.update(|window, cx| app.update(cx, |app, cx| app.request_intent(Intent::Quit, window, cx)));
        answer(&app, cx, "Save");
        cx.update(|_, cx| { assert!(!app.read(cx).exit_ready); assert!(app.read(cx).error); });
        cx.update(|window, cx| app.update(cx, |app, cx| app.request_intent(Intent::Quit, window, cx)));
        answer(&app, cx, "Discard");
        cx.update(|_, cx| assert!(app.read(cx).exit_ready));
        assert_eq!(fixture.read("contacts"), "[]");
    }

    #[gpui_kit::test]
    fn quit_during_save_waits_for_commit(cx: &mut TestAppContext) {
        let fixture = Fixture::new(CONTACT_SEED);
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Contact", 1); edit(cx, "name", "Before quit");
        cx.update(|window, cx| app.update(cx, |app, cx| {
            app.save_active(window, cx);
            assert!(app.busy);
            app.request_intent(Intent::Quit, window, cx);
            assert!(!app.exit_ready); assert!(app.quit_requested);
        }));
        settle(&app, cx);
        cx.update(|_, cx| assert!(app.read(cx).exit_ready));
        assert!(fixture.read("contacts").contains("Before quit"));
    }

    #[gpui_kit::test]
    fn external_changes_are_not_silently_overwritten(cx: &mut TestAppContext) {
        let fixture = Fixture::new(CONTACT_SEED);
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Contact", 1); edit(cx, "name", "My edit");
        fixture.sql("UPDATE contacts SET name='External edit' WHERE id=1;");
        click(cx, "save-record"); settle(&app, cx);
        cx.update(|_, cx| {
            let app = app.read(cx); assert!(app.error); assert!(app.status.contains("outside this editor"));
            assert_eq!(app.active_editor().unwrap().view.read(cx).values().text("name"), "My edit");
        });
        assert!(fixture.read("contacts").contains("External edit"));
        click(cx, "refresh-list"); settle(&app, cx);
        click(cx, "close-editor"); answer(&app, cx, "Discard");
        open(&app, cx, "Contact", 1);
        cx.update(|_, cx| assert_eq!(app.read(cx).active_editor().unwrap().view.read(cx).values().text("name"), "External edit"));
    }

    #[gpui_kit::test]
    fn window_close_uses_the_same_unsaved_guard(cx: &mut TestAppContext) {
        let fixture = Fixture::new(CONTACT_SEED);
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Contact", 1); edit(cx, "name", "Still editing");
        assert!(!cx.simulate_close());
        answer(&app, cx, "Cancel");
        cx.update(|_, cx| assert!(!app.read(cx).exit_ready));
        assert!(!cx.simulate_close());
        answer(&app, cx, "Save");
        cx.update(|_, cx| assert!(app.read(cx).exit_ready));
        assert!(fixture.read("contacts").contains("Still editing"));
    }

    #[gpui_kit::test]
    fn loading_error_can_retry_after_database_is_restored(cx: &mut TestAppContext) {
        let fixture = Fixture::new("");
        let backup = fixture.0.join("held.sqlite");
        std::fs::rename(fixture.path(), &backup).unwrap();
        // Existing files are never silently initialized or migrated.
        std::fs::write(fixture.path(), b"").unwrap();
        let (app, cx) = start(cx, &fixture);
        cx.update(|_, cx| { assert!(!app.read(cx).loaded); assert!(app.read(cx).error); });
        std::fs::remove_file(fixture.path()).unwrap();
        std::fs::rename(backup, fixture.path()).unwrap();
        click(cx, "retry-load"); settle(&app, cx);
        cx.update(|_, cx| { assert!(app.read(cx).loaded); assert!(app.read(cx).records.is_empty()); });
    }
}
