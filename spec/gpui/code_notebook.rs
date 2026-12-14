#[cfg(test)]
mod code_notebook_tests {
    use super::{support::*, EditorApp};
    use gpui_kit::test::{TestQueryExt, TestWindowExt};
    use gpui_kit::{Entity, TestAppContext, VisualTestContext};
    use std::process::Command;

    const ORIGINAL: &str = "# saved\n\tputs '🍀'\n\n";
    const UPDATED: &str = "def greet\n  puts 'hello 🌱'\nend\n";
    const SEED: &str =
        "INSERT INTO snippets(title,source) VALUES ('Opening Ruby', '# saved\n\tputs ''🍀''\n\n');";

    fn edit_source(cx: &mut VisualTestContext, draft: &str) {
        cx.update(|window, cx| {
            window.render_frame(cx);
            let target = window
                .find_by_label("Source")
                .path()
                .last()
                .unwrap()
                .clone();
            window.within("source").click(target, cx);
            let select_all = if cfg!(target_os = "macos") {
                "cmd-a"
            } else {
                "ctrl-a"
            };
            window.press(select_all, cx);
            if draft.is_empty() {
                window.press("backspace", cx);
            } else {
                window.input(draft, cx);
            }
        });
        cx.run_until_parked();
    }

    fn editor_source(app: &Entity<EditorApp>, cx: &mut VisualTestContext) -> String {
        cx.update(|_, cx| {
            app.read(cx)
                .active_editor()
                .unwrap()
                .view
                .read(cx)
                .values()
                .text("source")
                .into()
        })
    }

    fn stored_source(fixture: &Fixture) -> String {
        let query = "import sqlite3,sys; db=sqlite3.connect(sys.argv[1]); print(db.execute('select source from snippets where id=1').fetchone()[0],end='')";
        let output = Command::new("python3")
            .args(["-c", query, &fixture.path()])
            .output()
            .unwrap();
        assert!(output.status.success());
        String::from_utf8(output.stdout).unwrap()
    }

    #[gpui_kit::test]
    fn loads_validates_saves_and_reverts_exact_ruby_source(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Snippet", 1);
        assert_eq!(editor_source(&app, cx), ORIGINAL);
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(window.find_by_label("Source").value(), Some(ORIGINAL));
        });

        edit_source(cx, "");
        click(cx, "save-record");
        cx.update(|_, cx| assert!(app.read(cx).error));
        assert_eq!(stored_source(&fixture), ORIGINAL);
        click(cx, "revert-record");
        assert_eq!(editor_source(&app, cx), ORIGINAL);

        edit_source(cx, UPDATED);
        assert_eq!(editor_source(&app, cx), UPDATED);
        assert_eq!(stored_source(&fixture), ORIGINAL);
        click(cx, "save-record");
        settle(&app, cx);
        assert_eq!(stored_source(&fixture), UPDATED);
        edit_source(cx, "unsaved");
        click(cx, "revert-record");
        assert_eq!(editor_source(&app, cx), UPDATED);
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(window.find_by_label("Source").value(), Some(UPDATED));
        });
    }
}

#[cfg(test)]
mod virtual_notebook_tests {
    use super::{spec, support::*, EditorApp};
    use gpui_kit::test::{TestQueryExt, TestWindowExt};
    use gpui_kit::{Entity, Focusable, TestAppContext, VisualTestContext};

    const BULK: &str = "
        WITH RECURSIVE numbers(id) AS (SELECT 1 UNION ALL SELECT id + 1 FROM numbers WHERE id < 4000)
        INSERT INTO snippets(id, title, source)
        SELECT id, printf('Snippet %04d', id), CASE WHEN id = 3201 THEN 'rare match' ELSE 'puts 42' END FROM numbers;
    ";

    fn focus_list(app: &Entity<EditorApp>, cx: &mut VisualTestContext) {
        cx.update(|window, cx| {
            let focus = app.read(cx).virtual_lists["Snippet"].focus.clone();
            focus.focus(window, cx);
            window.render_frame(cx);
        });
    }

    fn press(cx: &mut VisualTestContext, key: &str) {
        cx.update(|window, cx| window.press(key, cx));
        cx.run_until_parked();
    }

    fn active_record(app: &Entity<EditorApp>, cx: &mut VisualTestContext) -> i64 {
        cx.update(|_, cx| {
            app.read(cx)
                .active_editor()
                .unwrap()
                .baseline
                .as_ref()
                .unwrap()
                .id
        })
    }

    #[gpui_kit::test]
    fn virtual_notebook_retains_identity_scroll_and_drafts_through_filtering(
        cx: &mut TestAppContext,
    ) {
        let fixture = Fixture::new(BULK);
        let (app, cx) = start(cx, &fixture);
        focus_list(&app, cx);
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(window.try_find("Snippet-1").is_some());
            assert!(window.try_find("Snippet-3201").is_none());
            let rows = window
                .elements()
                .iter()
                .filter(|item| {
                    item.label()
                        .is_some_and(|label| label.starts_with("Snippet "))
                })
                .count();
            assert!(
                rows > 0 && rows < 100,
                "mounted {rows} of 4000 database rows"
            );
        });

        edit(cx, "search", "snippet");
        cx.update(|window, cx| {
            app.update(cx, |app, cx| {
                app.virtual_lists["Snippet"].control.reveal(3200, true);
                cx.notify();
            });
            window.render_frame(cx);
            assert!(window.try_find("Snippet-3201").is_some());
        });
        focus_list(&app, cx);
        cx.update(|window, _| assert!(window.try_find("Snippet-3201").is_some()));
        edit(cx, "search", "no record has this phrase");
        click(cx, "clear-search");
        focus_list(&app, cx);
        cx.update(|window, _| assert!(window.try_find("Snippet-1").is_some()));

        press(cx, "down");
        press(cx, "down");
        press(cx, "enter");
        assert_eq!(active_record(&app, cx), 2);
        edit(cx, "title", "Unsaved draft title");

        focus_list(&app, cx);
        press(cx, "down");
        cx.update(|window, cx| {
            app.update(cx, |app, cx| {
                assert_eq!(app.selected_record, Some(("Snippet", 3)));
                app.virtual_lists["Snippet"].control.reveal(3200, false);
                cx.notify();
            });
            window.render_frame(cx);
        });
        cx.update(|window, _| assert!(window.try_find("Snippet-3201").is_some()));

        edit(cx, "search", "nothing matches this text");
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(window.try_find("no-results-empty").is_some());
            let app = app.read(cx);
            assert_eq!(app.selected_record, Some(("Snippet", 3)));
            assert!(app.action_target(None, cx).is_none());
        });
        focus_list(&app, cx);
        press(cx, "enter");
        assert_eq!(active_record(&app, cx), 2);
        click(cx, "clear-search");
        cx.update(|window, cx| {
            window.render_frame(cx);
            let app = app.read(cx);
            assert_eq!(app.action_target(None, cx), Some(("Snippet", 3)));
            assert!(app.search.focus_handle(cx).is_focused(window));
            assert!(window.try_find("Snippet-3201").is_some());
        });

        edit(cx, "search", "rare match");
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(window.try_find("Snippet-3201").is_some());
            assert!(window.try_find("Snippet-3").is_none());
        });
        press(cx, "down");
        cx.update(|_, cx| assert_eq!(app.read(cx).selected_record, Some(("Snippet", 3))));
        click(cx, "Snippet-3201");
        assert_eq!(active_record(&app, cx), 3201);
        cx.update(|_, cx| {
            let draft = app
                .read(cx)
                .editors
                .iter()
                .find(|e| e.baseline.as_ref().unwrap().id == 2)
                .unwrap();
            assert_eq!(
                draft.view.read(cx).values().text("title"),
                "Unsaved draft title"
            );
        });
    }

    #[gpui_kit::test]
    fn first_save_mounts_the_virtual_list_without_stealing_editor_focus(cx: &mut TestAppContext) {
        let fixture = Fixture::new("");
        let (app, cx) = start(cx, &fixture);
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(window.try_find("no-records-empty").is_some());
        });
        click(cx, "new-record");
        edit(cx, "title", "First snippet");
        cx.update(|window, cx| {
            let view = app.read(cx).active_editor().unwrap().view.clone();
            view.update(cx, |view, cx| {
                let mut values = view.values();
                values
                    .0
                    .insert("source", super::Value::Text("puts 1\n".into()));
                view.load_values(&values, window, cx);
                view.focus_first(window, cx);
            });
        });
        let before = cx.update(|window, cx| {
            let view = app.read(cx).active_editor().unwrap().view.clone();
            assert!(view.read(cx).inputs[spec("Snippet").title]
                .focus_handle(cx)
                .is_focused(window));
            view
        });
        cx.update(|window, cx| app.update(cx, |app, cx| app.save_active(window, cx)));
        settle(&app, cx);
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(window.try_find("no-records-empty").is_none());
            assert_eq!(window.find("Snippet-1").label(), Some("First snippet"));
            assert!(before.read(cx).inputs["title"]
                .focus_handle(cx)
                .is_focused(window));
        });
        focus_list(&app, cx);
        press(cx, "down");
        press(cx, "enter");
        assert_eq!(active_record(&app, cx), 1);
    }
}
