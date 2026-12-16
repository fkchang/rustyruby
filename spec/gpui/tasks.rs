#[cfg(test)]
mod task_tests {
    use super::{support::*, EditorApp};
    use gpui_kit::component::WindowExt;
    use gpui_kit::test::TestWindowExt;
    use gpui_kit::{Entity, Focusable, TestAppContext, VisualTestContext};

    #[gpui_kit::test]
    fn task_table_search_and_priority_edits_keep_the_saved_identity(cx: &mut TestAppContext) {
        let fixture = Fixture::new("");
        let csv = fixture.0.join("tasks.csv");
        std::fs::write(&csv, super::SAMPLE_CSV).unwrap();
        let (app, cx) = start(cx, &fixture);
        cx.simulate_accessibility_activation();
        click(cx, "import-csv");
        cx.simulate_path_prompt_response(|_| Some(vec![csv]));
        settle(&app, cx);
        cx.update(|window, cx| assert!(window.has_active_dialog(cx)));
        click(cx, "dialog-confirm");
        settle(&app, cx);

        edit(cx, "search", "Matz");
        assert_eq!(visible_ids(&app, cx), [3]);
        edit(cx, "search", "10");
        assert!(visible_ids(&app, cx).is_empty());
        click(cx, "clear-search");

        cx.update(|window, cx| {
            let focus = app.read(cx).tables["Task"].focus_handle(cx);
            focus.focus(window, cx);
            window.render_frame(cx);
            window.press("alt-5", cx);
        });
        cx.run_until_parked();
        assert_eq!(visible_ids(&app, cx), [3, 2, 1]);
        cx.update(|window, cx| {
            window.press("down", cx);
            window.press("enter", cx);
        });
        cx.run_until_parked();
        cx.update(|window, cx| {
            window.render_frame(cx);
            let tree = window.debug_a11y_tree_json().expect("active accessibility tree");
            for name in ["Project Manager", "Search tasks", "Work", "Tracking", "Priority"] {
                assert!(tree.contains(name), "missing accessible {name}");
            }
            assert!(!tree.contains("Shift report"));
            let work = window.find(("form-section-heading", 0usize)).bounds().origin.y;
            let tracking = window.find(("form-section-heading", 1usize)).bounds().origin.y;
            assert!(work < window.find("title").bounds().origin.y);
            assert!(tracking < window.find("assignee").bounds().origin.y);
            let editor = app.read(cx).active_editor().unwrap();
            assert_eq!(editor.title(cx), "Check keyboard navigation");
            assert_eq!(editor.baseline.as_ref().unwrap().id, 3);
        });

        edit_priority(&app, cx, "0");
        click(cx, "save-record");
        settle(&app, cx);
        assert_eq!(visible_ids(&app, cx), [2, 1, 3]);
        assert!(fixture.read("tasks").contains(
            "[3, \"Check keyboard navigation\", \"Interface\", \"Matz\", \"Open\", 0]"
        ));
        click(cx, "close-editor");
        open(&app, cx, "Task", 3);
        cx.update(|_, cx| {
            let app = app.read(cx);
            assert_eq!(app.selected_record, Some(("Task", 3)));
            let editor = app.active_editor().unwrap();
            assert_eq!(editor.baseline.as_ref().unwrap().values.text("priority"), "0");
        });
    }

    #[gpui_kit::test]
    fn task_validation_and_confirmed_delete_use_the_shared_fields(cx: &mut TestAppContext) {
        let fixture = Fixture::new("");
        let (app, cx) = start(cx, &fixture);
        cx.simulate_accessibility_activation();
        click(cx, "new-record");
        edit(cx, "title", "Pick a test host");
        edit(cx, "project", "Infrastructure");
        edit(cx, "assignee", "Matz");
        edit_priority(&app, cx, "-1");
        click(cx, "save-record");
        settle(&app, cx);
        assert_eq!(fixture.read("tasks"), "[]");
        cx.update(|_, cx| {
            let app = app.read(cx);
            let view = app.active_editor().unwrap().view.read(cx);
            assert!(app.error);
            assert_eq!(view.values().text("priority"), "-1");
            assert!(view.errors.contains_key("priority"));
            assert!(view.errors.contains_key("status"));
        });

        edit(cx, "status", "Open");
        edit_priority(&app, cx, "3");
        click(cx, "save-record");
        settle(&app, cx);
        let saved = "[[1, \"Pick a test host\", \"Infrastructure\", \"Matz\", \"Open\", 3]]";
        assert_eq!(fixture.read("tasks"), saved);
        click(cx, "delete-record");
        assert_eq!(cx.pending_prompt().unwrap().0, "Delete Pick a test host (ID 1)?");
        answer(&app, cx, "Cancel");
        assert_eq!(fixture.read("tasks"), saved);
        click(cx, "delete-record");
        answer(&app, cx, "Delete");
        assert_eq!(fixture.read("tasks"), "[]");
        cx.update(|_, cx| assert!(app.read(cx).active_editor().is_none()));
    }

    fn visible_ids(app: &Entity<EditorApp>, cx: &mut VisualTestContext) -> Vec<i64> {
        cx.update(|_, cx| {
            app.read(cx).tables["Task"].read(cx).delegate().rows.iter().map(|row| row.id).collect()
        })
    }

    fn edit_priority(app: &Entity<EditorApp>, cx: &mut VisualTestContext, value: &str) {
        cx.update(|window, cx| {
            let view = app.read(cx).active_editor().unwrap().view.clone();
            let focus = view.read(cx).inputs["priority"].focus_handle(cx);
            focus.focus(window, cx);
            window.render_frame(cx);
            window.press(if cfg!(target_os = "macos") { "cmd-a" } else { "ctrl-a" }, cx);
            window.input(value, cx);
        });
        cx.run_until_parked();
    }
}
