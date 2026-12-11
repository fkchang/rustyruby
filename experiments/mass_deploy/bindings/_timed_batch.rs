use ratatui::crossterm::event::{self, Event, KeyCode, KeyEventKind, KeyModifiers};
use ratatui::layout::{Constraint, Direction, Layout};
use ratatui::style::{Color, Stylize};
use ratatui::widgets::{Block, Paragraph, Row, Table};
use std::io;
use std::time::{Duration, Instant};

struct JobSpec {
    label: &'static str,
    duration_ms: u64,
}

struct BatchSpec {
    title: &'static str,
    note: &'static str,
    headers: [&'static str; 3],
    statuses: [&'static str; 3],
    confirm: &'static str,
    spinner: &'static str,
    success: &'static str,
    cancelled: &'static str,
    start_key: char,
    cancel_key: char,
    quit_key: char,
    stages: Vec<Vec<JobSpec>>,
}

enum Phase {
    Confirming,
    Running(Instant),
    Done,
    Cancelled,
}

struct ScheduledJob {
    label: &'static str,
    start: Duration,
    end: Duration,
}

// Jobs in the same group share a start time. The next group starts as soon
// as the longest job in this group finishes, even if a redraw is delayed.
fn schedule(stages: &[Vec<JobSpec>]) -> (Vec<ScheduledJob>, Duration) {
    let mut start = Duration::ZERO;
    let mut jobs = Vec::new();
    for group in stages {
        let mut group_end = start;
        for job in group {
            let end = start + Duration::from_millis(job.duration_ms);
            jobs.push(ScheduledJob {
                label: job.label,
                start,
                end,
            });
            group_end = group_end.max(end);
        }
        start = group_end;
    }
    (jobs, start)
}

impl ScheduledJob {
    fn row(&self, elapsed: Option<Duration>, statuses: [&'static str; 3]) -> Row<'_> {
        let [pending, running, done] = statuses;
        let (status, duration, color) = match elapsed {
            Some(t) if t >= self.end => (done, self.end - self.start, Color::Green),
            Some(t) if t >= self.start => (running, t - self.start, Color::Cyan),
            _ => return Row::new(vec![self.label, pending, "-"]),
        };
        Row::new(vec![
            self.label.to_owned(),
            status.to_owned(),
            format!("{:.1}s", duration.as_secs_f64()),
        ])
        .fg(color)
    }
}

// Optional names select candidates from the Ruby plan. Their stage and
// order still come from that plan, regardless of the command-line order.
fn run_batch(mut spec: BatchSpec) -> io::Result<()> {
    let mut args = std::env::args_os().skip(1).peekable();
    let mut replay = if args.peek().is_some_and(|arg| arg == "--replay") {
        args.next();
        let path = args
            .next()
            .filter(|_| args.peek().is_none())
            .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "usage: --replay PATH"))?;
        Some(Replay::load(Path::new(&path))?)
    } else {
        None
    };
    if args.peek().is_some_and(|arg| arg == "--test") {
        args.next();
    }
    let candidates: Vec<_> = args.collect();
    if !candidates.is_empty() {
        for name in &candidates {
            if !spec
                .stages
                .iter()
                .flatten()
                .any(|job| std::ffi::OsStr::new(job.label) == name)
            {
                return Err(io::Error::new(
                    io::ErrorKind::InvalidInput,
                    format!(
                        "unknown candidate {:?}; select names from the batch plan",
                        name
                    ),
                ));
            }
        }
        for stage in &mut spec.stages {
            stage.retain(|job| {
                candidates
                    .iter()
                    .any(|name| std::ffi::OsStr::new(job.label) == name)
            });
        }
    }
    let manual =
        std::env::var_os("RUSTYRUBY_MANUAL_CLOCK").as_deref() == Some(std::ffi::OsStr::new("1"));
    let (jobs, finish) = schedule(&spec.stages);
    let finish = replay
        .as_ref()
        .map_or(finish, |r| Duration::from_millis(r.end_ms));
    let mut phase = Phase::Confirming;
    let mut ticks = Duration::ZERO;
    ratatui::run(|terminal| -> io::Result<()> {
        loop {
            let elapsed = match phase {
                Phase::Running(started) => Some(if manual {
                    ticks
                } else {
                    started.elapsed() + ticks
                }),
                Phase::Done => Some(finish),
                _ => None,
            };
            if elapsed.is_some_and(|t| t >= finish) {
                phase = Phase::Done;
            }
            let ms = elapsed.unwrap_or_default().min(finish).as_millis() as u64;
            if let (Some(record), Some(_)) = (&mut replay, elapsed) {
                record.advance(ms);
            }
            terminal.draw(|frame| {
                let outer = Block::bordered().title(spec.title);
                let inner = outer.inner(frame.area());
                frame.render_widget(outer, frame.area());
                let regions = Layout::default()
                    .direction(Direction::Vertical)
                    .constraints([
                        Constraint::Length(1),
                        Constraint::Min(0),
                        Constraint::Length(if replay.is_some() {
                            13.min(inner.height.saturating_sub(6))
                        } else {
                            0
                        }),
                        Constraint::Length(1),
                        Constraint::Length(1),
                    ])
                    .split(inner);
                frame.render_widget(Paragraph::new(spec.note).italic(), regions[0]);
                let table = Table::new(
                    match &replay {
                        Some(record) => record
                            .jobs
                            .iter()
                            .map(|job| job.row(ms, spec.statuses))
                            .collect::<Vec<_>>(),
                        None => jobs
                            .iter()
                            .map(|job| job.row(elapsed, spec.statuses))
                            .collect(),
                    },
                    [
                        Constraint::Fill(1),
                        Constraint::Length(12),
                        Constraint::Length(9),
                    ],
                )
                .header(Row::new(spec.headers).bold())
                .column_spacing(1);
                frame.render_widget(table, regions[1]);
                if let Some(record) = &replay {
                    let height = regions[2].height.saturating_sub(1) as usize;
                    let tail = record
                        .tail
                        .iter()
                        .skip(record.tail.len().saturating_sub(height))
                        .cloned()
                        .collect::<Vec<_>>()
                        .join("\n");
                    frame.render_widget(
                        Paragraph::new(tail).block(Block::new().title("Recorded output")),
                        regions[2],
                    );
                }
                let message = match phase {
                    Phase::Confirming if replay.is_some() => "Replay recorded session?".to_owned(),
                    Phase::Confirming => spec.confirm.to_owned(),
                    Phase::Cancelled => spec.cancelled.to_owned(),
                    Phase::Done if replay.as_ref().is_some_and(|r| r.status != 0) => format!(
                        "Deployment failed (exit {})",
                        replay.as_ref().unwrap().status
                    ),
                    Phase::Done => spec.success.to_owned(),
                    Phase::Running(_) => {
                        let index = elapsed.unwrap_or_default().as_millis() / 125 % 4;
                        format!("{} {}", ["|", "/", "-", "\\"][index as usize], spec.spinner)
                    }
                };
                frame.render_widget(Paragraph::new(message).bold(), regions[3]);
                let help = if matches!(phase, Phase::Confirming) {
                    format!(
                        "{} start   {} cancel   {} quit",
                        spec.start_key, spec.cancel_key, spec.quit_key
                    )
                } else {
                    format!(
                        "{} quit{}",
                        spec.quit_key,
                        if replay.is_some() && matches!(phase, Phase::Running(_)) {
                            "   End skip to finish"
                        } else {
                            ""
                        }
                    )
                };
                frame.render_widget(Paragraph::new(help).dim(), regions[4]);
            })?;
            if matches!(phase, Phase::Running(_))
                && !manual
                && !event::poll(Duration::from_millis(100))?
            {
                continue;
            }
            if let Event::Key(key) = event::read()? {
                if key.kind != KeyEventKind::Press {
                    continue;
                }
                if key.modifiers.contains(KeyModifiers::CONTROL) && key.code == KeyCode::Char('c') {
                    break;
                }
                if key.code == KeyCode::End
                    && replay.is_some()
                    && matches!(phase, Phase::Running(_))
                {
                    ticks = finish;
                }
                if let KeyCode::Char(ch) = key.code {
                    if ch == spec.quit_key {
                        break;
                    }
                    match phase {
                        Phase::Confirming if ch == spec.start_key => {
                            phase = Phase::Running(Instant::now())
                        }
                        Phase::Confirming if ch == spec.cancel_key => phase = Phase::Cancelled,
                        Phase::Running(_) if manual && ch == '.' => ticks += Duration::from_secs(1),
                        _ => (),
                    }
                }
            }
        }
        Ok(())
    })
}
