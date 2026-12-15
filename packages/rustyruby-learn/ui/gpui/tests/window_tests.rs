#[cfg(test)]
mod window_tests {
    use super::{configure, LearnWindow};
    use crate::process::Launch;
    use gpui_kit::base::test_support::texts;
    use gpui_kit::component::highlighter::{HighlightTheme, SyntaxHighlighter};
    use gpui_kit::component::input::{Position, RopeExt};
    use gpui_kit::test::{TestQueryExt, TestWindowExt};
    use gpui_kit::{
        point, px, size, AppContext, Entity, Focusable, Modifiers, ScrollDelta, TestAppContext,
        VisualTestContext,
    };
    use std::{
        fs, thread,
        time::{Duration, Instant},
    };

    fn settle(view: &Entity<LearnWindow>, cx: &mut VisualTestContext) {
        let deadline = Instant::now() + Duration::from_secs(12);
        loop {
            cx.executor().advance_clock(Duration::from_millis(40));
            cx.run_until_parked();
            if cx.update(|_, cx| !view.read(cx).browser.busy()) {
                break;
            }
            assert!(Instant::now() < deadline, "learning window did not settle");
            thread::sleep(Duration::from_millis(5));
        }
    }

    #[gpui_kit::test]
    fn ruby_and_rust_carets_reveal_match_without_changing_selection(cx: &mut TestAppContext) {
        let path = std::env::temp_dir().join(format!("learn line links {}", std::process::id()));
        fs::create_dir_all(&path).unwrap();
        fs::write(path.join("rust-linemap"), "1:3:4,30:57:62,1:64:65").unwrap();
        let launch = Launch {
            core: std::env::var_os("LEARN_GPUI_FIXTURE").unwrap().into(),
            root: path.clone(),
            workspace: path.clone(),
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
        cx.update(|window, _| window.activate_window());
        cx.run_until_parked();
        cx.update(|window, _| assert!(window.is_window_active()));
        settle(&view, cx);
        cx.update(|window, cx| {
            window.render_frame(cx);
            window.click(("example", 0usize), cx);
        });
        settle(&view, cx);
        let draft = format!("puts '🍀'\n{}puts 'last'\n", "# helper\n".repeat(28));
        let (ruby, rust) = cx.update(|window, cx| {
            let ruby = view.read(cx).source.clone();
            let rust = view.read(cx).rust.clone();
            ruby.update(cx, |state, cx| state.set_value(draft.clone(), window, cx));
            window.render_frame(cx);
            window.click("show-rust", cx);
            (ruby, rust)
        });
        settle(&view, cx);

        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(rust.read(cx).row_bounds(64).is_some());
            ruby.update(cx, |state, cx| {
                state.set_cursor_position(Position::new(1, 0), window, cx)
            });
            window.render_frame(cx);
            window.press("up", cx);
        });
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(ruby.focus_handle(cx).is_focused(window));
            assert_eq!(ruby.read(cx).selected_range(), 0..0);
            assert!(rust.read(cx).row_bounds(2).is_some());
            assert_eq!(rust.read(cx).selected_range(), 192..192);
            assert_eq!(
                view.read(cx).ruby_highlights.get_ranges(cx),
                vec![0.."puts '🍀'".len()]
            );
            let text = rust.read(cx).text();
            assert_eq!(
                view.read(cx).rust_highlights.get_ranges(cx),
                vec![
                    text.line_start_offset(2)..text.line_end_offset(3),
                    text.line_start_offset(63)..text.line_end_offset(64),
                ]
            );
            window.press("down", cx);
        });
        cx.update(|window, cx| {
            assert!(view.read(cx).rust_highlights.get_ranges(cx).is_empty());
            assert!(view.read(cx).ruby_highlights.get_ranges(cx).is_empty());
            window.press("up", cx);
        });
        let click = cx.update(|window, cx| {
            rust.update(cx, |state, cx| {
                let height = f64::from(f32::from(state.line_height().unwrap()));
                state.set_scroll_y_f64(-54.0 * height, cx);
            });
            window.render_frame(cx);
            let row = rust.read(cx).row_bounds(56).unwrap();
            point(row.origin.x + px(70.), row.origin.y + row.size.height / 2.)
        });
        cx.simulate_click(click, Modifiers::none());

        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(rust.focus_handle(cx).is_focused(window));
            assert_eq!(rust.read(cx).cursor_position().line, 56);
            assert_eq!(ruby.read(cx).selected_range(), 0..0);
            assert!(ruby.read(cx).row_bounds(29).is_some());
            let text = ruby.read(cx).text();
            assert_eq!(
                view.read(cx).ruby_highlights.get_ranges(cx),
                vec![text.line_start_offset(29)..text.line_end_offset(29)]
            );
            ruby.focus_handle(cx).focus(window, cx);
            window.render_frame(cx);
        });
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(view.read(cx).rust_highlights.get_ranges(cx).len(), 2);
            rust.focus_handle(cx).focus(window, cx);
            window.render_frame(cx);
        });
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(view.read(cx).rust_highlights.get_ranges(cx).len(), 1);
            ruby.focus_handle(cx).focus(window, cx);
            window.render_frame(cx);
            window.input("# edit\n", cx);
        });
        cx.update(|_, cx| {
            assert_eq!(ruby.read(cx).value().as_ref(), format!("# edit\n{draft}"));
            assert!(view.read(cx).browser.rust_line_map().is_none());
            assert!(view.read(cx).rust_highlights.get_ranges(cx).is_empty());
            assert!(view.read(cx).ruby_highlights.get_ranges(cx).is_empty());
        });
        fs::remove_dir_all(path).unwrap();
    }

    #[gpui_kit::test]
    fn examples_and_university_show_rust_beside_the_editable_draft(cx: &mut TestAppContext) {
        cx.update(configure);
        for university in [false, true] {
            let path = std::env::temp_dir().join(format!(
                "learn rust gpui window {} {university}",
                std::process::id()
            ));
            fs::create_dir_all(&path).unwrap();
            let launch = Launch {
                core: std::env::var_os("LEARN_GPUI_FIXTURE").unwrap().into(),
                root: path.clone(),
                workspace: path.clone(),
                rustyrb: path.join("compiler path with spaces"),
            };
            let mut view = None;
            let (_, cx) = cx.add_window_view(|window, cx| {
                let app = cx.new(|cx| LearnWindow::with_mode(launch, university, window, cx));
                view = Some(app.clone());
                gpui_kit::base::Root::new(app, window, cx)
            });
            let view = view.unwrap();
            settle(&view, cx);
            if !university {
                cx.update(|window, cx| {
                    window.render_frame(cx);
                    window.click(("example", 0usize), cx);
                });
                settle(&view, cx);
            }
            cx.simulate_resize(size(px(1120.), px(760.)));
            cx.update(|window, cx| {
                window.render_frame(cx);
                assert!(view.read(cx).browser.rust_preview.is_none());
                window.click("show-rust", cx);
            });
            settle(&view, cx);
            let generated = format!("{}fn main() {{}}\n", "// a\n\n".repeat(32));
            cx.update(|window, cx| {
                window.render_frame(cx);
                let code = window.find_by_label("Generated Rust");
                let source = window.find_by_label("Example source");
                assert_eq!(code.value(), Some(generated.as_str()));
                assert!(
                    code.bounds().origin.x >= source.bounds().origin.x + source.bounds().size.width
                );
                let rust = view.read(cx).rust.clone();
                let source = view.read(cx).source.clone();
                assert!(!rust.read(cx).is_editable());
                assert!(source.read(cx).is_editable());
                assert_eq!(rust.read(cx).language_name().as_ref(), "rust");
                assert!(rust.read(cx).visible_row_range().unwrap().contains(&64));
            });
            cx.simulate_resize(size(px(900.), px(650.)));
            cx.update(|window, cx| {
                window.render_frame(cx);
                let ruby_bounds = window.find_by_label("Example source").bounds();
                let rust_bounds = window.find_by_label("Generated Rust").bounds();
                assert!(rust_bounds.origin.y >= ruby_bounds.origin.y + ruby_bounds.size.height);
                assert!(window.find_by_label("Example output").bounds().size.height > px(0.));
                let rust = view.read(cx).rust.clone();
                let source = view.read(cx).source.clone();
                rust.focus_handle(cx).focus(window, cx);
                window.input("cannot edit Rust", cx);
                assert_eq!(rust.read(cx).value().as_ref(), generated);
                source.focus_handle(cx).focus(window, cx);
                window.input("new Ruby draft", cx);
            });
            cx.run_until_parked();
            cx.update(|window, cx| {
                window.render_frame(cx);
                assert!(texts(window)
                    .iter()
                    .any(|text| text.text().contains("Ruby source changed.")));
            });
            fs::write(path.join("rust-diagnostic"), "").unwrap();
            cx.update(|window, cx| window.click("refresh-rust", cx));
            settle(&view, cx);
            cx.update(|window, cx| {
                window.render_frame(cx);
                assert_eq!(
                    window.find_by_label("Rust preview diagnostic").value(),
                    Some("unsupported call in Ruby\n")
                );
                assert!(view.read(cx).browser.document.as_ref().unwrap().dirty());
                if university {
                    assert!(texts(window)
                        .iter()
                        .any(|text| text.text() == "0 of 5 steps complete"));
                }
                window.click("hide-rust", cx);
                window.render_frame(cx);
                assert!(view.read(cx).browser.rust_preview.is_none());
                assert!(window.try_find("show-rust").is_some());
            });
            assert!(!path.join("snapshot").exists());
            fs::remove_dir_all(path).unwrap();
        }
    }

    #[gpui_kit::test]
    fn native_edit_verify_and_prompt_use_the_latest_typed_draft(cx: &mut TestAppContext) {
        let path =
            std::env::temp_dir().join(format!("learn edit gpui window {}", std::process::id()));
        fs::create_dir_all(&path).unwrap();
        let launch = Launch {
            core: std::env::var_os("LEARN_GPUI_FIXTURE").unwrap().into(),
            root: path.clone(),
            workspace: path.clone(),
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
        settle(&view, cx);

        cx.update(|window, cx| {
            for _ in 0..3 {
                window.render_frame(cx);
            }
            assert!(window.try_find("run-example").is_none());
            window.click(("example", 2usize), cx);
        });
        settle(&view, cx);
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(
                window.find("run-example").label(),
                Some("Verify exercise  \u{2318}R")
            );
            window.click("run-example", cx);
        });
        settle(&view, cx);
        cx.update(|window, cx| {
            window.render_frame(cx);
            let painted = texts(window);
            assert!(painted
                .iter()
                .any(|t| t.text().contains("Expected") && t.text().contains("\\n")));
            assert!(painted
                .iter()
                .any(|t| t.text().contains("Actual") && t.text().contains("Not yet")));
        });

        let edit = "puts 'Hello, RustyRuby!' # draft";
        let modifier = if cfg!(target_os = "macos") {
            "cmd"
        } else {
            "ctrl"
        };
        cx.update(|window, cx| {
            let source = view.read(cx).source.clone();
            source.focus_handle(cx).focus(window, cx);
            window.render_frame(cx);
            #[cfg(target_os = "macos")]
            {
                window.press("cmd-a", cx);
                window.input("clipboard", cx);
                window.press("cmd-a", cx);
                window.press("cmd-c", cx);
                window.input("abc def", cx);
                window.press("ctrl-a", cx);
                window.press("ctrl-d", cx);
                assert_eq!(source.read(cx).value().as_ref(), "bc def");
                window.press("alt-d", cx);
                assert_eq!(source.read(cx).value().as_ref(), " def");
                window.press("ctrl-k", cx);
                assert!(source.read(cx).value().is_empty());
                window.press("ctrl-y", cx);
                window.press("cmd-v", cx);
                assert_eq!(source.read(cx).value().as_ref(), " defclipboard");
                for emacs in [false, true] {
                    view.update(cx, |view, cx| {
                        view._keymap = super::text_keymap::TextKeymap::new(emacs)
                            .install(source.clone().into(), cx);
                    });
                    window.press("cmd-a", cx);
                    window.input("café two", cx);
                    window.press("ctrl-w", cx);
                    let expected = if emacs { "café " } else { "café two" };
                    assert_eq!(source.read(cx).value().as_ref(), expected);
                }
                window.press("ctrl-u", cx);
                window.press("ctrl-y", cx);
                assert_eq!(source.read(cx).value().as_ref(), "café ");
                window.press("ctrl-o", cx);
                assert_eq!(source.read(cx).value().as_ref(), "café \n");
                window.press("ctrl-k", cx);
                assert_eq!(source.read(cx).value().as_ref(), "café ");
                window.press("ctrl-t", cx);
                assert_eq!(source.read(cx).value().as_ref(), "caf é");
                source.update(cx, |state, cx| {
                    state.set_selections(vec![(0..0, false), (2..2, false)], cx);
                });
                window.press("ctrl-y", cx);
                assert_eq!(source.read(cx).selections().len(), 2);
                assert_eq!(source.read(cx).value().as_ref(), "caf é");
                source.update(cx, |state, cx| state.set_selected_range(0..0, cx));
            }
            window.press(&format!("{modifier}-a"), cx);
            window.input(edit, cx);
            window.render_frame(cx);
            let editor = source.read(cx);
            assert!(editor.is_code_editor());
            assert_eq!(editor.language_name().as_ref(), "ruby");
            assert_eq!(editor.value().as_ref(), edit);
            let mut lexer = SyntaxHighlighter::new(&editor.language_name());
            lexer.update(None, editor.text(), None);
            let theme = HighlightTheme::default_light();
            let styles = lexer.styles(&(0..edit.len()), &*theme);
            assert!(
                styles.iter().any(|(_, style)| style.color.is_some()),
                "Ruby grammar had no styles for draft"
            );
        });
        cx.run_until_parked();
        assert!(fs::read_to_string(path.join("launches"))
            .unwrap()
            .ends_with("save:exercise\nverify:exercise\n"));

        cx.update(|window, cx| {
            window.render_frame(cx);
            window.click(("example", 1usize), cx);
        });
        cx.run_until_parked();
        cx.simulate_prompt_answer("Cancel");
        cx.run_until_parked();
        assert!(!fs::read_to_string(path.join("launches"))
            .unwrap()
            .contains("select:spec"));
        cx.update(|window, cx| {
            window.render_frame(cx);
            window.click("run-example", cx);
            let source = view.read(cx).source.clone();
            assert!(!source.read(cx).is_editable());
            window.press(&format!("{modifier}-r"), cx);
        });
        settle(&view, cx);
        assert_eq!(fs::read_to_string(path.join("snapshot")).unwrap(), edit);
        assert_eq!(fs::read_to_string(path.join("launches")).unwrap(),
            "catalog:\nselect:exercise\nopen:exercise\nsave:exercise\nverify:exercise\nsave:exercise\nverify:exercise\n");
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(texts(window)
                .iter()
                .any(|t| t.text() == "Passed (exit 0)" && t.visible()));
            assert_eq!(window.find_by_label("Example source").value(), Some(edit));
        });
        fs::remove_dir_all(path).unwrap();
    }

    #[gpui_kit::test]
    fn grouped_catalog_scrolls_to_late_items_and_keeps_dirty_selection(cx: &mut TestAppContext) {
        let path =
            std::env::temp_dir().join(format!("learn catalog gpui window {}", std::process::id()));
        fs::create_dir_all(&path).unwrap();
        fs::write(path.join("expanded-catalog"), "").unwrap();
        let launch = Launch {
            core: std::env::var_os("LEARN_GPUI_FIXTURE").unwrap().into(),
            root: path.clone(),
            workspace: path.clone(),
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
        settle(&view, cx);

        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(view.read(cx).browser.items.len(), 10);
            assert_eq!(
                view.read(cx).browser.items[9].category.as_deref(),
                Some("Rust interop")
            );
            window.scroll(("example", 0usize), ScrollDelta::Lines(point(0., -8.)), cx);
            window.render_frame(cx);
            assert!(texts(window).iter().any(|t| t.text() == "Rust interop"));
            window.click(("example", 9usize), cx);
        });
        settle(&view, cx);
        cx.update(|_, cx| {
            assert_eq!(
                view.read(cx).browser.document.as_ref().unwrap().id,
                "interop"
            )
        });

        cx.update(|window, cx| {
            let source = view.read(cx).source.clone();
            source.update(cx, |state, cx| {
                state.set_value("puts 'unsaved'\n", window, cx)
            });
            window.render_frame(cx);
            window.click(("example", 8usize), cx);
        });
        cx.run_until_parked();
        cx.simulate_prompt_answer("Cancel");
        cx.run_until_parked();
        cx.update(|_, cx| {
            assert_eq!(
                view.read(cx).browser.document.as_ref().unwrap().id,
                "interop"
            )
        });
        fs::remove_dir_all(path).unwrap();
    }

    #[gpui_kit::test]
    fn university_shows_resume_step_hint_progress_and_continue(cx: &mut TestAppContext) {
        let path = std::env::temp_dir().join(format!(
            "learn university gpui window {}",
            std::process::id()
        ));
        fs::create_dir_all(&path).unwrap();
        let launch = Launch {
            core: std::env::var_os("LEARN_GPUI_FIXTURE").unwrap().into(),
            root: path.clone(),
            workspace: path.clone(),
            rustyrb: path.join("compiler path with spaces"),
        };
        cx.update(configure);
        let mut view = None;
        let (_, cx) = cx.add_window_view(|window, cx| {
            let app = cx.new(|cx| LearnWindow::with_mode(launch, true, window, cx));
            view = Some(app.clone());
            gpui_kit::base::Root::new(app, window, cx)
        });
        let view = view.unwrap();
        settle(&view, cx);
        cx.update(|window, cx| {
            window.render_frame(cx);
            let painted = texts(window);
            assert!(painted.iter().any(|t| t.text() == "RustyRuby University"));
            assert!(painted.iter().any(|t| t.text() == "0 of 5 steps complete"));
            assert!(painted
                .iter()
                .any(|t| t.text().contains("Why  See why Hello matters.")));
            assert!(painted.iter().any(|t| t.text() == "Edit the greeting."));
            assert_eq!(
                view.read(cx).browser.document.as_ref().unwrap().id,
                "uni-hello"
            );
            window.click("toggle-hint", cx);
            window.render_frame(cx);
            assert!(texts(window)
                .iter()
                .any(|t| t.text() == "Try the expected output."));
            let source = view.read(cx).source.clone();
            source.update(cx, |state, cx| {
                state.set_value("puts 'Hello, RustyRuby!'\n", window, cx)
            });
            window.render_frame(cx);
            window.click("run-example", cx);
        });
        settle(&view, cx);
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(texts(window)
                .iter()
                .any(|t| t.text() == "1 of 5 steps complete"));
            window.click("continue-step", cx);
        });
        settle(&view, cx);
        cx.update(|_, cx| {
            assert_eq!(
                view.read(cx).browser.document.as_ref().unwrap().id,
                "uni-collections"
            )
        });
        fs::remove_dir_all(path).unwrap();
    }
}
