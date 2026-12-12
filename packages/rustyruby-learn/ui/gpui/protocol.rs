use std::io::{self, BufRead};

pub const OUTPUT_LIMIT: usize = 4096;
const SOURCE_LIMIT: usize = 32768;
const RECORD_BYTES: usize = SOURCE_LIMIT * 4 + 16;
const ITEM_LIMIT: usize = 256;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Action {
    Catalog,
    Select,
    Source,
    Run,
    Check,
}

impl Action {
    pub fn name(self) -> &'static str {
        match self {
            Self::Catalog => "catalog",
            Self::Select => "select",
            Self::Source => "source",
            Self::Run => "run",
            Self::Check => "check",
        }
    }

    pub fn is_job(self) -> bool {
        matches!(self, Self::Run | Self::Check)
    }
}

pub struct Item {
    pub id: String,
    pub title: String,
    pub kind: String,
}

pub struct JobResult {
    pub status: String,
    pub exit_code: i32,
}

pub struct Records {
    pub items: Vec<Item>,
    pub selected: Option<String>,
    pub payload: String,
    pub truncated: bool,
    pub result: Option<JobResult>,
    pub error: Option<String>,
}

struct Decoder<'a> {
    action: Action,
    id: &'a str,
    records: Records,
    started: bool,
    core_truncated: bool,
    characters: usize,
}

impl<'a> Decoder<'a> {
    fn new(action: Action, id: &'a str) -> Self {
        Self {
            action,
            id,
            started: false,
            core_truncated: false,
            characters: 0,
            records: Records {
                items: Vec::new(),
                selected: None,
                payload: String::new(),
                truncated: false,
                result: None,
                error: None,
            },
        }
    }

    fn accept(&mut self, line: &[u8], oversized: bool) -> Result<(), &'static str> {
        let text = match std::str::from_utf8(line) {
            Ok(text) => text,
            Err(error) if oversized && error.error_len().is_none() => {
                std::str::from_utf8(&line[..error.valid_up_to()]).expect("valid UTF-8 prefix")
            }
            Err(_) => return Err("invalid UTF-8"),
        };
        let (kind, payload) = text
            .split_once('\t')
            .ok_or("expected a tab-separated record")?;
        if self.records.result.is_some() {
            return Err("extra record after result");
        }
        if oversized && !matches!(kind, "source" | "output") {
            return Err("oversized metadata record");
        }

        match kind {
            "error"
                if field(payload)
                    && !self.started
                    && self.records.items.is_empty()
                    && self.records.selected.is_none()
                    && self.characters == 0 =>
            {
                self.records.error = Some(payload.into());
            }
            "item" if self.action == Action::Catalog => {
                let [id, title, kind] = fields::<3>(payload)?;
                if self.records.items.len() == ITEM_LIMIT {
                    return Err("catalog exceeds the display limit");
                }
                if self.records.items.iter().any(|item| item.id == id) {
                    return Err("duplicate catalog ID");
                }
                self.records.items.push(Item {
                    id: id.into(),
                    title: title.into(),
                    kind: kind.into(),
                });
            }
            "selected"
                if self.action == Action::Select
                    && field(payload)
                    && self.records.selected.is_none() =>
            {
                self.records.selected = Some(payload.into());
            }
            "source" if self.action == Action::Source => {
                self.append(payload, oversized, SOURCE_LIMIT)
            }
            "started" if self.action.is_job() && !self.started => {
                let [action, id] = fields::<2>(payload)?;
                if action != self.action.name() || id != self.id {
                    return Err("job start differs from request");
                }
                self.started = true;
            }
            "output" if self.started => self.append(payload, oversized, OUTPUT_LIMIT),
            "truncated" if self.started && !self.core_truncated => {
                if payload
                    .parse::<usize>()
                    .ok()
                    .filter(|limit| *limit > 0)
                    .is_none()
                {
                    return Err("invalid truncation limit");
                }
                self.core_truncated = true;
                self.records.truncated = true;
            }
            "result" if self.started => {
                let [status, code] = fields::<2>(payload)?;
                let exit_code = code
                    .parse::<i32>()
                    .map_err(|_| "invalid result exit code")?;
                if !matches!(
                    status,
                    "passed" | "failed" | "spawn_error" | "signal" | "stream_error"
                ) {
                    return Err("invalid result status");
                }
                self.records.result = Some(JobResult {
                    status: status.into(),
                    exit_code,
                });
            }
            _ => return Err("unexpected record or action sequence"),
        }
        Ok(())
    }

    fn append(&mut self, line: &str, oversized: bool, limit: usize) {
        let remaining = limit - self.characters;
        let mut chars = line.chars().chain(std::iter::once('\n'));
        for ch in chars.by_ref().take(remaining) {
            self.records.payload.push(ch);
            self.characters += 1;
        }
        self.records.truncated |= oversized || chars.next().is_some();
    }
}

fn field(value: &str) -> bool {
    !value.is_empty() && value.len() <= 4096 && !value.contains(['\t', '\r', '\n'])
}

fn fields<const N: usize>(payload: &str) -> Result<[&str; N], &'static str> {
    let mut rest = payload.split('\t');
    let fields = std::array::from_fn(|_| rest.next().unwrap_or_default());
    if rest.next().is_some() || !fields.iter().all(|value| field(value)) {
        return Err("invalid metadata fields");
    }
    Ok(fields)
}

pub fn read_records(mut reader: impl BufRead, action: Action, id: &str) -> io::Result<Records> {
    let mut decoder = Decoder::new(action, id);
    let mut line = Vec::new();
    let mut oversized = false;
    let mut failure = None;
    loop {
        let chunk = reader.fill_buf()?;
        if chunk.is_empty() {
            break;
        }
        let newline = chunk.iter().position(|ch| *ch == b'\n');
        let end = newline.unwrap_or(chunk.len());
        let keep = end.min(RECORD_BYTES - line.len());
        line.extend_from_slice(&chunk[..keep]);
        oversized |= keep < end;
        reader.consume(end + usize::from(newline.is_some()));
        if newline.is_some() {
            if failure.is_none() {
                let result = if decoder.records.error.is_some() {
                    Err("extra record after error")
                } else {
                    decoder.accept(&line, oversized)
                };
                if let Err(error) = result {
                    failure = Some(error);
                }
            }
            line.clear();
            oversized = false;
        }
    }

    let mut records = decoder.records;
    let missing = match action {
        Action::Select if records.selected.is_none() => Some("missing selected record"),
        Action::Run | Action::Check if records.result.is_none() => Some("missing result record"),
        _ => None,
    };
    if !line.is_empty() || oversized {
        failure.get_or_insert("unterminated record");
    }
    if records.error.is_none() {
        failure = failure.or(missing);
    }
    if let Some(error) = failure {
        records.error = Some(format!("Invalid learning core response: {error}"));
        records.result = None;
    }
    Ok(records)
}
