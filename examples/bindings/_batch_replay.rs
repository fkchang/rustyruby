use serde_json::Value;
use std::collections::VecDeque;
use std::io::{BufRead, BufReader};
use std::path::Path;

#[derive(Clone, Copy)]
enum JobOutcome {
    Done(f64),
    Failed,
}

struct RecordedJob {
    name: String,
    start_ms: Option<u64>,
    result: Option<(JobOutcome, u64)>,
}

impl RecordedJob {
    fn row(&self, now: u64, labels: [&str; 3]) -> Row<'static> {
        let elapsed = |end: u64| {
            self.start_ms.map_or_else(
                || "-".to_owned(),
                |start| format!("{:.1}s", end.saturating_sub(start) as f64 / 1000.0),
            )
        };
        let (label, duration) = match self.result {
            Some((JobOutcome::Done(seconds), _)) => (labels[2], format!("{seconds:.1}s")),
            Some((JobOutcome::Failed, end)) => ("failed", elapsed(end)),
            None if self.start_ms.is_some() => (labels[1], elapsed(now)),
            None => (labels[0], "-".to_owned()),
        };
        Row::new(vec![self.name.clone(), label.to_owned(), duration])
    }
}

struct Replay {
    jobs: Vec<RecordedJob>,
    lines: VecDeque<(u64, String)>,
    tail: VecDeque<String>,
    end_ms: u64,
    status: i32,
}

impl Replay {
    fn load(path: &Path) -> io::Result<Self> {
        let file = BufReader::new(std::fs::File::open(path)?);
        let mut jobs = Vec::new();
        let mut lines = VecDeque::new();
        let mut previous = 0;
        let mut status = None;
        for (i, line) in file.lines().enumerate() {
            let invalid = |reason: &str| {
                io::Error::new(
                    io::ErrorKind::InvalidData,
                    format!("{}:{}: {reason}", path.display(), i + 1),
                )
            };
            let record: Value =
                serde_json::from_str(&line?).map_err(|e| invalid(&e.to_string()))?;
            if i == 0 {
                if record["type"] != "header" || record["version"].as_u64() != Some(1) {
                    return Err(invalid("expected a version 1 header"));
                }
                for item in record["systems"]
                    .as_array()
                    .ok_or_else(|| invalid("expected systems"))?
                {
                    let name = item
                        .as_str()
                        .filter(|s| !s.is_empty())
                        .ok_or_else(|| invalid("expected system name"))?;
                    if jobs.iter().any(|j: &RecordedJob| j.name == name) {
                        return Err(invalid("duplicate system"));
                    }
                    jobs.push(RecordedJob {
                        name: name.into(),
                        start_ms: None,
                        result: None,
                    });
                }
                continue;
            }
            let ms = record["at_ms"]
                .as_u64()
                .ok_or_else(|| invalid("expected elapsed milliseconds"))?;
            if status.is_some() || ms < previous {
                return Err(invalid("event out of order"));
            }
            previous = ms;
            match record["type"].as_str() {
                Some("line") => lines.push_back((
                    ms,
                    record["text"]
                        .as_str()
                        .ok_or_else(|| invalid("expected text"))?
                        .into(),
                )),
                Some("exit") => {
                    status = Some(
                        record["status"]
                            .as_i64()
                            .and_then(|n| i32::try_from(n).ok())
                            .ok_or_else(|| invalid("expected exit status"))?,
                    )
                }
                _ => return Err(invalid("unknown event")),
            }
        }
        Ok(Self {
            jobs,
            lines,
            tail: VecDeque::new(),
            end_ms: previous,
            status: status.ok_or_else(|| {
                io::Error::new(
                    io::ErrorKind::InvalidData,
                    "recording missing final exit event",
                )
            })?,
        })
    }

    fn advance(&mut self, now: u64) {
        while self.lines.front().is_some_and(|(ms, _)| *ms <= now) {
            let (ms, text) = self.lines.pop_front().unwrap();
            for job in &mut self.jobs {
                if text.strip_prefix("deploying ") == Some(&job.name) {
                    job.start_ms = Some(ms);
                } else if let Some(rest) = text.strip_prefix(&job.name) {
                    if rest.starts_with(" FAILED: ") {
                        job.result = Some((JobOutcome::Failed, ms));
                    } else if let Some(seconds) = rest
                        .strip_prefix(" deployed in ")
                        .and_then(|s| s.strip_suffix(" seconds"))
                        .and_then(|s| s.parse::<f64>().ok())
                    {
                        job.result = Some((JobOutcome::Done(seconds), ms));
                    }
                }
            }
            if self.tail.len() == 12 {
                self.tail.pop_front();
            }
            self.tail.push_back(text);
        }
    }
}
