#[cfg(test)]
mod import_tests {
    use super::{support::*, Database, Command, ImportJob, Activity, DbResult, Intent, IMPORT_REVIEW_ISSUES, IMPORT_SPEC};
    use gpui_kit::component::WindowExt;
    use gpui_kit::test::TestWindowExt;
    use std::sync::{Arc, atomic::{AtomicBool, Ordering}};

    const SEED: &str = "INSERT INTO projects(name,description) VALUES ('Alpha','First');";

    fn import(fixture: &Fixture, csv: &str, cancel_at: Option<usize>) -> (DbResult, Vec<Activity>) {
        let path = fixture.0.join("import.csv");
        std::fs::write(&path, csv).unwrap();
        let cancelled = Arc::new(AtomicBool::new(false));
        let (progress, updates) = async_channel::bounded(1);
        let flag = cancelled.clone();
        let collector = std::thread::spawn(move || {
            let mut seen = Vec::new();
            while let Ok(activity) = updates.recv_blocking() {
                let activity: Activity = activity;
                if cancel_at.is_some_and(|at| activity.current >= at) { flag.store(true, Ordering::SeqCst); }
                seen.push(activity);
            }
            seen
        });
        let database = Database::start(fixture.path()).unwrap();
        let response = database.send(Command::Import { model: "Task", path: path.to_str().unwrap().into(), job: ImportJob { cancelled, progress } }).unwrap();
        let result = response.recv_blocking().unwrap();
        (result, collector.join().unwrap())
    }

    #[test]
    fn csv_quotes_unicode_defaults_and_dates_round_trip() {
        let fixture = Fixture::new(SEED);
        let (result, progress) = import(&fixture, "project_id,title,notes,due_on\n1,Café,\"First line\nSecond, line\",2028-02-29\n", None);
        let records = result.unwrap();
        assert_eq!(records.len(), 1);
        assert_eq!(records[0].values.text("notes"), "First line\nSecond, line");
        assert_eq!(records[0].values.text("priority"), "1");
        assert_eq!(records[0].values.text("due_on"), "2028-02-29");
        assert!(fixture.read("tasks").contains("2028-02-29"));
        assert!(progress.iter().any(|item| item.current == 1 && item.total == 1));
    }

    #[test]
    fn invalid_second_date_writes_nothing() {
        let fixture = Fixture::new(SEED);
        let before = fixture.read("tasks");
        let (result, _) = import(&fixture, "project_id,title,due_on\n1,First,2028-02-29\n1,Second,2027-02-29\n", None);
        assert_eq!(result.err().unwrap().kind, "csv");
        assert_eq!(fixture.read("tasks"), before);
    }

    #[test]
    fn failed_second_insert_rolls_back_first() {
        let fixture = Fixture::new(SEED);
        let before = fixture.read("tasks");
        let (result, progress) = import(&fixture, "project_id,title\n1,First\n999,Missing project\n", None);
        assert!(result.is_err());
        assert!(progress.iter().any(|item| item.current == 1));
        assert_eq!(fixture.read("tasks"), before);
    }

    #[test]
    fn cancellation_after_writes_rolls_back_every_row() {
        let fixture = Fixture::new(SEED);
        let before = fixture.read("tasks");
        let mut csv = String::from("project_id,title\n");
        for n in 0..100 { csv.push_str(&format!("1,Task {n}\n")); }
        let (result, progress) = import(&fixture, &csv, Some(2));
        assert_eq!(result.err().unwrap().kind, "cancelled");
        assert!(progress.iter().any(|item| item.current >= 2));
        assert_eq!(fixture.read("tasks"), before);
    }

    #[gpui_kit::test]
    fn picker_import_respects_app_configuration(cx: &mut gpui_kit::TestAppContext) {
        let fixture = Fixture::new(SEED);
        let path = fixture.0.join("import.csv");
        std::fs::write(&path, "project_id,title,due_on\n1,Imported,2026-12-31\n").unwrap();
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Project", 1);
        edit(cx, "name", "Unsaved project");
        click(cx, "import-csv");
        assert!(cx.did_prompt_for_paths());
        cx.simulate_path_prompt_response(|options| {
            assert!(options.files); assert!(!options.directories); assert!(!options.multiple);
            None
        });
        cx.run_until_parked();
        cx.update(|_, cx| assert!(!app.read(cx).picking_file));
        let before = fixture.read("tasks");
        pick_csv(cx, &path);
        settle(&app, cx);
        let review_enabled = IMPORT_SPEC.unwrap().review_dialog;
        cx.update(|window, cx| assert_eq!(window.has_active_dialog(cx), review_enabled));
        if review_enabled {
            assert_eq!(fixture.read("tasks"), before);
            click(cx, "dialog-confirm");
            settle(&app, cx);
        }
        cx.update(|_, cx| {
            let app = app.read(cx);
            assert!(!app.error, "{}", app.status);
            assert_eq!(app.activity.percent(), 100.0);
            assert!(!app.activity.running);
            assert_eq!(app.active_editor().unwrap().view.read(cx).values().text("name"), "Unsaved project");
            assert!(app.records.iter().any(|row| row.model == "Task" && row.values.text("title") == "Imported"));
        });
        assert!(!fixture.read("projects").contains("Unsaved project"));
    }

    fn pick_csv(cx: &mut gpui_kit::VisualTestContext, path: &std::path::Path) {
        click(cx, "import-csv");
        cx.simulate_path_prompt_response(|_| Some(vec![path.to_owned()]));
        cx.run_until_parked();
    }

    #[gpui_kit::test]
    fn confirmation_imports_the_reviewed_snapshot_once(cx: &mut gpui_kit::TestAppContext) {
        let fixture = Fixture::new(SEED);
        let before = fixture.read("tasks");
        let path = fixture.0.join("import.csv");
        let long_title = "界".repeat(100);
        let csv = format!("project_id,title\n1,{long_title}\n1,Second\n1,Third\n1,Fourth\n1,Fifth\n1,Sixth\n");
        std::fs::write(&path, csv).unwrap();
        let (app, cx) = start(cx, &fixture);
        pick_csv(cx, &path);
        settle(&app, cx);
        let dialog = cx.update(|_, cx| {
            let review = app.read(cx).review.as_ref().unwrap();
            let preview = review.result.preview();
            assert_eq!(preview.summary, "6 CSV records");
            assert_eq!(preview.rows.len(), 5);
            assert!(preview.rows[0].contains(&format!("{}…", "界".repeat(80))));
            assert!(!preview.rows[0].contains(&long_title));
            review.id
        });
        assert_eq!(fixture.read("tasks"), before);
        std::fs::write(&path, "project_id,title\n1,Changed after review\n").unwrap();
        click(cx, "dialog-confirm");
        cx.update(|window, cx| app.update(cx, |app, cx| app.confirm_import_review(dialog, window, cx)));
        settle(&app, cx);
        cx.update(|window, cx| {
            assert!(!window.has_active_dialog(cx));
            let imported: Vec<_> = app.read(cx).records.iter().filter(|row| row.model == "Task").collect();
            assert_eq!(imported.len(), 6);
            assert!(imported.iter().any(|row| row.values.text("title") == long_title));
        });
        let persisted = fixture.read("tasks");
        assert!(persisted.contains(&"\\u754c".repeat(100)));
        assert!(persisted.contains("Sixth"));
        assert!(!persisted.contains("Changed after review"));
    }

    #[gpui_kit::test]
    fn invalid_review_blocks_confirmation_and_caps_issues(cx: &mut gpui_kit::TestAppContext) {
        let fixture = Fixture::new(SEED);
        let before = fixture.read("tasks");
        let path = fixture.0.join("import.csv");
        let mut csv = String::from("project_id,title,due_on\n1,Valid,2028-02-29\n1,Bad date,2027-02-29\n");
        for n in 0..12 { csv.push_str(&format!("999,Missing project {n},2028-02-29\n")); }
        std::fs::write(&path, csv).unwrap();
        let (app, cx) = start(cx, &fixture);
        pick_csv(cx, &path);
        settle(&app, cx);
        let dialog = cx.update(|_, cx| {
            let review = app.read(cx).review.as_ref().unwrap();
            assert!(!review.result.valid());
            assert_eq!(review.result.issues.len(), IMPORT_REVIEW_ISSUES);
            assert_eq!(review.result.issue_count, 13);
            assert!(review.result.validation_message().contains("5 additional issues"));
            review.id
        });
        click(cx, "dialog-confirm");
        cx.update(|window, cx| {
            window.press("enter", cx);
            app.update(cx, |app, cx| app.confirm_import_review(dialog, window, cx));
        });
        settle(&app, cx);
        cx.update(|window, cx| {
            assert!(window.has_active_dialog(cx));
            assert!(app.read(cx).review.is_some());
            window.press("escape", cx);
        });
        cx.run_until_parked();
        assert_eq!(fixture.read("tasks"), before);
    }

    #[gpui_kit::test]
    fn dismissing_review_preserves_draft_and_restores_focus(cx: &mut gpui_kit::TestAppContext) {
        let fixture = Fixture::new(SEED);
        let before = fixture.read("tasks");
        let path = fixture.0.join("import.csv");
        std::fs::write(&path, "project_id,title\n1,Reviewed\n").unwrap();
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Project", 1);
        edit(cx, "name", "Unsaved project");
        for button in [None, Some("Cancel"), Some("Close")] {
            let focus = cx.update(|window, cx| {
                let focus = window.focused(cx).unwrap();
                window.press("cmd-i", cx);
                focus
            });
            cx.run_until_parked();
            cx.simulate_path_prompt_response(|_| Some(vec![path.clone()]));
            settle(&app, cx);
            cx.update(|window, cx| {
                assert!(window.has_active_dialog(cx));
                assert!(!focus.is_focused(window));
            });
            if let Some(label) = button {
                let point = cx.update(|window, _| window.within("dialog").find_by_label(label).bounds().center());
                cx.simulate_click(point, gpui_kit::Modifiers::default());
            } else { cx.update(|window, cx| window.press("escape", cx)); }
            settle(&app, cx);
            cx.update(|window, cx| {
                assert!(!window.has_active_dialog(cx));
                assert!(focus.is_focused(window));
                let app = app.read(cx);
                assert!(app.review.is_none());
                assert_eq!(app.active_editor().unwrap().view.read(cx).values().text("name"), "Unsaved project");
            });
        }
        assert_eq!(fixture.read("tasks"), before);
        assert!(!fixture.read("projects").contains("Unsaved project"));
    }

    #[gpui_kit::test]
    fn review_commit_rolls_back_when_a_reference_disappears(cx: &mut gpui_kit::TestAppContext) {
        let fixture = Fixture::new(SEED);
        fixture.sql("INSERT INTO projects(name,description) VALUES ('Beta','Second');");
        let before = fixture.read("tasks");
        let path = fixture.0.join("import.csv");
        std::fs::write(&path, "project_id,title\n1,First\n2,Second\n").unwrap();
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Project", 1);
        edit(cx, "name", "Unsaved project");
        pick_csv(cx, &path);
        settle(&app, cx);
        cx.update(|_, cx| assert!(app.read(cx).review.as_ref().unwrap().result.valid()));
        fixture.sql("DELETE FROM projects WHERE id=2;");
        click(cx, "dialog-confirm");
        settle(&app, cx);
        cx.update(|_, cx| {
            let app = app.read(cx);
            assert!(app.error);
            assert_eq!(app.active_editor().unwrap().view.read(cx).values().text("name"), "Unsaved project");
        });
        assert_eq!(fixture.read("tasks"), before);
    }

    #[gpui_kit::test]
    fn quitting_during_preparation_or_review_protects_unsaved_drafts(cx: &mut gpui_kit::TestAppContext) {
        let fixture = Fixture::new(SEED);
        let before = fixture.read("tasks");
        let path = fixture.0.join("import.csv");
        std::fs::write(&path, "project_id,title\n1,Reviewed\n").unwrap();
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Project", 1);
        edit(cx, "name", "Unsaved project");
        cx.update(|window, cx| app.update(cx, |app, cx| {
            app.import_selected(path.to_str().unwrap().into(), window, cx);
            assert!(app.preparing_review);
            app.cancel_import(window, cx);
        }));
        settle(&app, cx);
        cx.update(|window, cx| assert!(!window.has_active_dialog(cx)));
        cx.update(|window, cx| app.update(cx, |app, cx| {
            app.import_selected(path.to_str().unwrap().into(), window, cx);
            assert!(app.preparing_review);
            app.request_intent(Intent::Quit, window, cx);
            assert!(app.quit_requested);
        }));
        settle(&app, cx);
        cx.update(|window, cx| assert!(!window.has_active_dialog(cx)));
        answer(&app, cx, "Cancel");

        pick_csv(cx, &path);
        settle(&app, cx);
        cx.update(|window, cx| {
            assert!(window.has_active_dialog(cx));
            window.press("cmd-q", cx);
        });
        cx.run_until_parked();
        answer(&app, cx, "Cancel");
        cx.update(|window, cx| {
            assert!(!window.has_active_dialog(cx));
            let app = app.read(cx);
            assert!(!app.exit_ready);
            assert!(app.review.is_none());
            assert_eq!(app.active_editor().unwrap().view.read(cx).values().text("name"), "Unsaved project");
        });
        assert_eq!(fixture.read("tasks"), before);
    }
}
