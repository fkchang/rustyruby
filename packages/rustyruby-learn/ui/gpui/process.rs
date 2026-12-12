use crate::protocol::{self, Action, Records};
use std::{
    io::{self, BufReader, Read},
    path::PathBuf,
    process::{Command, Stdio},
    sync::mpsc::sync_channel,
    thread::{self, JoinHandle},
};

#[derive(Clone)]
pub struct Launch {
    pub core: PathBuf,
    pub root: PathBuf,
    pub rustyrb: PathBuf,
}

pub struct Pending {
    pub action: Action,
    worker: JoinHandle<Result<Records, String>>,
}

impl Pending {
    pub fn start(launch: Launch, action: Action, id: String) -> io::Result<Self> {
        let worker = thread::Builder::new()
            .name("learning core".into())
            .spawn(move || collect(launch, action, &id))?;
        Ok(Self { action, worker })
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

fn collect(launch: Launch, action: Action, id: &str) -> Result<Records, String> {
    thread::scope(|scope| {
        // Allocate the second reader before starting the core. Failure to
        // allocate it must not leave an undrained or unreaped child.
        let (send, receive) = sync_channel(1);
        let diagnostics = thread::Builder::new()
            .name("learning core stderr".into())
            .spawn_scoped(scope, move || match receive.recv() {
                Ok(stderr) => drain_diagnostics(stderr),
                Err(_) => Ok(String::new()),
            })
            .map_err(|error| format!("Cannot start learning core diagnostic reader: {error}"))?;
        let mut child = Command::new(&launch.core)
            .arg(action.name())
            .arg(&launch.root)
            .arg(id)
            .arg(&launch.rustyrb)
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
        let stdout = child.stdout.take().expect("piped stdout");
        let stderr = child.stderr.take().expect("piped stderr");
        let _ = send.send(stderr);
        drop(send);

        let output = protocol::read_records(BufReader::new(stdout), action, id);
        let exit = child.wait();
        let diagnostics = diagnostics.join();
        let exit = exit.map_err(|error| format!("Cannot wait for learning core: {error}"))?;
        let output =
            output.map_err(|error| format!("Cannot read learning core output: {error}"))?;
        let diagnostics = diagnostics
            .map_err(|_| "Learning core diagnostic reader stopped.".to_owned())?
            .map_err(|error| format!("Cannot read learning core diagnostics: {error}"))?;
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
