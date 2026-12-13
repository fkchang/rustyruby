use crate::{
    process::{Launch, Pending, Request},
    protocol::{Action, Item, Job, JobResult, Progress, Records},
};

#[derive(Clone, PartialEq, Eq)]
pub enum Intent {
    Select(String),
    Reload,
    Reset,
    Quit,
}

pub enum Choice {
    Save,
    Discard,
    Cancel,
}

pub struct Document {
    pub id: String,
    pub draft: String,
    pub baseline: String,
    pub revision: String,
    pub instruction: Option<String>,
    pub expected: Option<String>,
}

impl Document {
    pub fn dirty(&self) -> bool {
        self.draft != self.baseline
    }
}

enum Next {
    None,
    Open(String),
    Intent(Intent),
    Job(Action),
}

struct Operation {
    pending: Pending,
    next: Next,
}

pub struct Browser {
    launch: Launch,
    pub university: bool,
    operation: Option<Operation>,
    closing: bool,
    pub prompt: Option<Intent>,
    pub items: Vec<Item>,
    pub progress: Option<Progress>,
    pub document: Option<Document>,
    pub output: String,
    pub output_truncated: bool,
    pub result: Option<JobResult>,
    pub expected: Option<String>,
    pub actual: Option<String>,
    pub error: Option<String>,
    pub conflict: Option<String>,
    pub document_epoch: u64,
}

impl Browser {
    pub fn new(launch: Launch) -> Self {
        Self::with_mode(launch, false)
    }

    pub fn with_mode(launch: Launch, university: bool) -> Self {
        Self {
            launch,
            university,
            operation: None,
            closing: false,
            prompt: None,
            items: Vec::new(),
            progress: None,
            document: None,
            output: String::new(),
            output_truncated: false,
            result: None,
            expected: None,
            actual: None,
            error: None,
            conflict: None,
            document_epoch: 0,
        }
    }

    pub fn workspace(&self) -> &std::path::Path {
        &self.launch.workspace
    }

    pub fn busy(&self) -> bool {
        self.operation.is_some()
    }
    pub fn finishing(&self) -> bool {
        self.closing && self.busy()
    }
    pub fn ready_to_quit(&self) -> bool {
        self.closing && !self.busy()
    }
    pub fn action(&self) -> Option<Action> {
        self.operation.as_ref().map(|op| op.pending.action)
    }
    pub fn can_act(&self) -> bool {
        !self.busy() && !self.closing && self.prompt.is_none()
    }
    pub fn can_edit(&self) -> bool {
        self.can_act() && self.document.is_some()
    }
    pub fn can_stop(&self) -> bool {
        self.operation
            .as_ref()
            .is_some_and(|op| op.pending.action.is_job() && !op.pending.stopping())
    }
    pub fn stopping(&self) -> bool {
        self.operation
            .as_ref()
            .is_some_and(|op| op.pending.stopping())
    }
    pub fn stop(&mut self) {
        if let Some(op) = &self.operation {
            op.pending.request_stop();
        }
    }
    pub fn edit(&mut self, draft: String) {
        if self.can_edit() {
            self.document.as_mut().expect("document is open").draft = draft;
        }
    }

    pub fn job(&self) -> Option<&Job> {
        let id = &self.document.as_ref()?.id;
        self.items.iter().find(|item| &item.id == id)?.job.as_ref()
    }

    pub fn catalog(&mut self) -> bool {
        self.start(
            Action::Catalog,
            if self.university {
                "university".into()
            } else {
                String::new()
            },
            Next::None,
        )
    }

    pub fn request(&mut self, intent: Intent) {
        if self.closing {
            return;
        }
        if self.busy() && intent == Intent::Quit {
            self.closing = true;
            self.stop();
            return;
        }
        if !self.can_act() {
            return;
        }
        if self.document.is_none() && matches!(intent, Intent::Reload | Intent::Reset) {
            return;
        }
        if matches!(intent, Intent::Select(ref id) if self.document.as_ref().is_some_and(|doc| &doc.id == id))
        {
            return;
        }
        if intent == Intent::Reset || self.document.as_ref().is_some_and(Document::dirty) {
            self.prompt = Some(intent);
        } else {
            self.perform(intent);
        }
    }

    pub fn answer(&mut self, choice: Choice) {
        let Some(intent) = self.prompt.take() else {
            return;
        };
        match choice {
            Choice::Cancel => {}
            Choice::Discard => self.perform(intent),
            Choice::Save if intent != Intent::Reset => {
                self.save_for(Next::Intent(intent));
            }
            Choice::Save => {}
        }
    }

    fn perform(&mut self, intent: Intent) {
        match intent {
            Intent::Select(id) => {
                self.start(Action::Select, id, Next::None);
            }
            Intent::Reload | Intent::Reset => {
                let Some(doc) = &self.document else {
                    return;
                };
                let id = doc.id.clone();
                let action = if intent == Intent::Reset {
                    Action::Reset
                } else {
                    Action::Open
                };
                self.start(action, id.clone(), Next::Open(id));
            }
            Intent::Quit => self.closing = true,
        }
    }

    pub fn save(&mut self) -> bool {
        self.document.as_ref().is_some_and(Document::dirty) && self.save_for(Next::None)
    }

    pub fn run(&mut self) -> bool {
        let Some(action) = self.job().map(|job| job.action) else {
            return false;
        };
        if !self.can_edit() {
            return false;
        }
        self.clear_outcome();
        self.save_for(Next::Job(action))
    }

    fn save_for(&mut self, next: Next) -> bool {
        if !self.can_edit() {
            return false;
        }
        let id = self.document.as_ref().expect("document is open").id.clone();
        self.start(Action::Save, id, next)
    }

    fn start(&mut self, action: Action, id: String, next: Next) -> bool {
        if !self.can_act() {
            return false;
        }
        let doc = self.document.as_ref();
        let uses_revision = action.is_job() || matches!(action, Action::Save | Action::Reset);
        let revision = if uses_revision {
            doc.expect("mutation requires an open document")
                .revision
                .clone()
        } else {
            String::new()
        };
        let draft = (action == Action::Save)
            .then(|| doc.expect("save requires an open document").draft.clone());
        self.error = None;
        self.conflict = None;
        let request = Request {
            action,
            id,
            revision,
            draft,
        };
        match Pending::start(self.launch.clone(), request) {
            Ok(pending) => {
                self.operation = Some(Operation { pending, next });
                true
            }
            Err(error) => {
                self.error = Some(format!("Cannot start learning core worker: {error}"));
                false
            }
        }
    }

    // Completion is a worker join after child exit and both pipe EOFs.
    pub fn poll(&mut self) -> bool {
        let Some(op) = self.operation.as_ref() else {
            return false;
        };
        let stop_error = op.pending.stop_error();
        if !op.pending.finished() {
            if let Some(error) = stop_error {
                self.error = Some(error);
                return true;
            }
            return false;
        }
        let Operation { pending, next } = self.operation.take().expect("finished operation");
        let action = pending.action;
        let stop_error = pending.stop_error().or(stop_error);
        match pending.finish() {
            Ok(records) => self.apply(action, next, records),
            Err(error) => self.error = Some(error),
        }
        if self.error.is_none() {
            self.error = stop_error;
        }
        if self.ready_to_quit() && self.document.as_ref().is_some_and(Document::dirty) {
            self.closing = false;
            self.prompt = Some(Intent::Quit);
        }
        true
    }

    fn apply(&mut self, action: Action, next: Next, records: Records) {
        if let Some(error) = records.error {
            self.error = Some(error);
            return;
        }
        if let Some(revision) = records.conflict {
            self.conflict = Some(revision);
            self.error = Some("The working copy changed elsewhere. Reload it to continue. Your draft is still here.".into());
            return;
        }
        match action {
            Action::Catalog => {
                self.items = records.items;
                self.progress = records.progress;
                if let Some(id) = self
                    .progress
                    .as_ref()
                    .and_then(|progress| progress.next.clone())
                {
                    self.request(Intent::Select(id));
                }
            }
            Action::Select => {
                if let Some(id) = records.selected {
                    self.start(Action::Open, id.clone(), Next::Open(id));
                }
            }
            Action::Open => {
                let Next::Open(id) = next else {
                    unreachable!("open carries its document ID");
                };
                let draft = records.source.expect("validated source");
                self.document = Some(Document {
                    id,
                    baseline: draft.clone(),
                    draft,
                    revision: records.revision.expect("validated revision"),
                    instruction: records.instruction,
                    expected: records.expected,
                });
                self.document_epoch += 1;
                self.clear_outcome();
            }
            Action::Save => {
                let doc = self.document.as_mut().expect("document is open");
                doc.revision = records.saved.expect("validated save acknowledgment");
                doc.baseline.clone_from(&doc.draft);
                if self.closing {
                    return;
                }
                match next {
                    Next::Job(action) => {
                        let id = doc.id.clone();
                        self.start(action, id, Next::None);
                    }
                    Next::Intent(intent) => self.perform(intent),
                    _ => {}
                }
            }
            Action::Reset => {
                let Next::Open(id) = next else {
                    unreachable!("reset carries its document ID");
                };
                self.start(Action::Open, id.clone(), Next::Open(id));
            }
            Action::Run | Action::RunSpecs | Action::Verify => {
                self.output = records.output;
                self.output_truncated = records.truncated;
                self.expected = records.expected;
                self.actual = records.actual;
                self.result = records.result;
                if action == Action::Verify {
                    if let Some(progress) = records.progress {
                        self.progress = Some(progress);
                    }
                }
            }
        }
    }

    fn clear_outcome(&mut self) {
        self.result = None;
        self.output.clear();
        self.output_truncated = false;
        self.expected = None;
        self.actual = None;
    }
}
