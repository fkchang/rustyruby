use crate::{
    process::{Launch, Pending},
    protocol::{Action, Item, JobResult, Records},
};

pub struct Browser {
    launch: Launch,
    pending: Option<Pending>,
    closing: bool,
    pub items: Vec<Item>,
    pub selected: Option<String>,
    pub source: String,
    pub source_truncated: bool,
    pub output: String,
    pub output_truncated: bool,
    pub result: Option<JobResult>,
    pub error: Option<String>,
}

impl Browser {
    pub fn new(launch: Launch) -> Self {
        Self {
            launch,
            pending: None,
            closing: false,
            items: Vec::new(),
            selected: None,
            source: String::new(),
            source_truncated: false,
            output: String::new(),
            output_truncated: false,
            result: None,
            error: None,
        }
    }

    pub fn busy(&self) -> bool {
        self.pending.is_some()
    }
    pub fn finishing(&self) -> bool {
        self.closing && self.busy()
    }
    pub fn ready_to_quit(&self) -> bool {
        self.closing && !self.busy()
    }
    pub fn request_quit(&mut self) {
        self.closing = true;
    }
    pub fn action(&self) -> Option<Action> {
        self.pending.as_ref().map(|pending| pending.action)
    }
    pub fn can_act(&self) -> bool {
        !self.busy() && !self.closing
    }
    pub fn can_run(&self) -> bool {
        self.can_act() && self.selected.is_some()
    }

    pub fn catalog(&mut self) -> bool {
        self.start(Action::Catalog, String::new())
    }
    pub fn select(&mut self, id: &str) -> bool {
        self.start(Action::Select, id.into())
    }

    pub fn run(&mut self, action: Action) -> bool {
        if !self.can_run() || !action.is_job() {
            return false;
        }
        self.output.clear();
        self.output_truncated = false;
        self.result = None;
        self.start(action, self.selected.clone().expect("selected example"))
    }

    fn start(&mut self, action: Action, id: String) -> bool {
        if !self.can_act() {
            return false;
        }
        self.error = None;
        match Pending::start(self.launch.clone(), action, id) {
            Ok(pending) => {
                self.pending = Some(pending);
                true
            }
            Err(error) => {
                self.error = Some(format!("Cannot start learning core worker: {error}"));
                false
            }
        }
    }

    // A worker only finishes after the child was reaped and both pipes reached EOF.
    pub fn poll(&mut self) -> bool {
        if !self.pending.as_ref().is_some_and(Pending::finished) {
            return false;
        }
        let pending = self.pending.take().expect("finished worker");
        let action = pending.action;
        match pending.finish() {
            Ok(records) => self.apply(action, records),
            Err(error) => self.error = Some(error),
        }
        true
    }

    fn apply(&mut self, action: Action, records: Records) {
        self.error = records.error;
        if self.error.is_some() {
            return;
        }
        match action {
            Action::Catalog => self.items = records.items,
            Action::Select => {
                self.selected = records.selected;
                self.source.clear();
                self.source_truncated = false;
                self.output.clear();
                self.output_truncated = false;
                self.result = None;
                if let Some(id) = self.selected.clone() {
                    self.start(Action::Source, id);
                }
            }
            Action::Source => {
                self.source = records.payload;
                self.source_truncated = records.truncated;
            }
            Action::Run | Action::Check => {
                self.output = records.payload;
                self.output_truncated = records.truncated;
                self.result = records.result;
            }
        }
    }
}
