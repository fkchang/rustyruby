//! Embed a Herdr-owned PTY in a GPUI application. Dropping the last handle
//! detaches the hc client only; the server retains the session and its PTY.
#![forbid(unsafe_code)]
pub mod embed;
use gpui_terminal::{
    Error, ExitReport, GridSize, Result, Terminal, TerminalBuilder, TerminalSink, Transport,
};
use serde_json::{Value, json};
use std::{
    io::{self, BufRead, BufReader, Read, Write},
    process::{Child, Command, Stdio},
    sync::mpsc::{SyncSender, sync_channel},
    thread,
};

pub struct Herdr {
    client: Child,
    send: SyncSender<(u8, Vec<u8>)>,
}
const MAX: usize = 16 * 1024 * 1024;
pub fn attach(session: &str, address: &str, size: GridSize) -> Result<Terminal<Herdr>> {
    TerminalBuilder::new()
        .size(size)
        .connect(|sink| Herdr::connect(session, address, sink))
}
impl Herdr {
    fn connect(session: &str, address: &str, sink: TerminalSink) -> Result<Self> {
        let mut client = Command::new("hc")
            .args(["connect", "--session", session])
            .env_remove("HC_SOCKET")
            .env_remove("HC_TERMINAL_ID")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()?;
        let input = client.stdin.take().unwrap();
        let output = client.stdout.take().unwrap();
        let addr = address.to_owned();
        let (send, rx) = sync_channel::<(u8, Vec<u8>)>(128);
        let credit = send.clone();
        thread::spawn(move || {
            let mut input = input;
            let mut output = BufReader::new(output);
            let result = (|| -> io::Result<()> {
                let ch = handshake(&mut input, &mut output, &addr, sink.size())?;
                thread::spawn(move || {
                    for (kind, bytes) in rx {
                        if frame(&mut input, ch, kind, &bytes).is_err() {
                            break;
                        }
                    }
                });
                loop {
                    let (id, kind, bytes) = packet(&mut output)?;
                    if id != ch {
                        continue;
                    }
                    match kind {
                        0 => {
                            sink.output(&bytes);
                            if credit
                                .send((1, (bytes.len() as u32).to_le_bytes().to_vec()))
                                .is_err()
                            {
                                break;
                            }
                        }
                        2 => break,
                        _ => (),
                    }
                }
                Ok(())
            })();
            if let Err(err) = result {
                if err.kind() != io::ErrorKind::UnexpectedEof {
                    eprintln!("Herdr: {err}")
                }
            }
            sink.exited(ExitReport::new(None));
        });
        Ok(Self { client, send })
    }
    fn detach(&mut self) {
        // Never send terminal.kill or type a command into the PTY.
        let _ = self.client.kill();
        let _ = self.client.wait();
    }
}
fn frame(w: &mut impl Write, ch: u32, kind: u8, data: &[u8]) -> io::Result<()> {
    let mut msg = Vec::with_capacity(9 + data.len());
    msg.extend(ch.to_le_bytes());
    msg.push(kind);
    msg.extend(
        u32::try_from(data.len())
            .map_err(io::Error::other)?
            .to_le_bytes(),
    );
    msg.extend(data);
    w.write_all(&msg)
}
fn packet(r: &mut impl Read) -> io::Result<(u32, u8, Vec<u8>)> {
    let mut h = [0; 9];
    r.read_exact(&mut h)?;
    let len = u32::from_le_bytes(h[5..].try_into().unwrap()) as usize;
    if len > MAX {
        return Err(io::Error::other("frame too large"));
    }
    let mut bytes = vec![0; len];
    r.read_exact(&mut bytes)?;
    Ok((u32::from_le_bytes(h[..4].try_into().unwrap()), h[4], bytes))
}
fn handshake(
    w: &mut impl Write,
    r: &mut impl BufRead,
    addr: &str,
    grid: GridSize,
) -> io::Result<u32> {
    writeln!(
        w,
        "{}",
        json!({"jsonrpc":"2.0","id":1,"method":"hello","params":{"generation":1,"framed":true}})
    )?;
    let mut line = String::new();
    r.read_line(&mut line)?;
    let hello: Value = serde_json::from_str(&line)?;
    if hello["id"] != 1 || hello.get("error").is_some() {
        return Err(io::Error::other("hello failed"));
    }
    let params = json!({"terminal":addr,"cols":grid.columns,"rows":grid.rows,"history":500});
    let req = json!({"jsonrpc":"2.0","id":2,"method":"terminal.attach","params":params});
    frame(w, 0, 0, &serde_json::to_vec(&req)?)?;
    let (ch, _, data) = packet(r)?;
    let reply: Value = serde_json::from_slice(&data)?;
    if ch != 0 || reply["id"] != 2 {
        return Err(io::Error::other("invalid attach reply"));
    }
    reply["result"]["channel"]
        .as_u64()
        .and_then(|id| u32::try_from(id).ok())
        .filter(|id| *id != 0)
        .ok_or_else(|| io::Error::other("attach failed"))
}
impl Transport for Herdr {
    fn write(&mut self, data: &[u8]) -> Result<()> {
        self.send
            .try_send((0, data.to_vec()))
            .map_err(Error::transport)
    }
    fn resize(&mut self, size: GridSize) -> Result<()> {
        let cols = u16::try_from(size.columns).map_err(Error::transport)?;
        let rows = u16::try_from(size.rows).map_err(Error::transport)?;
        self.send
            .try_send((3, [cols.to_le_bytes(), rows.to_le_bytes()].concat()))
            .map_err(Error::transport)
    }
    fn terminate(&mut self) -> Result<()> {
        self.detach();
        Ok(())
    }
}
impl Drop for Herdr {
    fn drop(&mut self) {
        self.detach()
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn round_trip() {
        let mut buf = vec![];
        frame(&mut buf, 257, 3, b"abc\0").unwrap();
        assert_eq!(
            packet(&mut buf.as_slice()).unwrap(),
            (257, 3, b"abc\0".to_vec())
        );
    }
    #[test]
    fn reject_bad_frames() {
        assert!(packet(&mut &[0xff; 9][..]).is_err());
        assert!(packet(&mut &[0; 5][..]).is_err());
    }
}
