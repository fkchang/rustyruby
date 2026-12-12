use crate::{
    protocol::{self, Action, Records},
    r2r_learn_workspace as workspace,
};
use std::{
    io::{self, BufReader, Read},
    path::PathBuf,
    process::{Command, Stdio},
    sync::{
        atomic::{AtomicBool, Ordering},
        mpsc::sync_channel,
        Arc, Mutex,
    },
    thread::{self, JoinHandle},
    time::Duration,
};

#[derive(Clone)]
pub struct Launch {
    pub core: PathBuf,
    pub root: PathBuf,
    pub rustyrb: PathBuf,
    pub workspace: PathBuf,
}

pub struct Request {
    pub action: Action,
    pub id: String,
    pub revision: String,
    pub draft: Option<String>,
}

#[derive(Default)]
struct Stop {
    requested: AtomicBool,
    error: Mutex<Option<String>>,
}

pub struct Pending {
    pub action: Action,
    stop: Arc<Stop>,
    worker: JoinHandle<Result<Records, String>>,
}

impl Pending {
    pub fn start(launch: Launch, request: Request) -> io::Result<Self> {
        let action = request.action;
        let stop = Arc::new(Stop::default());
        let worker_stop = stop.clone();
        let worker = thread::Builder::new()
            .name("learning core".into())
            .spawn(move || collect(launch, request, worker_stop))?;
        Ok(Self {
            action,
            stop,
            worker,
        })
    }

    pub fn request_stop(&self) {
        if self.action.is_job() {
            self.stop.requested.store(true, Ordering::Release);
        }
    }
    pub fn stopping(&self) -> bool {
        self.stop.requested.load(Ordering::Acquire)
    }
    pub fn stop_error(&self) -> Option<String> {
        self.stop.error.lock().unwrap().take()
    }
    pub fn finished(&self) -> bool {
        self.worker.is_finished()
    }
    pub fn finish(self) -> Result<Records, String> {
        self.worker
            .join()
            .unwrap_or_else(|_| Err("The learning core worker stopped unexpectedly.".into()))
    }
}

struct Resource {
    path: String,
    cleanup: fn(&str),
}

impl Resource {
    fn new(path: String, cleanup: fn(&str)) -> Result<Self, String> {
        if let Some(error) = path.strip_prefix("error\t") {
            return Err(error.into());
        }
        Ok(Self { path, cleanup })
    }
}

impl Drop for Resource {
    fn drop(&mut self) {
        (self.cleanup)(&self.path);
    }
}

fn collect(launch: Launch, req: Request, stop: Arc<Stop>) -> Result<Records, String> {
    let stage = req
        .draft
        .as_deref()
        .map(|draft| Resource::new(workspace::stage(draft), workspace::cleanup_stage))
        .transpose()?;
    let token = req
        .action
        .is_job()
        .then(|| {
            Resource::new(
                workspace::create_stop_token(),
                workspace::cleanup_stop_token,
            )
        })
        .transpose()?;
    thread::scope(|scope| {
        // Allocate both readers before starting any child. Each channel carries
        // a single pipe handle; neither reader queues the child's output.
        let (send_out, receive_out) = sync_channel(1);
        let (send_err, receive_err) = sync_channel(1);
        let action = req.action;
        let id = &req.id;
        let output = thread::Builder::new()
            .name("learning stdout".into())
            .spawn_scoped(scope, move || match receive_out.recv() {
                Ok(stdout) => protocol::read_records(BufReader::new(stdout), action, id),
                Err(_) => Ok(Records::default()),
            })
            .map_err(|err| format!("Cannot start learning output reader: {err}"))?;
        let diagnostics = thread::Builder::new()
            .name("learning stderr".into())
            .spawn_scoped(scope, move || match receive_err.recv() {
                Ok(stderr) => drain_diagnostics(stderr),
                Err(_) => Ok(String::new()),
            })
            .map_err(|err| format!("Cannot start learning diagnostic reader: {err}"))?;

        let mut child = Command::new(&launch.core)
            .arg(req.action.name())
            .arg(&launch.root)
            .arg(&req.id)
            .arg(&launch.rustyrb)
            .arg(&launch.workspace)
            .arg(&req.revision)
            .arg(stage.as_ref().map_or("", |resource| &resource.path))
            .arg(token.as_ref().map_or("", |resource| &resource.path))
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .map_err(|error| {
                format!(
                    "Cannot start learning core at {}: {error}",
                    launch.core.display()
                )
            })?;
        let _ = send_out.send(child.stdout.take().expect("piped stdout"));
        let _ = send_err.send(child.stderr.take().expect("piped stderr"));
        drop((send_out, send_err));

        let mut stop_sent = false;
        let mut exit = None;
        while exit.is_none() || !output.is_finished() || !diagnostics.is_finished() {
            if !stop_sent && stop.requested.load(Ordering::Acquire) {
                if let Some(token) = &token {
                    let response = workspace::request_stop(&token.path);
                    if let Some(error) = response.strip_prefix("error\t") {
                        *stop.error.lock().unwrap() = Some(format!(
                            "Could not request Stop: {error}. Waiting for the learning core."
                        ));
                    }
                }
                stop_sent = true;
            }
            if exit.is_none() {
                match child.try_wait() {
                    Ok(status) => exit = status.map(Ok),
                    Err(_) => exit = Some(child.wait()),
                }
            }
            if exit.is_none() || !output.is_finished() || !diagnostics.is_finished() {
                thread::sleep(Duration::from_millis(15));
            }
        }

        let output = output.join();
        let diagnostics = diagnostics.join();
        let exit = exit
            .expect("reaped core")
            .map_err(|error| format!("Cannot wait for learning core: {error}"))?;
        let output = output
            .map_err(|_| "Learning core output reader stopped.".to_owned())?
            .map_err(|error| format!("Cannot read learning core output: {error}"))?;
        let diagnostics = diagnostics
            .map_err(|_| "Learning core diagnostic reader stopped.".to_owned())?
            .map_err(|error| format!("Cannot read learning core diagnostics: {error}"))?;

        if exit.code() == Some(2) && (output.error.is_some() || output.conflict.is_some()) {
            return Ok(output);
        }
        if !exit.success() {
            let detail = output
                .error
                .or_else(|| (!diagnostics.is_empty()).then_some(diagnostics));
            let message = format!("Learning core exited with {exit}");
            return Err(detail
                .map(|detail| format!("{message}: {detail}"))
                .unwrap_or(message));
        }
        Ok(output)
    })
    // Stage and Stop token are released only after both readers and the child.
}

fn drain_diagnostics(mut reader: impl Read) -> io::Result<String> {
    let mut buffer = [0; 8192];
    let mut retained = Vec::new();
    loop {
        let consumed = reader.read(&mut buffer)?;
        if consumed == 0 {
            break;
        }
        let keep = consumed.min(4096 - retained.len());
        retained.extend_from_slice(&buffer[..keep]);
    }
    Ok(String::from_utf8_lossy(&retained).trim().to_owned())
}
