use base64::{engine::general_purpose::STANDARD, Engine as _};
use std::io::{self, BufRead};

pub const SOURCE_BYTES: usize = 65536;
const OUTPUT_CHARS: usize = 4096;
const OUTPUT_BYTES: usize = OUTPUT_CHARS * 4;
const RECORD_BYTES: usize = SOURCE_BYTES.div_ceil(3) * 4 + 16;
const ITEM_LIMIT: usize = 256;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Action {
    Catalog,
    Select,
    Open,
    Save,
    Rust,
    Reset,
    Run,
    RunSpecs,
    Verify,
}

impl Action {
    pub fn name(self) -> &'static str {
        match self {
            Self::Catalog => "catalog",
            Self::Select => "select",
            Self::Open => "open",
            Self::Save => "save",
            Self::Rust => "rust",
            Self::Reset => "reset",
            Self::Run => "run",
            Self::RunSpecs => "run-specs",
            Self::Verify => "verify",
        }
    }

    fn job(name: &str) -> Option<Self> {
        match name {
            "run" => Some(Self::Run),
            "run-specs" => Some(Self::RunSpecs),
            "verify" => Some(Self::Verify),
            _ => None,
        }
    }

    pub fn is_job(self) -> bool {
        Self::job(self.name()).is_some()
    }
}

pub struct Job {
    pub action: Action,
    pub label: String,
}

pub struct Item {
    pub id: String,
    pub title: String,
    pub kind: String,
    pub category: Option<String>,
    pub job: Option<Job>,
    pub why: Option<String>,
    pub hint: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Progress {
    pub next: Option<String>,
    pub completed: Vec<String>,
}

pub struct JobResult {
    pub status: String,
    pub exit_code: i32,
}

pub enum RustOutput {
    Generated(String),
    Diagnostic(String),
}

impl RustOutput {
    pub fn text(&self) -> &str {
        match self {
            Self::Generated(text) | Self::Diagnostic(text) => text,
        }
    }
}

#[derive(Default)]
pub struct Records {
    pub items: Vec<Item>,
    pub progress: Option<Progress>,
    pub selected: Option<String>,
    pub source: Option<String>,
    pub revision: Option<String>,
    pub saved: Option<String>,
    pub instruction: Option<String>,
    pub expected: Option<String>,
    pub actual: Option<String>,
    pub output: String,
    pub truncated: bool,
    pub result: Option<JobResult>,
    pub error: Option<String>,
    pub conflict: Option<String>,
    pub rust: Option<RustOutput>,
    pub linemap: Option<String>,
}

struct Decoder<'a> {
    action: Action,
    id: &'a str,
    records: Records,
    version: bool,
    count: usize,
    started: bool,
    saw_truncation: bool,
    output_chars: usize,
    university_stage: usize,
}

impl Decoder<'_> {
    fn accept(&mut self, line: &[u8], oversized: bool) -> Result<(), &'static str> {
        if !self.version {
            if line != b"version\t2" || oversized {
                return Err("incompatible protocol. Expected the learning core to emit version 2");
            }
            self.version = true;
            return Ok(());
        }

        if self.records.result.is_some()
            || self.records.error.is_some()
            || self.records.conflict.is_some()
        {
            return Err("extra record after a terminal record");
        }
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
        if self.records.rust.is_some() && kind != "linemap" {
            return Err("extra record after Rust preview");
        }
        if oversized && kind != "output" {
            return Err("record exceeds transport limit");
        }
        self.record(kind, payload, oversized)?;
        self.count = self.count.saturating_add(1);
        Ok(())
    }

    fn record(&mut self, kind: &str, payload: &str, oversized: bool) -> Result<(), &'static str> {
        let records = &mut self.records;
        let before_comparison = records.expected.is_none() && records.actual.is_none();
        match (self.action, kind) {
            (_, "error") if self.count == 0 && field(payload) => {
                records.error = Some(payload.into())
            }
            (
                Action::Save | Action::Reset | Action::Run | Action::RunSpecs | Action::Verify,
                "conflict",
            ) if self.count == 0 => records.conflict = Some(revision(payload)?),
            (Action::Catalog, "item") => {
                let [id, title, kind] = fields::<3>(payload)?;
                if self.id == "university" {
                    const IDS: [&str; 5] = [
                        "uni-hello",
                        "uni-collections",
                        "uni-optional",
                        "uni-result",
                        "uni-parallel",
                    ];
                    if self.university_stage != records.items.len() * 4
                        || records.items.len() >= IDS.len()
                        || id != IDS[records.items.len()]
                        || kind != "exercise"
                    {
                        return Err("invalid University course order");
                    }
                    self.university_stage += 1;
                }
                if records.items.len() == ITEM_LIMIT
                    || records.items.iter().any(|item| item.id == id)
                {
                    return Err("too many items or repeated catalog ID");
                }
                records.items.push(Item {
                    id: id.into(),
                    title: title.into(),
                    kind: kind.into(),
                    category: None,
                    job: None,
                    why: None,
                    hint: None,
                });
            }
            (Action::Catalog, "action") => {
                let [id, code, label] = fields::<3>(payload)?;
                if self.id == "university" {
                    if self.university_stage != records.items.len() * 4 - 3
                        || records.items.last().is_none_or(|item| item.id != id)
                        || code != "verify"
                    {
                        return Err("invalid University action order");
                    }
                    self.university_stage += 1;
                }
                let action = Action::job(code).ok_or("unknown catalog job code")?;
                let item = records
                    .items
                    .iter_mut()
                    .find(|item| item.id == id)
                    .ok_or("action without catalog item")?;
                put(
                    &mut item.job,
                    Job {
                        action,
                        label: label.into(),
                    },
                )?;
            }
            (Action::Catalog, "category") => {
                let [id, label] = fields::<2>(payload)?;
                if self.id == "university" {
                    if self.university_stage != records.items.len() * 4 - 2
                        || records.items.last().is_none_or(|item| item.id != id)
                    {
                        return Err("invalid University category order");
                    }
                    self.university_stage += 1;
                }
                let item = records
                    .items
                    .iter_mut()
                    .find(|item| item.id == id)
                    .ok_or("category without catalog item")?;
                put(&mut item.category, label.into())?;
            }
            (Action::Catalog, "lesson") if self.id == "university" => {
                let [id, why, hint] = fields::<3>(payload)?;
                if self.university_stage != records.items.len() * 4 - 1
                    || records.items.last().is_none_or(|item| item.id != id)
                    || why.chars().count() > 85
                    || hint.chars().count() > 85
                {
                    return Err("invalid University lesson order");
                }
                let item = records.items.last_mut().expect("ordered lesson has item");
                item.why = Some(why.into());
                item.hint = Some(hint.into());
                self.university_stage += 1;
            }
            (Action::Catalog, "progress")
                if self.id == "university" && self.university_stage == 20 =>
            {
                put(&mut records.progress, progress(payload)?)?;
            }
            (Action::Select, "selected") if field(payload) => {
                put(&mut records.selected, payload.into())?
            }
            (Action::Open, "revision") => put(&mut records.revision, revision(payload)?)?,
            (Action::Open, "source64") => put(&mut records.source, decode(payload, SOURCE_BYTES)?)?,
            (Action::Open, "instruction") if field(payload) => {
                put(&mut records.instruction, payload.into())?
            }
            (Action::Open, "expected64") => {
                put(&mut records.expected, decode(payload, OUTPUT_BYTES)?)?
            }
            (Action::Save | Action::Reset, "saved") => put(&mut records.saved, revision(payload)?)?,
            (Action::Rust, "rust64") => {
                records.rust = Some(RustOutput::Generated(decode(payload, SOURCE_BYTES)?));
            }
            (Action::Rust, "diagnostic64") => {
                records.rust = Some(RustOutput::Diagnostic(decode(payload, SOURCE_BYTES)?));
            }
            (Action::Rust, "linemap")
                if matches!(records.rust, Some(RustOutput::Generated(_)))
                    && payload.is_ascii()
                    && payload.len() <= SOURCE_BYTES =>
            {
                put(&mut records.linemap, payload.into())?;
            }
            (action, "started") if action.is_job() && !self.started => {
                let [code, id] = fields::<2>(payload)?;
                if code != action.name() || id != self.id {
                    return Err("job start differs from request");
                }
                self.started = true;
            }
            (_, "output") if self.started && before_comparison => {
                let mut chars = payload.chars().chain(std::iter::once('\n'));
                let remaining = OUTPUT_CHARS - self.output_chars;
                for ch in chars.by_ref().take(remaining) {
                    records.output.push(ch);
                    self.output_chars += 1;
                }
                records.truncated |= oversized || chars.next().is_some();
            }
            (_, "truncated")
                if self.started
                    && before_comparison
                    && !self.saw_truncation
                    && payload == "4096" =>
            {
                self.saw_truncation = true;
                records.truncated = true;
            }
            (Action::Verify, "expected64") if self.started && before_comparison => {
                records.expected = Some(decode(payload, OUTPUT_BYTES)?);
            }
            (Action::Verify, "actual64") if self.started && records.expected.is_some() => {
                put(&mut records.actual, decode(payload, OUTPUT_BYTES)?)?;
            }
            (Action::Verify, "progress")
                if self.started && records.actual.is_some() && self.id.starts_with("uni-") =>
            {
                put(&mut records.progress, progress(payload)?)?;
            }
            (action, "result")
                if self.started
                    && (action != Action::Verify
                        || (records.actual.is_some()
                            && (!self.id.starts_with("uni-") || records.progress.is_some()))) =>
            {
                let [status, code] = fields::<2>(payload)?;
                if !matches!(
                    status,
                    "passed"
                        | "failed"
                        | "spawn_error"
                        | "signal"
                        | "stream_error"
                        | "cancelled"
                        | "timed_out"
                ) {
                    return Err("invalid result status");
                }
                let exit_code = code.parse().map_err(|_| "invalid result exit code")?;
                records.result = Some(JobResult {
                    status: status.into(),
                    exit_code,
                });
            }
            _ => return Err("unexpected record or action sequence"),
        }
        Ok(())
    }

    fn missing(&self) -> Option<&'static str> {
        let r = &self.records;
        if !self.version {
            return Some("incompatible protocol. Expected the learning core to emit version 2");
        }
        if r.error.is_some() || r.conflict.is_some() {
            return None;
        }
        match self.action {
            Action::Catalog
                if self.id == "university" && (r.items.len() != 5 || r.progress.is_none()) =>
            {
                Some("incomplete University catalog")
            }
            Action::Select if r.selected.is_none() => Some("missing selected record"),
            Action::Open if r.source.is_none() || r.revision.is_none() => {
                Some("missing source or revision")
            }
            Action::Open if r.instruction.is_some() != r.expected.is_some() => {
                Some("incomplete exercise details")
            }
            Action::Save | Action::Reset if r.saved.is_none() => Some("missing saved revision"),
            Action::Rust if r.rust.is_none() => Some("missing Rust preview record"),
            action if action.is_job() && r.result.is_none() => Some("missing result record"),
            _ => None,
        }
    }
}

fn progress(payload: &str) -> Result<Progress, &'static str> {
    let [next, completed] = fields::<2>(payload)?;
    const IDS: [&str; 5] = [
        "uni-hello",
        "uni-collections",
        "uni-optional",
        "uni-result",
        "uni-parallel",
    ];
    let completed: Vec<String> = if completed == "-" {
        Vec::new()
    } else {
        completed.split(',').map(str::to_owned).collect()
    };
    if completed.iter().any(|id| !IDS.contains(&id.as_str()))
        || completed
            .iter()
            .enumerate()
            .any(|(index, id)| completed[..index].contains(id))
        || next
            != IDS
                .iter()
                .find(|id| !completed.iter().any(|done| done == **id))
                .copied()
                .unwrap_or("-")
    {
        return Err("invalid University progress");
    }
    Ok(Progress {
        next: (next != "-").then(|| next.into()),
        completed,
    })
}

fn put<T>(slot: &mut Option<T>, value: T) -> Result<(), &'static str> {
    if slot.is_some() {
        return Err("repeated record");
    }
    *slot = Some(value);
    Ok(())
}

fn revision(value: &str) -> Result<String, &'static str> {
    if value.len() == 64
        && value
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
    {
        Ok(value.into())
    } else {
        Err("invalid revision")
    }
}

fn decode(value: &str, max_bytes: usize) -> Result<String, &'static str> {
    if value.len() > max_bytes.div_ceil(3) * 4 {
        return Err("encoded payload exceeds limit");
    }
    let bytes = STANDARD.decode(value).map_err(|_| "invalid base64")?;
    if bytes.len() > max_bytes {
        return Err("decoded payload exceeds limit");
    }
    String::from_utf8(bytes).map_err(|_| "invalid UTF-8 payload")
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
    let mut decoder = Decoder {
        action,
        id,
        records: Records::default(),
        version: false,
        count: 0,
        started: false,
        saw_truncation: false,
        output_chars: 0,
        university_stage: 0,
    };
    let mut line = Vec::new();
    let mut oversized = false;
    let mut failure = None;
    loop {
        let chunk = reader.fill_buf()?;
        if chunk.is_empty() {
            break;
        }
        let newline = chunk.iter().position(|byte| *byte == b'\n');
        let end = newline.unwrap_or(chunk.len());
        if failure.is_none() {
            let keep = end.min(RECORD_BYTES - line.len());
            line.extend_from_slice(&chunk[..keep]);
            oversized |= keep < end;
        }
        reader.consume(end + usize::from(newline.is_some()));
        if newline.is_some() {
            if failure.is_none() {
                failure = decoder.accept(&line, oversized).err();
            }
            line.clear();
            oversized = false;
        }
    }
    if !line.is_empty() || oversized {
        failure.get_or_insert("unterminated record");
    }
    failure = failure.or_else(|| decoder.missing());
    let mut records = decoder.records;
    if let Some(error) = failure {
        records = Records {
            error: Some(format!("Invalid learning core response: {error}")),
            ..Records::default()
        };
    }
    Ok(records)
}
