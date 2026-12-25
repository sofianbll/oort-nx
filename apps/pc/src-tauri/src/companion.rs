//! oort-core, the Swift program that holds the logic: one JSON line out, one JSON line back.

use serde_json::{json, Value};
use std::io::{BufRead, BufReader, Write};
use std::path::PathBuf;
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::mpsc::{channel, Receiver};
use std::sync::Mutex;
use std::time::Duration;

/// Longer than any answer: a folder of thousands of games reads in well under a second.
const PATIENCE: Duration = Duration::from_secs(20);

struct Running {
    child: Child,
    stdin: ChildStdin,
    lines: Receiver<String>,
}

impl Drop for Running {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

pub struct Companion {
    program: PathBuf,
    args: Vec<String>,
    running: Mutex<(u64, Option<Running>)>,
    /// Never started: every request gets this code (another Oort holds the library).
    refused: Option<&'static str>,
}

impl Companion {
    pub fn new(program: PathBuf, args: Vec<String>) -> Companion {
        Companion { program, args, running: Mutex::new((0, None)), refused: None }
    }

    pub fn refused(code: &'static str) -> Companion {
        Companion { refused: Some(code), ..Companion::new(PathBuf::new(), Vec::new()) }
    }

    fn start(&self) -> Result<Running, String> {
        let mut cmd = Command::new(&self.program);
        cmd.args(&self.args).stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::inherit());
        hide_console(&mut cmd);
        // The page says it in words; the system's own text goes to the error output.
        let mut child = cmd.spawn().map_err(|e| {
            eprintln!("oort: core-start: {e}");
            "core-start".to_string()
        })?;
        let stdin = child.stdin.take().ok_or("core-start")?;
        let stdout = child.stdout.take().ok_or("core-start")?;
        let (tx, lines) = channel();
        std::thread::spawn(move || {
            for line in BufReader::new(stdout).lines().map_while(Result::ok) {
                if tx.send(line).is_err() {
                    break;
                }
            }
        });
        Ok(Running { child, stdin, lines })
    }

    /// One request. A companion that died or hangs is replaced on the next one: what it keeps is on disk.
    pub fn ask(&self, method: &str, params: Value) -> Result<Value, String> {
        if let Some(code) = self.refused {
            return Err(code.into());
        }
        let mut guard = self.running.lock().unwrap_or_else(|e| e.into_inner());
        let (id, slot) = &mut *guard;
        *id += 1;
        if slot.is_none() {
            *slot = Some(self.start()?);
        }
        let Some(running) = slot.as_mut() else { return Err("core-start".into()) };
        let line = json!({ "id": *id, "method": method, "params": params }).to_string() + "\n";
        let reply = running
            .stdin
            .write_all(line.as_bytes())
            .and_then(|_| running.stdin.flush())
            .ok()
            .and_then(|_| running.lines.recv_timeout(PATIENCE).ok());
        let Some(reply) = reply else {
            *slot = None;
            return Err("core-lost".into());
        };
        // Not JSON, or the answer to something else: this companion lost its place.
        let Some(reply) = serde_json::from_str::<Value>(&reply).ok().filter(|r| r["id"] == json!(*id)) else {
            *slot = None;
            return Err("core-reply".into());
        };
        match reply.get("error").and_then(Value::as_str) {
            Some(code) => Err(code.to_string()),
            None => Ok(reply.get("result").cloned().unwrap_or(Value::Null)),
        }
    }
}

/// No console flashes up behind the window.
fn hide_console(_cmd: &mut Command) {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        _cmd.creation_flags(0x0800_0000); // CREATE_NO_WINDOW
    }
}

#[cfg(all(test, unix))]
mod tests {
    use super::*;

    fn fake(script: &str) -> Companion {
        Companion::new("/bin/sh".into(), vec!["-c".into(), script.into()])
    }

    #[test]
    fn answers_errors_and_a_new_start_after_a_death() {
        let c = fake(r#"while read l; do id=$(echo "$l" | sed 's/.*"id":\([0-9]*\).*/\1/'); case "$l" in *die*) exit 1;; *bad*) echo "{\"id\":$id,\"error\":\"no\"}";; *) echo "{\"id\":$id,\"result\":[1]}";; esac; done"#);
        assert_eq!(c.ask("ok", json!({})), Ok(json!([1])));
        assert_eq!(c.ask("bad", json!({})), Err("no".into()));
        assert_eq!(c.ask("die", json!({})), Err("core-lost".into()));
        assert_eq!(c.ask("ok", json!({})), Ok(json!([1])));
    }

    #[test]
    fn a_reply_to_something_else_is_not_believed() {
        let c = fake(r#"while read l; do echo '{"id":999,"result":1}'; done"#);
        assert_eq!(c.ask("ok", json!({})), Err("core-reply".into()));
        assert_eq!(Companion::new("/nowhere/oort-core".into(), vec![]).ask("ok", json!({})), Err("core-start".into()));
    }

    // Retrying after a silent core must not send the player's next request to the same process.
    #[test]
    fn a_timed_out_core_is_replaced_before_the_next_request() {
        let c = fake(
            r#"IFS= read -r first || exit
case "$first" in
    *'"method":"stall"'*) IFS= read -r next || exit; result=stale ;;
    *) result=fresh ;;
esac
printf '{"id":2,"result":"%s"}\n' "$result""#,
        );
        assert_eq!(c.ask("stall", json!({})), Err("core-lost".into()));
        assert_eq!(c.ask("retry", json!({})), Ok(json!("fresh")));
    }

    // After an out-of-order reply the player must retry with a fresh core, not the one that lost its place.
    #[test]
    fn a_mismatched_reply_discards_the_process() {
        let c = fake(
            r#"IFS= read -r first || exit
case "$first" in
    *'"method":"wrong"'*) printf '{"id":999,"result":null}\n'; IFS= read -r next || exit; result=stale ;;
    *) result=fresh ;;
esac
printf '{"id":2,"result":"%s"}\n' "$result""#,
        );
        assert_eq!(c.ask("wrong", json!({})), Err("core-reply".into()));
        assert_eq!(c.ask("retry", json!({})), Ok(json!("fresh")));
    }

    // A line that is not JSON must reach the page as an error, never take the host down. The page says Oort started
    // again: a fresh core answers the next request, not the one that sent the line.
    #[test]
    fn a_garbled_line_is_an_error_and_the_next_request_gets_a_fresh_core() {
        let c = fake(
            r#"said=fresh; while read l; do id=$(echo "$l" | sed 's/.*"id":\([0-9]*\).*/\1/'); case "$l" in *garble*) said=stale; echo 'not json';; *) echo "{\"id\":$id,\"result\":\"$said\"}";; esac; done"#,
        );
        assert_eq!(c.ask("garble", json!({})), Err("core-reply".into()));
        assert_eq!(c.ask("again", json!({})), Ok(json!("fresh")));
    }

    #[test]
    fn a_refused_core_never_starts() {
        let c = Companion::refused("already-open");
        assert_eq!(c.ask("hello", json!({})), Err("already-open".into()));
        assert!(c.running.lock().unwrap().1.is_none());
    }
}
