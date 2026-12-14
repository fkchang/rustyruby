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
