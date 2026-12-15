#[cfg(test)]
mod shared_core_tests {
    use crate::{
        browser::{Browser, Choice, Intent, RustPreview},
        process::Launch,
        protocol::{Action, RustOutput},
    };
    use std::{
        env, fs,
        path::PathBuf,
        sync::atomic::{AtomicUsize, Ordering},
        thread,
        time::{Duration, Instant},
    };

    static NEXT: AtomicUsize = AtomicUsize::new(0);
    fn launch() -> Launch {
        let workspace = env::temp_dir().join(format!(
            "learn-edit-gpui-real-{}-{}",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        fs::create_dir(&workspace).unwrap();
        Launch {
            core: env::var_os("LEARN_CORE").expect("LEARN_CORE").into(),
            root: env::var_os("LEARN_ROOT").expect("LEARN_ROOT").into(),
            rustyrb: env::var_os("LEARN_RUSTYRB").expect("LEARN_RUSTYRB").into(),
            workspace,
        }
    }

    fn until(browser: &mut Browser, ready: impl Fn(&Browser) -> bool) {
        let deadline = Instant::now() + Duration::from_secs(24);
        while !ready(browser) {
            assert!(Instant::now() < deadline, "learning core did not finish");
            browser.poll();
            thread::sleep(Duration::from_millis(10));
        }
    }

    fn settle(browser: &mut Browser) {
        until(browser, |b| !b.busy());
    }

    fn select(browser: &mut Browser, id: &str) {
        browser.request(Intent::Select(id.into()));
        settle(browser);
        assert!(browser.error.is_none(), "{:?}", browser.error);
        assert_eq!(browser.document.as_ref().unwrap().id, id);
    }

    fn exercise_status(browser: &Browser, status: &str) {
        assert!(browser.error.is_none(), "{:?}", browser.error);
        assert_eq!(
            browser.result.as_ref().map(|r| r.status.as_str()),
            Some(status),
            "{}",
            browser.output
        );
    }

    #[test]
    #[ignore = "requires the coordinator’s authoritative v2 core"]
    fn authoritative_rust_preview_in_examples_and_university() {
        for university in [false, true] {
            let config = launch();
            let workspace = config.workspace.clone();
            let mut browser = Browser::with_mode(config, university);
            assert!(browser.catalog());
            settle(&mut browser);
            if !university {
                select(&mut browser, "hello");
            }
            let original_progress = browser.progress.clone();
            browser.edit("puts 'Rust preview scratch'\n".into());
            browser.preview_rust();
            settle(&mut browser);
            let Some(RustPreview::Ready {
                output: RustOutput::Generated(rust),
                ..
            }) = &browser.rust_preview
            else {
                panic!("expected Rust code from the real core");
            };
            assert!(rust.contains("fn main()") && rust.contains("Rust preview scratch"));
            let map = browser
                .rust_line_map()
                .expect("real previews carry a line map");
            let (first, last) = map.rust_ranges(0)[0];
            assert_eq!(map.ruby_line(first), Some(0));
            assert_eq!(map.ruby_line(last), Some(0));
            assert_eq!(browser.progress, original_progress);
            assert!(browser.document.as_ref().unwrap().dirty());
            let working_copy = if university {
                "uni_hello.rb"
            } else {
                "hello.rb"
            };
            assert!(!fs::read_to_string(workspace.join(working_copy))
                .unwrap()
                .contains("Rust preview scratch"));

            browser.edit("puts\n".into());
            browser.preview_rust();
            settle(&mut browser);
            let Some(RustPreview::Ready {
                output: RustOutput::Diagnostic(diagnostic),
                line_map: None,
            }) = &browser.rust_preview
            else {
                panic!("expected diagnostic from the real core");
            };
            assert!(
                diagnostic.contains(&format!("{working_copy}:1")),
                "{diagnostic}"
            );
            assert!(
                diagnostic.contains("expected puts with one argument"),
                "{diagnostic}"
            );
            fs::remove_dir_all(workspace).unwrap();
        }
    }

    #[test]
    #[ignore = "requires the coordinator’s authoritative v2 core"]
    fn authoritative_exercise_spec_and_conflict() {
        let config = launch();
        let original = config.root.join("examples/hello_exercise.rb");
        let original_bytes = fs::read(&original).unwrap();
        let mut browser = Browser::new(config.clone());
        assert!(browser.catalog());
        settle(&mut browser);
        assert!(browser
            .items
            .iter()
            .any(|item| item.id == "struct-records"
                && item.category.as_deref() == Some("Ruby idioms")));
        select(&mut browser, "method-arguments");
        assert!(browser.run());
        settle(&mut browser);
        exercise_status(&browser, "passed");
        assert!(browser.output.contains("Linus / Scout / vault 9 / waiting"));
        assert_eq!(browser.items[0].id, "hello");
        assert_eq!(browser.items[3].id, "hello-exercise");
        assert_eq!(browser.items[0].category.as_deref(), Some("Start here"));
        assert_eq!(browser.items[4].category.as_deref(), Some("Everyday Ruby"));
        assert_eq!(browser.items[9].category.as_deref(), Some("Rust interop"));
        select(&mut browser, "hello-exercise");
        assert_eq!(browser.job().unwrap().label, "Verify exercise");
        assert!(browser.run());
        settle(&mut browser);
        exercise_status(&browser, "failed");
        assert_ne!(browser.expected, browser.actual);
        browser.edit("puts \"Hello, RustyRuby!\"\n".into());
        assert!(browser.run());
        settle(&mut browser);
        exercise_status(&browser, "passed");
        assert_eq!(browser.expected.as_deref(), Some("Hello, RustyRuby!\n"));
        assert_eq!(browser.expected, browser.actual);

        let mut other = Browser::new(config.clone());
        select(&mut other, "hello-exercise");
        other.edit("puts \"updated elsewhere\"\n".into());
        assert!(other.save());
        settle(&mut other);
        assert!(other.error.is_none());
        let old = browser.document.as_ref().unwrap().revision.clone();
        browser.edit("puts \"unapplied draft\"\n".into());
        assert!(browser.run());
        settle(&mut browser);
        assert_eq!(browser.document.as_ref().unwrap().revision, old);
        assert!(browser
            .document
            .as_ref()
            .unwrap()
            .draft
            .contains("unapplied draft"));
        assert!(browser.conflict.is_some() && browser.result.is_none());
        assert_ne!(
            fs::read_to_string(config.workspace.join("hello_exercise.rb")).unwrap(),
            browser.document.as_ref().unwrap().draft
        );
        browser.request(Intent::Reload);
        browser.answer(Choice::Discard);
        settle(&mut browser);
        assert!(!browser.document.as_ref().unwrap().dirty());

        select(&mut browser, "native-spec");
        assert_eq!(browser.job().unwrap().label, "Run specs");
        assert!(browser.run());
        settle(&mut browser);
        exercise_status(&browser, "passed");
        assert_eq!(fs::read(original).unwrap(), original_bytes);
        fs::remove_dir_all(config.workspace).unwrap();
    }

    fn start_loop(browser: &mut Browser) {
        select(browser, "hello");
        browser.edit("while true\nend\n".into());
        assert!(browser.run());
        until(browser, |browser| {
            browser.action() == Some(Action::Run) || !browser.busy()
        });
        assert_eq!(browser.action(), Some(Action::Run), "{:?}", browser.error);
        // The job also starts a native compiler. Give it time to reach the
        // compiled loop, then assert the controlled child is still pending.
        thread::sleep(Duration::from_millis(1250));
        browser.poll();
        assert!(browser.busy(), "{:?}, {}", browser.error, browser.output);
    }

    #[test]
    #[ignore = "requires the coordinator’s authoritative v2 core"]
    fn authoritative_stop_and_quit_drain_infinite_compiled_examples() {
        for quit in [false, true] {
            let config = launch();
            let path: PathBuf = config.workspace.clone();
            let mut browser = Browser::new(config);
            assert!(browser.catalog());
            settle(&mut browser);
            start_loop(&mut browser);
            if quit {
                browser.request(Intent::Quit);
                assert!(!browser.ready_to_quit());
                until(&mut browser, Browser::ready_to_quit);
            } else {
                browser.stop();
                settle(&mut browser);
            }
            exercise_status(&browser, "cancelled");
            assert_eq!(browser.ready_to_quit(), quit);
            fs::remove_dir_all(path).unwrap();
        }
    }
}
