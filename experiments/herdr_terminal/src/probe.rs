use super::*;
use serde_json::json;
use std::io::Write;
fn mark(data: serde_json::Value) {
    let path = std::path::PathBuf::from(std::env::var_os("LAB_DIR").unwrap()).join("samples");
    let mut out = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(path)
        .unwrap();
    out.write_all(format!("{data}\n").as_bytes()).unwrap();
}
fn wheel(window: &mut Window, cx: &mut App, lines: f32) {
    let scroll = ScrollEvent {
        position: point(px(40.), px(40.)),
        delta: ScrollDelta::Lines(point(0., lines)),
        ..Default::default()
    };
    window.dispatch_event(PlatformInput::Scroll(scroll), cx);
}
pub(super) fn run(ids: Vec<String>, probe: Probe, window: &mut Window, cx: &mut Context<Host>) {
    cx.spawn_in(window, async move |this, cx| {
        macro_rules! sleep {
            ($ms:expr) => { cx.background_executor().timer(Duration::from_millis($ms)).await }
        }
        macro_rules! send {
            ($b:expr) => {
                this.update_in(cx, |host, _, cx| {
                    host.views.last().unwrap().read(cx).terminal().write($b)
                }).unwrap().unwrap()
            }
        }
        macro_rules! wait {
            ($goal:expr) => {{
                let start = Instant::now();
                let goal = $goal;
                while probe.borrow().line != goal {
                    if start.elapsed().as_secs() > 15 {
                        let state = this.update_in(cx, |host, w, cx| {
                            let t = host.views.last().unwrap().read(cx).terminal();
                            t.with_grid(|g| json!({
                                "active": w.is_window_active(), "visible": w.is_visible(),
                                "grid": g.row_text(0).chars().take(6).collect::<String>(),
                                "offset": g.display_offset()
                            }))
                        }).unwrap();
                        mark(json!({"phase":"error", "state": state,
                            "message":format!("wanted {}, saw {}", goal, probe.borrow().line)}));
                        return
                    }
                    sleep!(8);
                }
            }}
        }
        macro_rules! command {
            ($byte:expr, $goal:expr) => {{
                let start = Instant::now();
                send!($byte);
                wait!($goal);
                (probe.borrow().stamp.unwrap() - start).as_secs_f64()
            }}
        }
        let mut visits = vec![];
        for (i, id) in ids.iter().enumerate() {
            let start = Instant::now();
            if i > 0 {
                this.update_in(cx, |host, w, cx| host.mount(id, w, cx)).unwrap()
            }
            send!(b"V");
            wait!("V00001");
            visits.push(start.elapsed().as_secs_f64() * 1000.);
        }
        sleep!(600);
        let (grid, count) = this.update_in(cx, |host, _, cx| {
            (host.views.last().unwrap().read(cx).terminal().size(), host.views.len())
        }).unwrap();
        mark(json!({"phase":"idle", "visits":visits, "mounted":count,
                    "cols":grid.columns, "rows":grid.rows}));
        sleep!(2000);
        mark(json!({"phase":"spinner"}));
        let _ = command!(b"S", "S00024");
        mark(json!({"phase":"redraw"}));
        probe.borrow_mut().frames = 0;
        let secs = command!(b"F", "F00120");
        mark(json!({"phase":"fill", "fps":probe.borrow().frames as f64 / secs}));
        let _ = command!(b"H", "H00001");
        sleep!(600);
        mark(json!({"phase":"history"}));
        sleep!(1000);
        mark(json!({"phase":"scroll"}));
        probe.borrow_mut().frames = 0;
        let start = Instant::now();
        for i in 1..=120 {
            let at = Duration::from_secs_f64(i as f64 / 60.);
            cx.background_executor().timer(at.saturating_sub(start.elapsed())).await;
            this.update_in(cx, |_, w, cx| wheel(w, cx, 3.)).unwrap();
        }
        let (offset, last) = this.update_in(cx, |host, _, cx| {
            host.views.last().unwrap().read(cx).terminal().with_grid(|g| {
                (g.display_offset(), g.row_text(0).chars().take(6).collect::<String>())
            })
        }).unwrap();
        wait!(last);
        mark(json!({"phase":"keys", "fps":probe.borrow().frames as f64/start.elapsed().as_secs_f64(),
                    "offset":offset}));
        this.update_in(cx, |_, w, cx| wheel(w, cx, -360.)).unwrap();
        sleep!(120);
        let mut keys = vec![];
        for i in 1..=20 {
            keys.push(command!(b"K", format!("K{i:05}")) * 1000.);
            sleep!(19);
        }
        mark(json!({"phase":"bulk", "keys":keys}));
        let secs = command!(b"B", "B00001");
        mark(json!({"phase":"end", "mbps":4.096 / secs}));
    }).detach()
}
