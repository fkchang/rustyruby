#[path = "../browser.rs"]
mod browser;
#[path = "../process.rs"]
mod process;
#[path = "../protocol.rs"]
mod protocol;

use browser::Browser;
use process::Launch;
use protocol::Action;
use std::{
    fs,
    path::PathBuf,
    thread,
    time::{Duration, Instant},
};

struct Sandbox(PathBuf);

impl Sandbox {
    fn new(name: &str) -> Self {
        let path = std::env::temp_dir().join(format!("learn gpui {name} {}", std::process::id()));
        fs::create_dir_all(&path).unwrap();
        Self(path)
    }

    fn browser(&self) -> Browser {
        Browser::new(Launch {
            core: std::env::var_os("LEARN_GPUI_FIXTURE").unwrap().into(),
            root: self.0.clone(),
            rustyrb: self.0.join("compiler path with spaces"),
        })
    }

    fn marker(&self, name: &str) {
        fs::write(self.0.join(name), "").unwrap();
    }
    fn has(&self, name: &str) -> bool {
        self.0.join(name).exists()
    }
    fn launches(&self) -> String {
        fs::read_to_string(self.0.join("launches")).unwrap()
    }
}

impl Drop for Sandbox {
    fn drop(&mut self) {
        self.marker("exit-core");
        self.marker("release-pipes");
    }
}

fn drive(app: &mut Browser, done: impl Fn(&Browser) -> bool) {
    let deadline = Instant::now() + Duration::from_secs(8);
    while !done(app) {
        assert!(Instant::now() < deadline, "timed out");
        app.poll();
        thread::sleep(Duration::from_millis(5));
    }
}

fn select_first(app: &mut Browser) {
    assert!(app.catalog());
    drive(app, |app| !app.busy());
    assert_eq!(app.items[0].id, "returned");
    assert!(app.select("clicked"));
    assert!(!app.select("returned"));
    assert!(!app.run(Action::Run));
    drive(app, |app| !app.busy());
    assert_eq!(app.selected.as_deref(), Some("returned"));
    assert_eq!(app.source, " \tCafe\u{301}\n\n");
}

#[test]
fn pending_result_and_close_do_not_allow_duplicates_or_exit_before_both_pipes_finish() {
    let sandbox = Sandbox::new("delayed");
    let mut app = sandbox.browser();
    select_first(&mut app);
    assert!(app.run(Action::Run));
    assert!(!app.run(Action::Check));
    assert!(!app.select("clicked"));
    drive(&mut app, |_| sandbox.has("result-written"));
    app.request_quit();
    assert!(app.finishing());
    assert!(!app.ready_to_quit());
    sandbox.marker("exit-core");
    drive(&mut app, |_| sandbox.has("parent-returning"));
    for _ in 0..16 {
        app.poll();
        assert!(app.busy() && !app.ready_to_quit());
        assert!(!app.run(Action::Run));
        thread::sleep(Duration::from_millis(5));
    }
    sandbox.marker("release-pipes");
    drive(&mut app, Browser::ready_to_quit);
    assert_eq!(app.result.unwrap().status, "passed");
    assert_eq!(
        sandbox.launches(),
        "catalog:\nselect:clicked\nsource:returned\nrun:returned\n"
    );
}

#[test]
fn failure_results_and_repeated_protocol_records_are_handled_after_drain() {
    let sandbox = Sandbox::new("invalid");
    let mut app = sandbox.browser();
    select_first(&mut app);
    assert!(app.run(Action::Check));
    drive(&mut app, |app| !app.busy());
    assert_eq!(app.result.as_ref().unwrap().status, "failed");
    assert_eq!(app.output, "result: \tactual \u{2603}\n\n");

    for variant in [
        "duplicate-start",
        "duplicate-result",
        "missing-result",
        "bad-status",
        "bad-item",
        "signal",
    ] {
        sandbox.marker(variant);
        assert!(app.run(Action::Run));
        drive(&mut app, |app| !app.busy());
        assert!(app.error.is_some(), "no error for {variant}");
        assert!(
            app.result.is_none(),
            "retained invalid result for {variant}"
        );
        fs::remove_file(sandbox.0.join(variant)).unwrap();
    }
    app.request_quit();
    assert!(app.ready_to_quit());
}

#[test]
fn protocol_keeps_opaque_payloads_bounded_and_drains_bad_records() {
    use protocol::read_records;
    use std::io::Cursor;
    let source = "source\t\tcode\tsample\u{2603}\nsource\t\n";
    let records = read_records(Cursor::new(source), Action::Source, "id").unwrap();
    assert_eq!(records.payload, "\tcode\tsample\u{2603}\n\n");
    let oversized_source = format!(
        "source\t{}\nsource\tlast line\n",
        "\u{1f600}".repeat(40_000)
    );
    let records = read_records(Cursor::new(&oversized_source), Action::Source, "id").unwrap();
    assert!(records.truncated && records.error.is_none());
    assert_eq!(records.payload.chars().count(), 32768);
    let oversized = format!(
        "started\trun\tid\noutput\t{}\nresult\tpassed\t0\n",
        "\u{1f600}".repeat(40_000)
    );
    let records = read_records(Cursor::new(&oversized), Action::Run, "id").unwrap();
    assert!(records.truncated);
    assert_eq!(records.payload.chars().count(), protocol::OUTPUT_LIMIT);
    assert_eq!(records.result.unwrap().status, "passed");

    for malformed in [
        "item\ttoo\tmany\tfields\toops\n",
        "item\tmissing\tfield\n",
        "item\tduplicate\tOne\trun\nitem\tduplicate\tTwo\trun\n",
        "error\tfirst\nerror\tsecond\n",
        "error\tbad\tmetadata\n",
        "item\tid\tunfinished",
    ] {
        let mut bytes = Cursor::new(malformed.as_bytes());
        let records = read_records(&mut bytes, Action::Catalog, "").unwrap();
        assert!(records
            .error
            .unwrap()
            .contains("Invalid learning core response"));
        assert_eq!(bytes.position(), malformed.len() as u64);
    }
}

#[test]
fn unavailable_core_reports_its_path_without_staying_busy() {
    let sandbox = Sandbox::new("missing core");
    let mut app = Browser::new(Launch {
        core: sandbox.0.join("missing binary"),
        root: sandbox.0.clone(),
        rustyrb: "...".into(),
    });
    assert!(app.catalog());
    drive(&mut app, |app| !app.busy());
    assert!(app.error.unwrap_or_default().contains("missing binary"));
}

#[test]
#[ignore = "requires coordinator-supplied shared core"]
fn supplied_shared_core_runs_through_the_same_adapter() {
    let core = std::env::var_os("LEARN_CORE").expect("LEARN_CORE");
    let mut app = Browser::new(Launch {
        core: core.into(),
        root: std::env::var_os("LEARN_ROOT").expect("LEARN_ROOT").into(),
        rustyrb: std::env::var_os("LEARN_RUSTYRB")
            .expect("LEARN_RUSTYRB")
            .into(),
    });
    assert!(app.catalog());
    drive(&mut app, |app| !app.busy());
    assert_eq!(app.items.len(), 3);
    let ids = app
        .items
        .iter()
        .map(|item| item.id.clone())
        .collect::<Vec<_>>();
    for id in ids {
        assert!(app.select(&id));
        drive(&mut app, |app| !app.busy());
        assert_eq!(app.selected, Some(id));
        assert!(!app.source.is_empty());
        for action in [Action::Run, Action::Check] {
            assert!(app.run(action));
            drive(&mut app, |app| !app.busy());
            assert!(app.error.is_none(), "{:?}", app.error);
            assert_eq!(app.result.as_ref().unwrap().status, "passed");
            assert!(!app.output.is_empty());
        }
    }
}
