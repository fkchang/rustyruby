#[cfg(test)]
mod lifecycle_tests {
    use crate::{
        browser::{Browser, Choice, Intent, RustPreview},
        process::Launch,
        protocol::{self, Action, RustOutput},
    };
    use base64::{engine::general_purpose::STANDARD, Engine as _};
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::{
        fs,
        io::Cursor,
        path::{Path, PathBuf},
        thread,
        time::{Duration, Instant},
    };

    static NEXT: AtomicUsize = AtomicUsize::new(0);
    struct Scratch(PathBuf);
    impl Scratch {
        fn new() -> Self {
            let path = std::env::temp_dir().join(format!(
                "learn edit gpui {} {}",
                std::process::id(),
                NEXT.fetch_add(1, Ordering::Relaxed)
            ));
            fs::create_dir_all(&path).unwrap();
            Self(path)
        }
        fn launch(&self) -> Launch {
            Launch {
                core: std::env::var_os("LEARN_GPUI_FIXTURE").unwrap().into(),
                root: self.0.clone(),
                workspace: self.0.clone(),
                rustyrb: self.0.join("compiler path with spaces"),
            }
        }
        fn mark(&self, name: &str) {
            fs::write(self.0.join(name), "").unwrap();
        }
        fn log(&self) -> String {
            fs::read_to_string(self.0.join("launches")).unwrap()
        }
    }
    impl Drop for Scratch {
        fn drop(&mut self) {
            let _ = fs::write(self.0.join("exit-core"), "");
            let _ = fs::write(self.0.join("release-pipes"), "");
            let _ = fs::write(self.0.join("release-rust"), "");
        }
    }

    fn settle(browser: &mut Browser) {
        until(browser, |browser| !browser.busy());
    }
    fn until(browser: &mut Browser, done: impl Fn(&Browser) -> bool) {
        let end = Instant::now() + Duration::from_secs(20);
        while !done(browser) {
            assert!(Instant::now() < end, "learning adapter did not settle");
            browser.poll();
            thread::sleep(Duration::from_millis(5));
        }
    }
    fn opened(launch: Launch, id: &str) -> Browser {
        let mut browser = Browser::new(launch);
        assert!(browser.catalog());
        settle(&mut browser);
        browser.request(Intent::Select(id.into()));
        settle(&mut browser);
        assert!(browser.error.is_none(), "{:?}", browser.error);
        browser
    }

    #[test]
    fn rust_preview_wire_requires_one_bounded_utf8_terminal_record() {
        let source = "🦀".repeat(16384);
        for kind in ["rust64", "diagnostic64"] {
            let wire = format!("version\t2\n{kind}\t{}\n", STANDARD.encode(&source));
            let records =
                protocol::read_records(Cursor::new(wire), Action::Rust, "program").unwrap();
            assert_eq!(records.rust.unwrap().text(), source);
            assert!(records.linemap.is_none());
        }
        for wire in [
            "version\t2\n".into(),
            "version\t2\nrust64\t!\n".into(),
            "version\t2\ndiagnostic64\t/w==\n".into(),
            "version\t2\nrust64\tYQ==\ndiagnostic64\tYg==\n".into(),
            "version\t2\nconflict\ta\n".into(),
            format!(
                "version\t2\nrust64\t{}\n",
                STANDARD.encode(format!("{source}a"))
            ),
        ] {
            let records =
                protocol::read_records(Cursor::new(wire), Action::Rust, "program").unwrap();
            assert!(records.error.is_some() && records.rust.is_none());
        }
    }

    #[test]
    fn rust_wire_only_allows_one_linemap_after_generated_code() {
        let generated = "version\t2\nrust64\tYQ==\n";
        let records = protocol::read_records(
            Cursor::new(format!("{generated}linemap\t1:1:1\n")),
            Action::Rust,
            "program",
        )
        .unwrap();
        assert_eq!(records.linemap.as_deref(), Some("1:1:1"));
        assert_eq!(records.rust.unwrap().text(), "a");

        for wire in [
            "version\t2\nlinemap\t1:1:1\nrust64\tYQ==\n".into(),
            "version\t2\ndiagnostic64\tYQ==\nlinemap\t1:1:1\n".into(),
            format!("{generated}linemap\t1:1:1\nlinemap\t1:1:1\n"),
            format!("{generated}linemap\t🦀\n"),
            format!("{generated}linemap\t{}\n", "1".repeat(65537)),
        ] {
            let records =
                protocol::read_records(Cursor::new(wire), Action::Rust, "program").unwrap();
            assert!(records.error.is_some() && records.linemap.is_none());
        }
    }

    #[test]
    fn out_of_bounds_rust_map_keeps_the_preview_usable() {
        let root = Scratch::new();
        let mut browser = opened(root.launch(), "program");
        let map_path = root.0.join("rust-linemap");
        fs::write(&map_path, "1:3:4,1:60:65").unwrap();
        browser.preview_rust();
        settle(&mut browser);
        assert_eq!(
            browser.rust_line_map().unwrap().rust_ranges(0),
            &[(2, 3), (59, 64)]
        );

        fs::write(map_path, "1:3:4,900:60:65").unwrap();
        browser.preview_rust();
        assert!(browser.rust_line_map().is_none());
        settle(&mut browser);
        assert!(matches!(
            browser.rust_preview,
            Some(RustPreview::Ready {
                output: RustOutput::Generated(_),
                line_map: None,
            })
        ));
    }

    #[test]
    fn rust_preview_stages_only_the_draft_and_discards_an_outdated_result() {
        let root = Scratch::new();
        let mut browser = opened(root.launch(), "program");
        assert!(browser.run());
        settle(&mut browser);
        let saved = fs::read_to_string(root.0.join("snapshot")).unwrap();
        let revision = browser.document.as_ref().unwrap().revision.clone();
        let output = browser.output.clone();

        root.mark("delayed-rust");
        browser.edit("puts 'preview only'\n".into());
        browser.preview_rust();
        assert!(browser.busy() && browser.can_edit() && !browser.can_stop());
        assert!(matches!(browser.rust_preview, Some(RustPreview::Loading)));
        until(&mut browser, |_| {
            fs::read_to_string(root.0.join("rust-snapshot"))
                .is_ok_and(|draft| draft == "puts 'preview only'\n")
        });
        let path = fs::read_to_string(root.0.join("rust-stage")).unwrap();
        assert!(Path::new(&path).exists());
        assert_eq!(
            fs::read_to_string(root.0.join("rust-snapshot")).unwrap(),
            "puts 'preview only'\n"
        );
        browser.edit("puts 'updated draft'\n".into());
        root.mark("release-rust");
        settle(&mut browser);
        assert!(!Path::new(&path).exists());
        assert!(matches!(browser.rust_preview, Some(RustPreview::Stale)));

        root.mark("rust-diagnostic");
        browser.preview_rust();
        settle(&mut browser);
        assert!(matches!(
            browser.rust_preview,
            Some(RustPreview::Ready {
                output: RustOutput::Diagnostic(_),
                line_map: None
            })
        ));
        assert!(browser.error.is_none());
        assert_eq!(browser.output, output);
        assert_eq!(browser.result.as_ref().unwrap().status, "passed");
        let document = browser.document.as_ref().unwrap();
        assert_eq!(document.revision, revision);
        assert!(document.dirty());
        assert_eq!(fs::read_to_string(root.0.join("snapshot")).unwrap(), saved);
        browser.request(Intent::Select("exercise".into()));
        browser.answer(Choice::Discard);
        settle(&mut browser);
        assert!(browser.rust_preview.is_none());
    }

    #[test]
    fn v2_source_preserves_maximum_utf8_and_rejects_invalid_version_encoding_and_structure() {
        let source = format!("\t{}\n\n\t", "🌱".repeat(16383));
        assert_eq!(source.len(), 65536);
        let wire = format!(
            "version\t2\nrevision\t{}\nsource64\t{}\n",
            "a".repeat(64),
            STANDARD.encode(&source)
        );
        let records = protocol::read_records(Cursor::new(wire), Action::Open, "example").unwrap();
        assert_eq!(records.source.as_deref(), Some(source.as_str()));
        let empty = format!("version\t2\nrevision\t{}\nsource64\t\n", "a".repeat(64));
        assert_eq!(
            protocol::read_records(Cursor::new(empty), Action::Open, "id")
                .unwrap()
                .source
                .as_deref(),
            Some("")
        );
        let no_output =
            "version\t2\nstarted\tverify\tid\nexpected64\tYQ==\nactual64\t\nresult\tfailed\t0\n";
        assert_eq!(
            protocol::read_records(Cursor::new(no_output), Action::Verify, "id")
                .unwrap()
                .actual
                .as_deref(),
            Some("")
        );

        for wire in [
            "version\t1\n".to_string(),
            "source64\tZg==\n".to_string(),
            format!("version\t2\nrevision\t{}\nsource64\tZg\n", "a".repeat(64)),
            format!(
                "version\t2\nrevision\t{}\nsource64\t{}\n",
                "a".repeat(64),
                STANDARD.encode(format!("{source}a"))
            ),
            format!(
                "version\t2\nrevision\t{}\nsource64\tYQ==\nsource64\tYQ==\n",
                "a".repeat(64)
            ),
        ] {
            let mut stream = Cursor::new(wire.as_bytes());
            let got = protocol::read_records(&mut stream, Action::Open, "example").unwrap();
            assert!(got.error.is_some());
            assert_eq!(stream.position() as usize, wire.len());
        }
    }

    #[test]
    fn conflict_and_failed_autosave_keep_draft_and_revision_without_compiler_launch() {
        let root = Scratch::new();
        let mut browser = opened(root.launch(), "program");
        assert_eq!(
            browser.document.as_ref().unwrap().draft,
            "\tputs 'hi 🌱'\n\n"
        );
        let original = browser.document.as_ref().unwrap().revision.clone();
        assert!(
            !browser.save(),
            "explicit save of a clean document should do nothing"
        );
        browser.edit("puts 'different 🌱'\n\n".into());
        root.mark("conflict");
        assert!(browser.run());
        assert!(!browser.run());
        settle(&mut browser);
        assert!(browser.document.as_ref().unwrap().dirty());
        assert_eq!(browser.document.as_ref().unwrap().revision, original);
        assert_eq!(browser.conflict.as_deref(), Some("b".repeat(64).as_str()));
        assert!(!root.log().contains("run:"));
        assert!(!Path::new(
            fs::read_to_string(root.0.join("last-stage"))
                .unwrap()
                .as_str()
        )
        .exists());

        fs::remove_file(root.0.join("conflict")).unwrap();
        root.mark("save-error");
        assert!(browser.run());
        settle(&mut browser);
        assert!(browser
            .error
            .as_deref()
            .unwrap()
            .contains("cannot save fixture"));
        assert_eq!(browser.document.as_ref().unwrap().revision, original);
        assert!(!root.log().contains("run:"));

        fs::remove_file(root.0.join("save-error")).unwrap();
        let prior = root.log();
        let too_big = "🌱".repeat(16385);
        browser.edit(too_big.clone());
        assert!(browser.run());
        settle(&mut browser);
        assert_eq!(browser.document.as_ref().unwrap().draft, too_big);
        assert_eq!(root.log(), prior);
        assert!(browser.error.unwrap().contains("65536 bytes"));
    }

    #[test]
    fn malformed_job_records_are_not_mistaken_for_completion() {
        let root = Scratch::new();
        let mut browser = opened(root.launch(), "alias");
        assert_eq!(browser.document.as_ref().unwrap().id, "program");
        for record in ["duplicate-result", "duplicate-start", "missing-result"] {
            root.mark(record);
            assert!(browser.run());
            settle(&mut browser);
            assert!(browser
                .error
                .as_deref()
                .unwrap()
                .contains("Invalid learning core response"));
            assert!(browser.result.is_none());
            let token = fs::read_to_string(root.0.join("token")).unwrap();
            assert!(!Path::new(&token).parent().unwrap().exists());
            fs::remove_file(root.0.join(record)).unwrap();
        }
        assert!(browser.run());
        settle(&mut browser);
        assert_eq!(browser.output, "Hello\t🍀\n\n");
    }

    #[test]
    fn dirty_navigation_and_reset_require_a_choice_and_save_ack_controls_next_transition() {
        let root = Scratch::new();
        let mut browser = opened(root.launch(), "program");
        browser.edit("new draft\n".into());
        browser.request(Intent::Select("spec".into()));
        assert!(browser.prompt.is_some());
        browser.answer(Choice::Cancel);
        assert!(!root.log().contains("select:spec"));
        browser.request(Intent::Reset);
        browser.answer(Choice::Cancel);
        assert!(!root.log().contains("reset:"));
        browser.request(Intent::Quit);
        browser.answer(Choice::Cancel);
        assert!(!browser.ready_to_quit());
        browser.request(Intent::Select("spec".into()));
        browser.answer(Choice::Save);
        settle(&mut browser);
        assert_eq!(browser.document.as_ref().unwrap().id, "spec");
        assert_eq!(browser.job().unwrap().label, "Run specs");
        assert!(root.log().contains("save:program\nselect:spec\nopen:spec"));
        browser.request(Intent::Reset);
        browser.answer(Choice::Discard);
        settle(&mut browser);
        assert!(!browser.document.as_ref().unwrap().dirty());
        assert!(root.log().contains("reset:spec\nopen:spec"));
    }

    #[test]
    fn exercise_uses_core_comparison_and_exact_saved_snapshot() {
        let root = Scratch::new();
        let mut browser = opened(root.launch(), "exercise");
        assert_eq!(browser.job().unwrap().label, "Verify exercise");
        assert!(browser.run());
        settle(&mut browser);
        assert_eq!(browser.result.as_ref().unwrap().status, "failed");
        assert_eq!(browser.expected.as_deref(), Some("Hello, RustyRuby!\n"));
        assert_eq!(browser.actual.as_deref(), Some("Not yet\n"));
        let edit = "\tputs 'Hello, RustyRuby!' # 🌱\n\n";
        browser.edit(edit.into());
        assert!(browser.run());
        settle(&mut browser);
        assert_eq!(browser.result.as_ref().unwrap().status, "passed");
        assert_eq!(browser.actual, browser.expected);
        assert_eq!(fs::read_to_string(root.0.join("snapshot")).unwrap(), edit);
        assert!(!browser.document.as_ref().unwrap().dirty());
    }

    #[test]
    fn university_resumes_updates_progress_and_keeps_dirty_navigation_safe() {
        let root = Scratch::new();
        let mut browser = Browser::with_mode(root.launch(), true);
        assert!(browser.catalog());
        settle(&mut browser);
        assert!(browser.error.is_none(), "{:?}", browser.error);
        assert_eq!(browser.items.len(), 5);
        assert_eq!(
            browser.items[0].why.as_deref(),
            Some("See why Hello matters.")
        );
        assert_eq!(browser.document.as_ref().unwrap().id, "uni-hello");
        assert_eq!(
            browser.progress.as_ref().unwrap().next.as_deref(),
            Some("uni-hello")
        );

        assert!(browser.run());
        settle(&mut browser);
        assert_eq!(browser.result.as_ref().unwrap().status, "failed");
        assert!(browser.progress.as_ref().unwrap().completed.is_empty());
        browser.edit("puts 'Hello, RustyRuby!'\n".into());
        assert!(browser.run());
        settle(&mut browser);
        assert_eq!(browser.result.as_ref().unwrap().status, "passed");
        assert_eq!(
            browser.progress.as_ref().unwrap().next.as_deref(),
            Some("uni-collections")
        );
        assert_eq!(browser.progress.as_ref().unwrap().completed, ["uni-hello"]);

        browser.edit("unsaved change".into());
        browser.request(Intent::Select("uni-collections".into()));
        assert!(browser.prompt.is_some());
        browser.answer(Choice::Cancel);
        assert_eq!(browser.document.as_ref().unwrap().id, "uni-hello");
        browser.request(Intent::Select("uni-collections".into()));
        browser.answer(Choice::Discard);
        settle(&mut browser);
        assert_eq!(browser.document.as_ref().unwrap().id, "uni-collections");
        browser.request(Intent::Reset);
        browser.answer(Choice::Discard);
        settle(&mut browser);
        assert_eq!(browser.progress.as_ref().unwrap().completed, ["uni-hello"]);

        let mut resumed = Browser::with_mode(root.launch(), true);
        assert!(resumed.catalog());
        settle(&mut resumed);
        assert_eq!(resumed.document.as_ref().unwrap().id, "uni-collections");
        assert_eq!(resumed.progress.as_ref().unwrap().completed, ["uni-hello"]);

        fs::write(
            root.0.join("university-completed"),
            "uni-hello,uni-collections,uni-optional,uni-result,uni-parallel",
        )
        .unwrap();
        let mut finished = Browser::with_mode(root.launch(), true);
        assert!(finished.catalog());
        settle(&mut finished);
        assert!(finished.document.is_none());
        assert!(finished.progress.as_ref().unwrap().next.is_none());
        assert_eq!(
            finished.progress.as_ref().unwrap().completed.len(),
            finished.items.len()
        );
    }

    #[test]
    fn university_protocol_requires_lesson_and_progress_before_terminal_result() {
        let rows = "version\t2\nitem\tuni-hello\tHello\texercise\naction\tuni-hello\tverify\tVerify\ncategory\tuni-hello\tGetting started\n";
        let records =
            protocol::read_records(Cursor::new(rows), Action::Catalog, "university").unwrap();
        assert!(records
            .error
            .unwrap()
            .contains("incomplete University catalog"));
        let rows = "version\t2\nstarted\tverify\tuni-hello\nexpected64\tYQ==\nactual64\tYg==\nresult\tfailed\t0\n";
        let records =
            protocol::read_records(Cursor::new(rows), Action::Verify, "uni-hello").unwrap();
        assert!(records.error.unwrap().contains("unexpected record"));
    }

    #[test]
    fn quit_suppresses_queued_run_and_requests_stop_then_waits_for_descendant_eof() {
        let root = Scratch::new();
        let mut browser = opened(root.launch(), "program");
        root.mark("delayed-save");
        assert!(browser.run());
        browser.request(Intent::Quit);
        root.mark("exit-core");
        until(&mut browser, Browser::ready_to_quit);
        assert!(!root.log().contains("run:"));

        let root = Scratch::new();
        let mut browser = opened(root.launch(), "program");
        root.mark("save-error");
        root.mark("delayed-save");
        browser.edit("unsaved private draft".into());
        assert!(browser.run());
        browser.request(Intent::Quit);
        root.mark("exit-core");
        settle(&mut browser);
        assert!(!browser.ready_to_quit());
        assert!(matches!(browser.prompt, Some(Intent::Quit)));
        browser.answer(Choice::Cancel);
        assert_eq!(
            browser.document.as_ref().unwrap().draft,
            "unsaved private draft"
        );
        assert!(!root.log().contains("run:"));

        let root = Scratch::new();
        let mut browser = opened(root.launch(), "program");
        root.mark("delayed-job");
        assert!(browser.run());
        until(&mut browser, |_| root.0.join("result-written").exists());
        browser.request(Intent::Quit);
        until(&mut browser, |_| root.0.join("stop-seen").exists());
        root.mark("exit-core");
        until(&mut browser, |_| root.0.join("parent-returning").exists());
        let token = fs::read_to_string(root.0.join("token")).unwrap();
        for _ in 0..12 {
            browser.poll();
            assert!(browser.finishing() && !browser.ready_to_quit());
            assert!(Path::new(&token).exists());
            thread::sleep(Duration::from_millis(5));
        }
        root.mark("release-pipes");
        until(&mut browser, Browser::ready_to_quit);
        assert!(!Path::new(&token).exists());
    }
}
