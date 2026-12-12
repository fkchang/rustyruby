#[cfg(test)]
mod window_tests {
    use super::{configure, LearnWindow};
    use crate::process::Launch;
    use gpui_kit::base::test_support::texts;
    use gpui_kit::test::{TestQueryExt, TestWindowExt};
    use gpui_kit::{AppContext, Entity, Focusable, TestAppContext, VisualTestContext};
    use std::{
        fs, thread,
        time::{Duration, Instant},
    };

    fn tick_until(
        view: &Entity<LearnWindow>,
        cx: &mut VisualTestContext,
        done: impl Fn(&LearnWindow) -> bool,
    ) {
        let deadline = Instant::now() + Duration::from_secs(8);
        loop {
            cx.executor().advance_clock(Duration::from_millis(40));
            cx.run_until_parked();
            if cx.update(|_, cx| done(view.read(cx))) {
                break;
            }
            assert!(Instant::now() < deadline, "learning window did not settle");
            thread::sleep(Duration::from_millis(5));
        }
    }

    #[gpui_kit::test]
    fn the_learning_window_renders_without_launching_and_guards_keyboard_activation(
        cx: &mut TestAppContext,
    ) {
        let path = std::env::temp_dir().join(format!("learn gpui window {}", std::process::id()));
        fs::create_dir_all(&path).unwrap();
        let core = std::env::var_os("LEARN_GPUI_FIXTURE").unwrap().into();
        let launch = Launch {
            core,
            root: path.clone(),
            rustyrb: path.join("compiler path with spaces"),
        };
        cx.update(configure);
        let mut view = None;
        let (_, cx) = cx.add_window_view(|window, cx| {
            let app = cx.new(|cx| LearnWindow::new(launch, window, cx));
            view = Some(app.clone());
            gpui_kit::base::Root::new(app, window, cx)
        });
        let view = view.unwrap();
        tick_until(&view, cx, |view| !view.browser.busy());
        cx.update(|window, cx| {
            for _ in 0..3 {
                window.render_frame(cx);
            }
            assert_eq!(window.find("run-example").disabled(), Some(true));
            window.click(("example", 0usize), cx);
        });
        tick_until(&view, cx, |view| !view.browser.busy());
        cx.update(|window, cx| {
            let source = view.read(cx).source.clone();
            source.focus_handle(cx).focus(window, cx);
            window.render_frame(cx);
            assert_eq!(
                window.find_by_label("Example source").value(),
                Some(" \tCafe\u{301}\n\n")
            );
            let modifier = if cfg!(target_os = "macos") {
                "cmd"
            } else {
                "ctrl"
            };
            window.press(&format!("{modifier}-a"), cx);
            window.press(&format!("{modifier}-c"), cx);
            assert_eq!(
                cx.read_from_clipboard()
                    .and_then(|item| item.text())
                    .as_deref(),
                Some(" \tCafe\u{301}\n\n")
            );
            window.input("this must not change read-only source", cx);
            assert_eq!(source.read(cx).value().as_ref(), " \tCafe\u{301}\n\n");
            window.click("run-example", cx);
            window.render_frame(cx);
            assert_eq!(window.find("check-example").disabled(), Some(true));
            assert_eq!(window.find(("example", 0usize)).disabled(), Some(true));
            let shortcut = if cfg!(target_os = "macos") {
                "cmd-shift-r"
            } else {
                "ctrl-shift-r"
            };
            window.press(shortcut, cx);
        });
        cx.run_until_parked();
        fs::write(path.join("exit-core"), "").unwrap();
        fs::write(path.join("release-pipes"), "").unwrap();
        tick_until(&view, cx, |view| !view.browser.busy());
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(
                window.find_by_label("Example output").value(),
                Some("Hello\n")
            );
            assert_eq!(
                view.read(cx).browser.result.as_ref().unwrap().status,
                "passed"
            );
        });
        assert_eq!(
            fs::read_to_string(path.join("launches")).unwrap(),
            "catalog:\nselect:returned\nsource:returned\nrun:returned\n",
        );
        fs::write(path.join("missing-compiler"), "").unwrap();
        cx.update(|window, cx| window.click("check-example", cx));
        tick_until(&view, cx, |view| !view.browser.busy());
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(texts(window)
                .iter()
                .any(|item| item.text() == "Compiler could not start" && item.visible()));
            let output = window.find_by_label("Example output");
            assert!(output
                .value()
                .unwrap()
                .contains("compiler path with spaces"));
            assert!(output
                .value()
                .unwrap()
                .starts_with("Cannot start RustyRuby compiler:"));
        });
        assert!(fs::read_to_string(path.join("launches"))
            .unwrap()
            .ends_with("run:returned\ncheck:returned\n"));
        fs::remove_dir_all(path).unwrap();
    }
}
