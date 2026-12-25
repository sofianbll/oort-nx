//! The processes of one session on Linux (and a Mac while developing): the child in a process group of its own.

use std::collections::HashSet;
use std::os::unix::process::{CommandExt, ExitStatusExt};
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdout, Command};
use std::sync::Mutex;
use std::time::{Duration, Instant};

pub struct Tracked {
    /// Set when another program (Steam) starts the game.
    place: Option<Place>,
    child: Mutex<Option<Child>>,
    group: i32,
    code: Mutex<Option<i64>>,
}

/// What tells the processes of a game Steam starts.
struct Place {
    folder: PathBuf,
    /// The game's number at Steam.
    app: u32,
    /// Every process that ran when the session began, by its number and when it started: a number is given again later.
    before: HashSet<(i32, u64)>,
}

const LOOK: Duration = Duration::from_millis(250);

impl Tracked {
    pub fn spawn(cmd: &mut Command, folder: Option<PathBuf>) -> Result<Tracked, String> {
        Tracked::spawn_read(cmd, folder).map(|(tracked, _)| tracked)
    }

    /// `spawn`, with what the program prints when `cmd` pipes it.
    pub fn spawn_read(cmd: &mut Command, _folder: Option<PathBuf>) -> Result<(Tracked, Option<ChildStdout>), String> {
        let mut child = cmd.process_group(0).spawn().map_err(crate::not_started)?;
        let output = child.stdout.take();
        Ok((Tracked { place: None, group: child.id() as i32, child: Mutex::new(Some(child)), code: Mutex::new(None) }, output))
    }

    /// A session that another program starts (Steam): nothing is spawned. Its processes are the game's that start from
    /// now on, not a program already open in its folder. A game Steam already runs is refused: it is not
    /// what this Play starts, and waiting for another one would end in an error.
    pub fn of_folder(folder: PathBuf, app: u32) -> Result<Tracked, String> {
        let folder = std::fs::canonicalize(&folder).unwrap_or(folder);
        if folder.components().count() < 3 {
            return Err("folder-missing".into());
        }
        let all = all_processes();
        if all.iter().any(|(.., line)| of_steam(line, app)) {
            return Err("already-playing".into());
        }
        let before = all.into_iter().filter_map(|(pid, ..)| Some((pid, started(pid)?))).collect();
        Ok(Tracked { place: Some(Place { folder, app, before }), group: 0, child: Mutex::new(None), code: Mutex::new(None) })
    }

    /// Whether a process of the session runs now.
    pub fn is_running(&self) -> bool {
        match &self.place {
            Some(place) => !processes_of(place).is_empty(),
            None => self.alive(),
        }
    }

    /// Blocks until the child and everything it left in its group are gone.
    pub fn wait(&self) {
        let child = self.child.lock().unwrap_or_else(|e| e.into_inner()).take();
        if let Some(mut child) = child {
            if let Ok(status) = child.wait() {
                // A signal is no exit code; the core reads a missing one as a crash.
                *self.code.lock().unwrap_or_else(|e| e.into_inner()) =
                    status.code().or(status.signal().map(|s| 128 + s)).map(i64::from);
            }
        }
        while self.alive() {
            std::thread::sleep(LOOK);
        }
    }

    fn alive(&self) -> bool {
        unsafe { libc::kill(-self.group, 0) == 0 && !only_dead(self.group) }
    }

    pub fn exit_code(&self) -> Option<i64> {
        *self.code.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// Asks every process of the session to end, then ends what is left after `grace`.
    pub fn close(&self, grace: Duration) {
        let until = Instant::now() + grace;
        if let Some(place) = &self.place {
            let tell = |signal| processes_of(place).into_iter().for_each(|pid| unsafe { libc::kill(pid, signal); });
            tell(libc::SIGTERM);
            while self.is_running() && Instant::now() < until {
                std::thread::sleep(LOOK);
            }
            return tell(libc::SIGKILL);
        }
        unsafe { libc::kill(-self.group, libc::SIGTERM) };
        while self.alive() && Instant::now() < until {
            std::thread::sleep(LOOK);
        }
        if self.alive() {
            unsafe { libc::kill(-self.group, libc::SIGKILL) };
        }
    }
}

/// Processes started since the session began, run from the game's folder or that Steam started for it (a Windows game
/// runs inside a helper from elsewhere).
fn processes_of(place: &Place) -> Vec<i32> {
    let me = std::process::id() as i32;
    let new = |pid| started(pid).is_some_and(|at| !place.before.contains(&(pid, at)));
    all_processes()
        .into_iter()
        .filter(|(pid, program, line)| *pid != me && belongs(program, line, &place.folder, place.app) && new(*pid))
        .map(|(pid, ..)| pid)
        .collect()
}

/// When a process started, in the ticks Linux counts from the start of the computer: setting the clock changes nothing.
#[cfg(target_os = "linux")]
fn started(pid: i32) -> Option<u64> {
    start_time(&std::fs::read_to_string(format!("/proc/{pid}/stat")).ok()?)
}

// shortcut: a Mac only runs this while developing, where the process number alone is enough.
#[cfg(not(target_os = "linux"))]
fn started(_pid: i32) -> Option<u64> {
    Some(0)
}

fn belongs(program: &str, line: &[String], folder: &Path, app: u32) -> bool {
    let inside = |text: &str| Path::new(text) != folder && Path::new(text).starts_with(folder);
    inside(program)
        || of_steam(line, app)
        || line.first().is_some_and(|w| inside(w))
        // A script of the game's own, run by its interpreter.
        || INTERPRETERS.iter().any(|i| program.rsplit('/').next().is_some_and(|p| p.starts_with(i))) && line.get(1).is_some_and(|w| inside(w))
}

/// Whether Steam started this process for the game of that number: it writes both words on the command line.
fn of_steam(line: &[String], app: u32) -> bool {
    line.iter().any(|w| w == "SteamLaunch") && line.iter().any(|w| *w == format!("AppId={app}"))
}

const INTERPRETERS: [&str; 4] = ["sh", "bash", "dash", "python"];

#[cfg(target_os = "linux")]
fn all_processes() -> Vec<(i32, String, Vec<String>)> {
    let Ok(all) = std::fs::read_dir("/proc") else { return vec![] };
    all.flatten()
        .filter_map(|entry| {
            let pid = entry.file_name().to_str()?.parse().ok()?;
            // One that ended and that nobody collected has no command line.
            let line = std::fs::read(entry.path().join("cmdline")).ok().filter(|l| !l.is_empty())?;
            let program = std::fs::read_link(entry.path().join("exe")).map(|p| p.to_string_lossy().into_owned()).unwrap_or_default();
            Some((pid, program, line.split(|b| *b == 0).filter(|w| !w.is_empty()).map(|w| String::from_utf8_lossy(w).into_owned()).collect()))
        })
        .collect()
}

#[cfg(not(target_os = "linux"))]
fn all_processes() -> Vec<(i32, String, Vec<String>)> {
    let Ok(out) = Command::new("/bin/ps").args(["-axo", "pid=,command="]).output() else { return vec![] };
    String::from_utf8_lossy(&out.stdout)
        .lines()
        .filter_map(|l| {
            let (pid, command) = l.trim().split_once(' ')?;
            // A script is run by its interpreter; its path may hold spaces.
            let command = command.trim();
            let program = command.find(" /").map_or(command, |at| &command[at + 1..]).to_string();
            Some((pid.parse().ok()?, program, command.split(' ').map(str::to_string).collect()))
        })
        .collect()
}

/// Processes that ended but that nobody has collected still answer a signal: where the system's first process leaves
/// them (a container, some sandboxes), a session would never end.
#[cfg(target_os = "linux")]
fn only_dead(group: i32) -> bool {
    let Ok(all) = std::fs::read_dir("/proc") else { return false };
    let mut seen = false;
    for entry in all.flatten().filter(|e| e.file_name().to_string_lossy().bytes().all(|b| b.is_ascii_digit())) {
        let Some((state, of)) = std::fs::read_to_string(entry.path().join("stat")).ok().as_deref().and_then(state_and_group) else { continue };
        if of == group {
            if !matches!(state, 'Z' | 'X') {
                return false;
            }
            seen = true;
        }
    }
    seen
}

#[cfg(not(target_os = "linux"))]
fn only_dead(_group: i32) -> bool {
    false
}

/// `pid (name) state parent group …`, whatever the name holds.
#[cfg(any(target_os = "linux", test))]
fn state_and_group(stat: &str) -> Option<(char, i32)> {
    let mut after = after_name(stat)?;
    let state = after.next()?.chars().next()?;
    Some((state, after.nth(1)?.parse().ok()?))
}

/// The 22nd field of the same line (`starttime` in proc_pid_stat(5)); the state is the third.
#[cfg(any(target_os = "linux", test))]
fn start_time(stat: &str) -> Option<u64> {
    after_name(stat)?.nth(19)?.parse().ok()
}

#[cfg(any(target_os = "linux", test))]
fn after_name(stat: &str) -> Option<std::str::SplitWhitespace<'_>> {
    Some(stat[stat.rfind(')')? + 1..].split_whitespace())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sh(script: &str) -> Tracked {
        Tracked::spawn(Command::new("/bin/sh").args(["-c", script]), None).unwrap()
    }

    #[test]
    fn a_session_lasts_as_long_as_what_the_launcher_started() {
        let t0 = Instant::now();
        let t = sh("(sleep 1) & exit 7");
        t.wait();
        assert!(t0.elapsed() >= Duration::from_millis(900), "the child of the stub counts");
        assert_eq!(t.exit_code(), Some(7));
    }

    #[test]
    fn closing_asks_then_ends() {
        for script in ["sleep 30", "trap '' TERM; sleep 30 & wait; wait; sleep 30"] {
            let t = std::sync::Arc::new(sh(script));
            let waiter = { let t = t.clone(); std::thread::spawn(move || t.wait()) };
            std::thread::sleep(Duration::from_millis(200));
            let t0 = Instant::now();
            t.close(Duration::from_millis(600));
            waiter.join().unwrap();
            assert!(t0.elapsed() < Duration::from_secs(4), "{script}");
        }
    }

    // A force-killed game must keep the shutdown code its manifest can explain to the player.
    #[test]
    fn a_killed_game_keeps_its_signal_exit_code() {
        let t = sh("kill -KILL \"$$\"");
        t.wait();
        assert_eq!(t.exit_code(), Some(i64::from(128 + libc::SIGKILL)));
    }

    #[test]
    fn a_game_is_known_by_its_folder_or_its_number() {
        let folder = Path::new("/home/a/Steam/steamapps/common/Drift");
        let words = |t: &str| t.split(' ').map(str::to_string).collect::<Vec<_>>();
        assert!(belongs("/home/a/Steam/steamapps/common/Drift/bin/drift", &words("drift"), folder, 9));
        assert!(belongs("/usr/bin/reaper", &words("reaper SteamLaunch AppId=9 -- x"), folder, 9));
        assert!(!belongs("/usr/bin/reaper", &words("reaper SteamLaunch AppId=99 -- x"), folder, 9));
        assert!(!belongs("/home/a/Steam/steamapps/common/Drift II/drift", &words("drift"), folder, 9));
        assert!(belongs("/usr/bin/dash", &words("/bin/sh /home/a/Steam/steamapps/common/Drift/run.sh"), folder, 9));
        assert!(!belongs("/usr/bin/less", &words("less /home/a/Steam/steamapps/common/Drift/readme"), folder, 9));
        assert!(Tracked::of_folder("/".into(), 9).is_err());
    }

    /// A program the test starts itself, the way Steam or the player would. Ended with the test.
    struct Other(Child);

    impl Other {
        /// A script run by its interpreter, or words given to a shell.
        fn start(words: &[&str]) -> Other {
            Other(Command::new("/bin/sh").args(words).spawn().unwrap())
        }
        fn runs(&mut self) -> bool {
            matches!(self.0.try_wait(), Ok(None))
        }
    }

    impl Drop for Other {
        fn drop(&mut self) {
            let _ = self.0.kill();
            let _ = self.0.wait();
        }
    }

    const STAYS: &str = "while :; do sleep 0.2; done";

    /// The folder of an invented game beside the test program, with a script that stays open, and that script's path.
    fn game_folder(name: &str) -> (PathBuf, String) {
        let here = std::env::current_exe().unwrap();
        let folder = here.parent().unwrap().join(format!("oort-session-{}-{name}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        let folder = std::fs::canonicalize(folder).unwrap();
        let script = folder.join("game");
        std::fs::write(&script, STAYS).unwrap();
        (folder, script.to_string_lossy().into_owned())
    }

    // The same program twice, from the same folder: one the player had open, one Steam starts after Play.
    #[test]
    fn closing_a_steam_game_leaves_a_program_that_was_already_open() {
        let (folder, script) = game_folder("close");
        let mut open = Other::start(&[&script]);
        let t = Tracked::of_folder(folder, 990000101).unwrap();
        let mut game = Other::start(&[&script]);
        // What Steam runs from elsewhere for this game, as for a Windows game.
        let mut helper = Other::start(&["-c", STAYS, "reaper", "SteamLaunch", "AppId=990000101"]);
        assert!(t.is_running());

        t.close(Duration::from_secs(5));
        std::thread::sleep(LOOK);
        assert!(!game.runs(), "the game is closed");
        assert!(!helper.runs(), "and what Steam started for it by its number");
        assert!(open.runs(), "the program that was already open stays open");
        assert!(!t.is_running(), "the session is over");
    }

    #[test]
    fn a_program_that_was_already_open_is_not_the_game_steam_starts() {
        let (folder, script) = game_folder("wait");
        let _open = Other::start(&[&script]);
        let t = Tracked::of_folder(folder, 990000102).unwrap();
        assert!(!t.is_running(), "nothing has started since Play");
        let _game = Other::start(&[&script]);
        assert!(t.is_running(), "the game Steam started is seen");
    }

    #[test]
    fn a_game_steam_already_runs_is_not_started_again() {
        let (folder, _) = game_folder("already");
        let mut game = Other::start(&["-c", STAYS, "reaper", "SteamLaunch", "AppId=990000103"]);
        assert_eq!(Tracked::of_folder(folder.clone(), 990000103).err().as_deref(), Some("already-playing"));
        assert!(Tracked::of_folder(folder, 990000104).is_ok(), "another game may start");
        assert!(game.runs(), "it stays open");
    }

    #[test]
    fn a_state_is_read_whatever_the_name() {
        assert_eq!(state_and_group("12 (a) b (c) Z 1 77 12 0"), Some(('Z', 77)));
        assert_eq!(state_and_group("12 (sh) S 1 12 12 0"), Some(('S', 12)));
        assert_eq!(state_and_group("nothing"), None);
        let line = "12 (a) b (c) S 1 77 12 0 -1 4194304 95 0 0 0 1 2 3 4 20 0 1 0 8675309 2300000 110";
        assert_eq!((state_and_group(line), start_time(line)), (Some(('S', 77)), Some(8675309)));
        assert_eq!(start_time("12 (a) S 1 77 12 0"), None);
    }

    #[test]
    fn a_program_that_does_not_start_says_so() {
        assert!(Tracked::spawn(&mut Command::new("/nowhere/game"), None).is_err());
    }
}
