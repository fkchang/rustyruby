use gpui_terminal::GridSize;
use herdr_terminal::attach;
use std::{
    env,
    thread::sleep,
    time::{Duration, Instant},
};

#[test]
#[ignore = "Run via bench/check.rb, which creates the private test process"]
fn detach_reattach() {
    let session = env::var("TEST_HERDR").unwrap();
    assert!(session.starts_with("rr-detach-"));
    let addr = env::var("TEST_PANE").unwrap();
    let initial = GridSize {
        columns: 80,
        rows: 32,
    };
    let resized = GridSize {
        columns: 95,
        rows: 37,
    };
    for (i, size) in [initial, resized].into_iter().enumerate() {
        let t = attach(&session, &addr, initial).unwrap();
        t.resize(size).unwrap();
        t.write("café\r".as_bytes()).unwrap();
        let expected = format!("reply{}:{}x{}:636166c3a9", i + 1, size.columns, size.rows);
        let deadline = Instant::now() + Duration::from_secs(6);
        loop {
            if t.with_grid(|g| (0..size.rows).any(|y| g.row_text(y).contains(&expected))) {
                break;
            }
            assert!(Instant::now() < deadline, "no {expected}");
            sleep(Duration::from_millis(10));
        }
        drop(t);
    }
}
