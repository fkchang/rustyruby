pub mod r2r_process_stream {
use std::collections::VecDeque;
use std::io::{self, Read};
use std::os::unix::process::{CommandExt, ExitStatusExt};
use std::process::{Child, Command, ExitStatus, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Arc};
use std::thread;
use std::time::{Duration, Instant};
use rustix::process::{Pid, Signal, WaitId, WaitIdOptions};

const DRAIN_GRACE: Duration = Duration::from_millis(500);

pub struct R2rEvent {
    pub kind: String,
    pub text: String,
    pub exit_code: i64,
    pub signal_number: i64,
}

impl R2rEvent {
    fn new(kind: &str, text: impl Into<String>, exit_code: i64, signal_number: i64) -> Self {
        Self {
            kind: kind.into(), text: text.into(),
            exit_code: if kind == "exit" { exit_code } else { -1 },
            signal_number: if kind == "signal" { signal_number } else { -1 },
        }
    }
}

pub struct R2rProcess {
    child: Option<Child>,
    reader: Option<thread::JoinHandle<()>>,
    receiver: Option<mpsc::Receiver<R2rEvent>>,
    stop: Arc<AtomicBool>,
    status: Option<ExitStatus>,
    observed_exit: Option<Instant>,
    observation_error_reported: bool,
    pending: VecDeque<R2rEvent>,
    spawn_error: Option<String>,
    terminal_sent: bool,
    closed: bool,
    pid: Option<Pid>,
}

pub struct Builder {
    executable: String,
    arguments: Vec<String>,
    directory: Option<String>,
    environment: Vec<(String, Option<String>)>,
}

impl Builder {
    pub fn new(executable: String) -> Self {
        Self { executable, arguments: Vec::new(), directory: None, environment: Vec::new() }
    }

    pub fn arg(mut self, value: String) -> Self { self.arguments.push(value); self }
    pub fn cwd(mut self, value: String) -> Self { self.directory = Some(value); self }
    pub fn env(mut self, name: String, value: String) -> Self {
        self.environment.push((name, Some(value))); self
    }
    pub fn unset_env(mut self, name: String) -> Self {
        self.environment.push((name, None)); self
    }
    pub fn start(self) -> R2rProcess {
        R2rProcess::start(self.executable, self.arguments, self.directory, self.environment)
    }
}

impl R2rProcess {
    fn failed(message: String) -> Self {
        Self {
            child: None, reader: None, receiver: None,
            stop: Arc::new(AtomicBool::new(false)), status: None,
            observed_exit: None, observation_error_reported: false, pending: VecDeque::new(),
            spawn_error: Some(message), terminal_sent: false, closed: false, pid: None,
        }
    }

    fn start(executable: String, arguments: Vec<String>, directory: Option<String>,
             environment: Vec<(String, Option<String>)>) -> Self {
        let (reader, writer) = match os_pipe::pipe() {
            Ok(pair) => pair,
            Err(error) => return Self::failed(error.to_string()),
        };
        let flags = match rustix::fs::fcntl_getfl(&reader) {
            Ok(flags) => flags,
            Err(error) => return Self::failed(error.to_string()),
        };
        if let Err(error) = rustix::fs::fcntl_setfl(&reader, flags | rustix::fs::OFlags::NONBLOCK) {
            return Self::failed(error.to_string());
        }
        let stderr = match writer.try_clone() {
            Ok(copy) => copy,
            Err(error) => return Self::failed(error.to_string()),
        };
        let mut command = Command::new(executable);
        command.args(arguments).stdin(Stdio::null()).stdout(Stdio::from(writer))
            .stderr(Stdio::from(stderr)).process_group(0);
        if let Some(directory) = directory { command.current_dir(directory); }
        for (name, value) in environment {
            if let Some(value) = value { command.env(name, value); }
            else { command.env_remove(name); }
        }
        let mut child = match command.spawn() {
            Ok(child) => child,
            Err(error) => return Self::failed(error.to_string()),
        };
        let pid = Pid::from_child(&child);
        let (sender, receiver) = mpsc::channel();
        let stop = Arc::new(AtomicBool::new(false));
        let reader_stop = stop.clone();
        let handle = match thread::Builder::new().name("process-stream-reader".into())
            .spawn(move || read_lines(reader, sender, reader_stop)) {
            Ok(handle) => handle,
            Err(error) => {
                let cleanup = rustix::process::kill_process_group(pid, Signal::KILL);
                let deadline = Instant::now() + DRAIN_GRACE;
                let mut reaped = false;
                while Instant::now() < deadline {
                    match child.try_wait() {
                        Ok(Some(_)) => { reaped = true; break; }
                        Ok(None) => thread::sleep(Duration::from_millis(10)),
                        Err(_) => break,
                    }
                }
                let detail = match cleanup {
                    Ok(()) if reaped => error.to_string(),
                    Ok(()) => format!("{error}; child did not exit after KILL"),
                    Err(cleanup_error) => format!("{error}; cleanup failed: {cleanup_error}"),
                };
                return Self::failed(detail);
            }
        };
        Self {
            child: Some(child), reader: Some(handle), receiver: Some(receiver), stop,
            status: None, observed_exit: None, observation_error_reported: false, pending: VecDeque::new(),
            spawn_error: None, terminal_sent: false, closed: false, pid: Some(pid),
        }
    }

    fn observe_exit(&mut self) {
        if self.status.is_some() || self.observed_exit.is_some() || self.child.is_none() { return; }
        let options = WaitIdOptions::EXITED | WaitIdOptions::NOHANG | WaitIdOptions::NOWAIT;
        match rustix::process::waitid(WaitId::Pid(self.pid.unwrap()), options) {
            Ok(Some(_)) => self.observed_exit = Some(Instant::now()),
            Ok(None) => {},
            Err(error) => {
                if !self.observation_error_reported {
                    self.pending.push_back(R2rEvent::new("process_error", error.to_string(), 0, 0));
                    self.observation_error_reported = true;
                }
                match self.child.as_mut().unwrap().try_wait() {
                    Ok(Some(status)) => {
                        self.status = Some(status);
                        self.observed_exit = Some(Instant::now());
                    }
                    Ok(None) => {},
                    Err(_) => {},
                }
            }
        }
    }

    pub fn poll(&mut self) -> R2rEvent {
        if self.terminal_sent { return R2rEvent::new("closed", "", 0, 0); }
        if let Some(message) = self.spawn_error.take() {
            self.terminal_sent = true;
            return R2rEvent::new("spawn_error", message, 0, 0);
        }
        self.observe_exit();
        if self.observed_exit.is_some_and(|at| at.elapsed() >= DRAIN_GRACE) &&
            self.reader.as_ref().is_some_and(|handle| !handle.is_finished()) {
            self.stop.store(true, Ordering::Release);
        }
        if let Some(receiver) = &self.receiver {
            match receiver.try_recv() {
                Ok(event) => return event,
                Err(mpsc::TryRecvError::Empty) => return self.pending.pop_front()
                    .unwrap_or_else(|| R2rEvent::new("pending", "", 0, 0)),
                Err(mpsc::TryRecvError::Disconnected) => {}
            }
        }
        if let Some(event) = self.pending.pop_front() { return event; }
        self.observe_exit();
        if self.status.is_none() && self.observed_exit.is_none() {
            return R2rEvent::new("pending", "", 0, 0);
        }
        if self.status.is_none() {
            match self.child.as_mut().unwrap().wait() {
                Ok(status) => self.status = Some(status),
                Err(error) => return R2rEvent::new("process_error", error.to_string(), 0, 0),
            }
        }
        self.terminal_sent = true;
        let status = self.status.unwrap();
        if let Some(signal) = status.signal() {
            R2rEvent::new("signal", "", 0, i64::from(signal))
        } else if let Some(code) = status.code() {
            R2rEvent::new("exit", "", i64::from(code), 0)
        } else {
            R2rEvent::new("process_error", "missing child exit status", 0, 0)
        }
    }

    pub fn wait(&mut self) {
        if self.status.is_some() || self.child.is_none() { return; }
        match self.child.as_mut().unwrap().wait() {
            Ok(status) => { self.status = Some(status); self.observed_exit = Some(Instant::now()); }
            Err(error) => self.pending.push_back(R2rEvent::new("process_error", error.to_string(), 0, 0)),
        }
    }

    fn signal_group(&mut self, signal: Signal) {
        if self.status.is_some() || self.pid.is_none() { return; }
        if let Err(error) = rustix::process::kill_process_group(self.pid.unwrap(), signal) {
            if error != rustix::io::Errno::SRCH {
                self.pending.push_back(R2rEvent::new("cleanup_error", error.to_string(), 0, 0));
            }
        }
    }

    pub fn cancel(&mut self) {
        if self.child.is_none() || self.status.is_some() { return; }
        self.signal_group(Signal::TERM);
        let deadline = Instant::now() + DRAIN_GRACE;
        while Instant::now() < deadline { self.observe_exit(); thread::sleep(Duration::from_millis(10)); }
        if self.status.is_some() {
            self.pending.push_back(R2rEvent::new("cleanup_error",
                "group escalation skipped after direct child was reaped", 0, 0));
            return;
        }
        self.signal_group(Signal::KILL);
        let deadline = Instant::now() + DRAIN_GRACE;
        while self.observed_exit.is_none() && Instant::now() < deadline {
            self.observe_exit();
            thread::sleep(Duration::from_millis(10));
        }
        if self.observed_exit.is_some() { self.wait(); }
        else { self.pending.push_back(R2rEvent::new("cleanup_error", "child did not exit after KILL", 0, 0)); }
    }

    pub fn close(&mut self) {
        if self.closed { return; }
        if self.status.is_none() { self.cancel(); }
        if let Some(reader) = &self.reader {
            let deadline = Instant::now() + DRAIN_GRACE;
            while !reader.is_finished() && Instant::now() < deadline {
                thread::sleep(Duration::from_millis(10));
            }
        }
        if self.reader.as_ref().is_some_and(|reader| !reader.is_finished()) {
            self.stop.store(true, Ordering::Release);
        }
        if self.reader.as_ref().is_some_and(|reader| reader.is_finished()) {
            let _ = self.reader.take().unwrap().join();
        }
        self.closed = true;
    }
}

impl Drop for R2rProcess {
    fn drop(&mut self) { self.close(); }
}

fn read_lines(mut reader: os_pipe::PipeReader, sender: mpsc::Sender<R2rEvent>, stop: Arc<AtomicBool>) {
    let mut partial = Vec::new();
    let mut chunk = [0_u8; 16_384];
    loop {
        if stop.load(Ordering::Acquire) {
            flush_line(&mut partial, &sender);
            let _ = sender.send(R2rEvent::new("read_error", "output pipe closed before EOF", 0, 0));
            break;
        }
        match reader.read(&mut chunk) {
            Ok(0) => { flush_line(&mut partial, &sender); break; }
            Ok(count) => {
                partial.extend_from_slice(&chunk[..count]);
                while let Some(index) = partial.iter().position(|byte| *byte == b'\n') {
                    let mut line: Vec<u8> = partial.drain(..=index).collect();
                    line.pop();
                    if line.last() == Some(&b'\r') { line.pop(); }
                    let _ = sender.send(R2rEvent::new("line", String::from_utf8_lossy(&line), 0, 0));
                }
            }
            Err(error) if error.kind() == io::ErrorKind::WouldBlock => thread::sleep(Duration::from_millis(5)),
            Err(error) if error.kind() == io::ErrorKind::Interrupted => continue,
            Err(error) => {
                flush_line(&mut partial, &sender);
                let _ = sender.send(R2rEvent::new("read_error", error.to_string(), 0, 0));
                break;
            }
        }
    }
}

fn flush_line(partial: &mut Vec<u8>, sender: &mpsc::Sender<R2rEvent>) {
    if !partial.is_empty() {
        let _ = sender.send(R2rEvent::new("line", String::from_utf8_lossy(partial), 0, 0));
        partial.clear();
    }
}
}
