// The processes of one session on Windows.
//
// Taken from Padwake (https://github.com/ddoinn/padwake), app/src-tauri/src/games/session.rs at 91cfdef65abbbfc685814685c32face0fdff6b78.
// Copyright (c) 2026 ddoinn, MIT License (see apps/pc/NOTICE).
// Changes here: the caller chooses where output goes; a second job keeps a child that breaks away, and a spawned
// session is that job alone, no longer whatever runs from the game's folder; `of_folder` follows what Steam starts,
// by folder, creation time and a handle kept on each process; `open`, `with_appear`, usage and window lookup are
// left out.

//! A session's processes, without Tauri.
//! - A session Oort starts is a Windows job object: the spawned child and all it starts in turn. A second job inside
//!   it allows a launcher to break away (its CreateProcess would fail otherwise); the outer one does not, so that
//!   child leaves the inner job only and stays in the session.
//! - A session Steam starts has no job. Its processes are those run from the game's folder and created after the
//!   session began. Each is held by an open handle from the moment it is seen: Windows gives a held pid to no other
//!   process, so what is asked or ended later is that process.
//! - Tracking a job is an OS wait: its completion port reports "no active processes", and the job's own count says
//!   whether the session is over.
//! - Closing asks first (WM_CLOSE to the top-level windows of the session's processes, like their X button), waits,
//!   then ends what is left: the job, or Steam's processes by their handles. A program that only shares the folder,
//!   the name or the look of a window is never asked and never ended.

use std::os::windows::io::AsRawHandle;
use std::os::windows::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{ChildStdout, Command};
use std::sync::{Mutex, MutexGuard};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use windows::core::{BOOL, PCWSTR, PWSTR};
use windows::Win32::Foundation::{
    CloseHandle, FILETIME, HANDLE, HWND, INVALID_HANDLE_VALUE, LPARAM, STILL_ACTIVE, WAIT_TIMEOUT, WPARAM,
};
use windows::Win32::System::Diagnostics::ToolHelp::{
    CreateToolhelp32Snapshot, Process32FirstW, Process32NextW, Thread32First, Thread32Next, PROCESSENTRY32W,
    TH32CS_SNAPPROCESS, TH32CS_SNAPTHREAD, THREADENTRY32,
};
use windows::Win32::System::JobObjects::{
    AssignProcessToJobObject, CreateJobObjectW, IsProcessInJob, JobObjectAssociateCompletionPortInformation,
    JobObjectBasicAccountingInformation, JobObjectBasicProcessIdList, JobObjectExtendedLimitInformation,
    QueryInformationJobObject, SetInformationJobObject, TerminateJobObject, JOBOBJECT_ASSOCIATE_COMPLETION_PORT,
    JOBOBJECT_BASIC_ACCOUNTING_INFORMATION, JOBOBJECT_EXTENDED_LIMIT_INFORMATION, JOB_OBJECT_LIMIT_BREAKAWAY_OK,
};
use windows::Win32::System::Threading::{
    GetCurrentProcessId, GetExitCodeProcess, GetProcessTimes, OpenProcess, OpenThread, QueryFullProcessImageNameW,
    ResumeThread, TerminateProcess, WaitForMultipleObjects, WaitForSingleObject, CREATE_NO_WINDOW, CREATE_SUSPENDED,
    INFINITE, PROCESS_NAME_WIN32, PROCESS_QUERY_LIMITED_INFORMATION, PROCESS_SYNCHRONIZE, PROCESS_TERMINATE,
    THREAD_SUSPEND_RESUME,
};
use windows::Win32::System::IO::{CreateIoCompletionPort, GetQueuedCompletionStatus, OVERLAPPED};
use windows::Win32::UI::WindowsAndMessaging::{
    EnumWindows, GetWindow, GetWindowThreadProcessId, IsWindowVisible, PostMessageW, GW_OWNER, WM_CLOSE,
};

/// JOB_OBJECT_MSG_ACTIVE_PROCESS_ZERO (in SystemServices, not worth a feature for one number).
const MSG_ACTIVE_PROCESS_ZERO: u32 = 4;
/// Job messages are notifications Windows may drop, so the waiter also looks at the job's count this often.
const RECHECK: u32 = 60_000;
/// And this soon after "no active processes", in case the message ran ahead of the count.
const SOON: u32 = 1_000;
/// Windows waits on this many handles at a time (MAXIMUM_WAIT_OBJECTS).
const WAIT_AT_ONCE: usize = 64;

/// A kernel handle, closed on drop. Handles may be used from any thread.
pub(crate) struct Owned(isize);
unsafe impl Send for Owned {}
unsafe impl Sync for Owned {}
impl Owned {
    fn new(h: HANDLE) -> Self {
        Owned(h.0 as isize)
    }
    pub(crate) fn get(&self) -> HANDLE {
        HANDLE(self.0 as _)
    }
}
impl Drop for Owned {
    fn drop(&mut self) {
        unsafe {
            let _ = CloseHandle(self.get());
        }
    }
}

/// The processes of one session.
pub struct Tracked {
    /// What Oort started and all it starts in turn, also a child that asked to break away. Empty for a game Steam
    /// starts.
    job: Owned,
    /// Inside `job`, and the one that allows breaking away. Only kept open.
    _inner: Owned,
    port: Owned,
    /// false if Windows refused to put the child in the job (then the child's own handle is waited on), or there is
    /// no child (`of_folder`)
    in_job: bool,
    /// the spawned child; keeping its handle open keeps its pid from being reused. `None` for a game Steam starts.
    child: Option<Owned>,
    /// 0 without a child
    pid: u32,
    /// The folder of a game Steam starts. `None` for a session Oort starts: its job says what is its own.
    folder: Option<PathBuf>,
    /// When the session began, counted like a process's creation time.
    since: u64,
    /// The processes of a game Steam starts that run now, each held since it was first seen.
    seen: Mutex<Vec<Held>>,
}

impl Tracked {
    /// Spawns `cmd` suspended, puts it in a new job and lets it run. Its children join the job by themselves, and a
    /// child that breaks away (some launchers ask to) stays in it too. The game's folder is not needed: no process is
    /// taken for the session's because of where it runs from.
    pub fn spawn(cmd: &mut Command, folder: Option<PathBuf>) -> Result<Tracked, String> {
        Tracked::spawn_read(cmd, folder).map(|(tracked, _)| tracked)
    }

    /// `spawn`, with what the program prints when `cmd` pipes it.
    pub fn spawn_read(cmd: &mut Command, _folder: Option<PathBuf>) -> Result<(Tracked, Option<ChildStdout>), String> {
        unsafe {
            let (job, inner) = (new_job()?, new_job()?);
            let port =
                Owned::new(CreateIoCompletionPort(INVALID_HANDLE_VALUE, None, 0, 1).map_err(|e| format!("port: {e}"))?);
            let assoc = JOBOBJECT_ASSOCIATE_COMPLETION_PORT { CompletionKey: std::ptr::null_mut(), CompletionPort: port.get() };
            set_info(&job, JobObjectAssociateCompletionPortInformation, &assoc)?;
            // without this a launcher asking CreateProcess to break away would fail to start the game at all
            allow_breakaway(&inner)?;

            let mut child = cmd
                // no console flashes up behind the window
                .creation_flags(CREATE_SUSPENDED.0 | CREATE_NO_WINDOW.0)
                .spawn()
                .map_err(crate::not_started)?;
            let pid = child.id();
            let process = HANDLE(child.as_raw_handle() as _);
            // A handle of our own, since Child closes its handle on drop. Taken while the program has not run yet: one
            // that cannot be followed is not started.
            let own = match OpenProcess(PROCESS_SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_TERMINATE, false, pid) {
                Ok(own) => Owned::new(own),
                Err(e) => {
                    let _ = child.kill();
                    let _ = child.wait();
                    return Err(format!("opening {pid}: {e}"));
                }
            };
            // the outer job first: a job goes inside another only if its processes are already there
            let in_job = AssignProcessToJobObject(job.get(), process).is_ok();
            if in_job && AssignProcessToJobObject(inner.get(), process).is_err() {
                // Windows would not nest them: one job then, which allows breaking away. Such a child is no longer
                // the session's, and is neither waited for nor closed.
                let _ = allow_breakaway(&job);
            }
            resume_threads(pid);
            let output = child.stdout.take();
            drop(child);
            let child = Some(own);
            Ok((Tracked { job, _inner: inner, port, in_job, child, pid, folder: None, since: 0, seen: Mutex::default() }, output))
        }
    }

    /// A session that another program starts (Steam): nothing is spawned. Its processes are the ones run from the
    /// game's folder that were created from now on, not the ones already open there.
    pub fn of_folder(folder: PathBuf, _app: u32) -> Result<Tracked, String> {
        let folder = Some(std::fs::canonicalize(&folder).unwrap_or(folder)).filter(|f| trackable(f)).ok_or("folder-missing")?;
        unsafe {
            let (job, inner) = (new_job()?, new_job()?);
            let port = Owned::new(CreateIoCompletionPort(INVALID_HANDLE_VALUE, None, 0, 1).map_err(|e| format!("port: {e}"))?);
            let (folder, since) = (Some(folder), now());
            Ok(Tracked { job, _inner: inner, port, in_job: false, child: None, pid: 0, folder, since, seen: Mutex::default() })
        }
    }

    /// Whether a process of the session runs now.
    pub fn is_running(&self) -> bool {
        match &self.folder {
            Some(folder) => !self.look(folder).is_empty(),
            None if self.in_job => self.active_in_job() != 0,
            None => self.child.as_ref().is_some_and(runs),
        }
    }

    /// Blocks until the session is over: the job is empty or, outside a job, the child has exited; for a game Steam
    /// starts, none of its processes runs. An OS wait throughout.
    pub fn wait(&self) {
        if self.folder.is_some() {
            loop {
                let held = self.hold();
                if held.is_empty() {
                    return;
                }
                wait_all(&held, None);
            }
        }
        if self.in_job {
            self.wait_job_empty();
        } else if let Some(child) = &self.child {
            unsafe { WaitForSingleObject(child.get(), INFINITE) };
        }
    }

    fn wait_job_empty(&self) {
        let mut look = RECHECK;
        while self.active_in_job() != 0 {
            let (mut msg, mut key, mut ov) = (0u32, 0usize, std::ptr::null_mut::<OVERLAPPED>());
            let got = unsafe { GetQueuedCompletionStatus(self.port.get(), &mut msg, &mut key, &mut ov, look) };
            // "No active processes" also comes from the job inside this one, when a launcher leaves and the game it
            // let go plays on: the message only wakes the waiter, the count of this job decides.
            look = if got.is_ok() && msg == MSG_ACTIVE_PROCESS_ZERO { SOON } else { RECHECK };
        }
    }

    fn active_in_job(&self) -> u32 {
        let mut info = JOBOBJECT_BASIC_ACCOUNTING_INFORMATION::default();
        let ok = unsafe {
            QueryInformationJobObject(
                Some(self.job.get()),
                JobObjectBasicAccountingInformation,
                &mut info as *mut _ as _,
                std::mem::size_of_val(&info) as u32,
                None,
            )
        };
        if ok.is_ok() {
            info.ActiveProcesses
        } else {
            0
        }
    }

    /// The spawned process's exit code, once it has exited. A launcher stub's code is the stub's, not the game's; a
    /// game opened by its link (`open`) has none.
    pub fn exit_code(&self) -> Option<i64> {
        let child = self.child.as_ref()?;
        let mut code = 0u32;
        unsafe { GetExitCodeProcess(child.get(), &mut code) }.ok()?;
        (code != STILL_ACTIVE.0 as u32).then_some(i64::from(code))
    }

    /// The pids in the job now. One may be another program's by the time it is used: `hold` asks each process.
    fn job_pids(&self) -> Vec<u32> {
        // a header of two u32s, then one usize per pid
        let mut buf = vec![0usize; 1026];
        let ok = unsafe {
            QueryInformationJobObject(
                Some(self.job.get()),
                JobObjectBasicProcessIdList,
                buf.as_mut_ptr() as _,
                (buf.len() * std::mem::size_of::<usize>()) as u32,
                None,
            )
        };
        if ok.is_err() {
            return vec![];
        }
        let n = buf[0] >> 32; // NumberOfProcessIdsInList, the second u32
        buf[1..=n.min(1025)].iter().map(|&p| p as u32).collect()
    }

    /// Whether a process is in the session's job. Asked of its handle, so of that very process.
    fn has(&self, held: &Held) -> bool {
        let mut in_job = BOOL(0);
        let answered = unsafe { IsProcessInJob(held.handle.get(), Some(self.job.get()), &mut in_job) }.is_ok();
        answered && in_job.as_bool()
    }

    /// The processes of a game Steam starts that run now. One joins when it is first seen run from the game's folder,
    /// created after the session began. From then on it is held, and is the session's until it exits.
    fn look(&self, folder: &Path) -> MutexGuard<'_, Vec<Held>> {
        let mut seen = self.seen.lock().unwrap_or_else(|e| e.into_inner());
        seen.retain(Held::runs);
        for p in processes_under(folder) {
            // a pid held here is that process still: it is not looked at twice
            if seen.iter().any(|held| held.pid == p.pid) {
                continue;
            }
            if let Some(held) = Held::open(p.pid).filter(|held| held.started_in(folder, self.since)) {
                seen.push(held);
            }
        }
        seen
    }

    /// The session's processes that run now, each on a handle of the caller's own: it may wait on them for long.
    fn hold(&self) -> Vec<Held> {
        if let Some(folder) = &self.folder {
            // opened by a pid that is held: the same process
            return self.look(folder).iter().filter_map(|held| Held::open(held.pid)).collect();
        }
        if !self.in_job {
            // the child's own handle keeps its pid
            return self.child.iter().filter(|child| runs(child)).filter_map(|_| Held::open(self.pid)).collect();
        }
        self.job_pids().into_iter().filter_map(Held::open).filter(|held| self.has(held)).collect()
    }

    /// Gives `act` the windows a player sees of the session's processes, front to back, and `ours`, which says whether a
    /// window is still one of theirs: to be asked just before anything is done to it. The processes are held until
    /// `act` returns, so none of their pids goes to another program meanwhile.
    pub fn with_windows<T>(&self, act: impl FnOnce(Vec<isize>, &dyn Fn(isize) -> bool) -> T) -> T {
        let held = self.hold();
        let pids: Vec<u32> = held.iter().map(|held| held.pid).collect();
        let ours = |window: isize| {
            let mut owner = 0;
            unsafe { GetWindowThreadProcessId(HWND(window as _), Some(&mut owner)) };
            pids.contains(&owner)
        };
        // EnumWindows gives them front to back
        act(top_windows(&pids), &ours)
    }

    /// Closes the session like its windows' X buttons: WM_CLOSE to every visible top-level window of its processes,
    /// then up to `grace` for them to exit, then ends what is left: the job, the child, or what Steam started.
    pub fn close(&self, grace: Duration) {
        let until = Instant::now() + grace;
        let mut asked: Vec<u32> = Vec::new();
        loop {
            let held = self.hold();
            if held.is_empty() {
                if self.in_job && self.active_in_job() != 0 {
                    // the job holds a process that could not be opened: it cannot be asked, and is ended below
                    break;
                }
                return;
            }
            // a process that joined while the others were leaving is asked too, each one once
            let new: Vec<u32> = held.iter().map(|held| held.pid).filter(|pid| !asked.contains(pid)).collect();
            for w in top_windows(&new) {
                let (window, mut owner) = (HWND(w as _), 0);
                unsafe {
                    // the pids are held, a window is not: it is asked only if it is still one of theirs
                    GetWindowThreadProcessId(window, Some(&mut owner));
                    if new.contains(&owner) {
                        let _ = PostMessageW(Some(window), WM_CLOSE, WPARAM(0), LPARAM(0));
                    }
                }
            }
            asked.extend(new);
            wait_all(&held, Some(until));
            if held.iter().any(Held::runs) {
                break;
            }
        }
        if self.folder.is_some() {
            self.hold().iter().for_each(Held::end);
        } else if self.in_job {
            unsafe {
                let _ = TerminateJobObject(self.job.get(), 1);
            }
        } else if let Some(child) = &self.child {
            unsafe {
                let _ = TerminateProcess(child.get(), 1);
            }
        }
    }
}

/// A process held by an open handle: Windows gives its pid to no other process meanwhile.
struct Held {
    pid: u32,
    handle: Owned,
}

impl Held {
    /// Opens `pid` to wait for the process and, where Windows allows, to end it. Which process that is has to be known
    /// otherwise: from a handle that already holds the pid, or by asking this one (`started_in`, `Tracked::has`).
    fn open(pid: u32) -> Option<Held> {
        let open = |rights| unsafe { OpenProcess(rights, false, pid) }.ok();
        let rights = PROCESS_SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION;
        open(rights | PROCESS_TERMINATE).or_else(|| open(rights)).map(|handle| Held { pid, handle: Owned::new(handle) })
    }

    fn runs(&self) -> bool {
        runs(&self.handle)
    }

    /// Asked of the handle, so of this very process: it runs, it was created at `since` or later, and its image is in
    /// `folder`.
    fn started_in(&self, folder: &Path, since: u64) -> bool {
        self.runs()
            && created(self.handle.get()).is_some_and(|at| at >= since)
            && image_of(self.handle.get()).is_some_and(|image| inside(&image, folder))
    }

    fn end(&self) {
        unsafe {
            let _ = TerminateProcess(self.handle.get(), 1);
        }
    }
}

/// Whether the process of this handle has not exited.
fn runs(process: &Owned) -> bool {
    let state = unsafe { WaitForSingleObject(process.get(), 0) };
    state == WAIT_TIMEOUT
}

/// Waits until every process of `held` has exited, or until `until`.
fn wait_all(held: &[Held], until: Option<Instant>) {
    for some in held.chunks(WAIT_AT_ONCE) {
        let handles: Vec<HANDLE> = some.iter().map(|held| held.handle.get()).collect();
        let left = |until: Instant| until.saturating_duration_since(Instant::now()).as_millis().min(u128::from(INFINITE - 1)) as u32;
        unsafe { WaitForMultipleObjects(&handles, true, until.map_or(INFINITE, left)) };
    }
}

/// When a process was created, in the 100 ns Windows counts from 1601.
fn created(process: HANDLE) -> Option<u64> {
    let (mut at, mut exit, mut kernel, mut user) = (FILETIME::default(), FILETIME::default(), FILETIME::default(), FILETIME::default());
    unsafe { GetProcessTimes(process, &mut at, &mut exit, &mut kernel, &mut user) }.ok()?;
    Some((u64::from(at.dwHighDateTime) << 32) | u64::from(at.dwLowDateTime))
}

/// Now, counted like a process's creation time.
fn now() -> u64 {
    // from 1601 to 1970, in seconds
    const TO_1970: u64 = 11_644_473_600;
    let since = SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default();
    (since.as_secs() + TO_1970) * 10_000_000 + u64::from(since.subsec_nanos() / 100)
}

fn new_job() -> Result<Owned, String> {
    unsafe { CreateJobObjectW(None, PCWSTR::null()) }.map(Owned::new).map_err(|e| format!("job: {e}"))
}

fn allow_breakaway(job: &Owned) -> Result<(), String> {
    let mut limits = JOBOBJECT_EXTENDED_LIMIT_INFORMATION::default();
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_BREAKAWAY_OK;
    set_info(job, JobObjectExtendedLimitInformation, &limits)
}

fn set_info<T>(job: &Owned, class: windows::Win32::System::JobObjects::JOBOBJECTINFOCLASS, info: &T) -> Result<(), String> {
    unsafe { SetInformationJobObject(job.get(), class, info as *const T as _, std::mem::size_of::<T>() as u32) }
        .map_err(|e| format!("job settings: {e}"))
}

/// Resumes the threads of a process started suspended (it has one).
fn resume_threads(pid: u32) {
    unsafe {
        let Ok(snap) = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0) else { return };
        let snap = Owned::new(snap);
        let mut t = THREADENTRY32 { dwSize: std::mem::size_of::<THREADENTRY32>() as u32, ..Default::default() };
        let mut more = Thread32First(snap.get(), &mut t).is_ok();
        while more {
            if t.th32OwnerProcessID == pid {
                if let Ok(h) = OpenThread(THREAD_SUSPEND_RESUME, false, t.th32ThreadID) {
                    let h = Owned::new(h);
                    ResumeThread(h.get());
                }
            }
            more = Thread32Next(snap.get(), &mut t).is_ok();
        }
    }
}

// ---------- processes and folders ----------

/// A running process and its image path.
#[derive(Debug, Clone, PartialEq)]
pub struct Proc {
    pub pid: u32,
    pub image: PathBuf,
}

/// Every process whose image path can be read (most can, with limited query rights), except this app.
pub fn processes() -> Vec<Proc> {
    let me = unsafe { GetCurrentProcessId() };
    let mut out = Vec::new();
    unsafe {
        let Ok(snap) = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) else { return out };
        let snap = Owned::new(snap);
        let mut e = PROCESSENTRY32W { dwSize: std::mem::size_of::<PROCESSENTRY32W>() as u32, ..Default::default() };
        let mut more = Process32FirstW(snap.get(), &mut e).is_ok();
        while more {
            let pid = e.th32ProcessID;
            if pid != 0 && pid != 4 && pid != me {
                if let Ok(h) = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid) {
                    let h = Owned::new(h);
                    if let Some(image) = image_of(h.get()) {
                        out.push(Proc { pid, image });
                    }
                }
            }
            more = Process32NextW(snap.get(), &mut e).is_ok();
        }
    }
    out
}

fn image_of(h: HANDLE) -> Option<PathBuf> {
    let mut buf = [0u16; 1024];
    let mut len = buf.len() as u32;
    unsafe { QueryFullProcessImageNameW(h, PROCESS_NAME_WIN32, PWSTR(buf.as_mut_ptr()), &mut len) }.ok()?;
    Some(PathBuf::from(String::from_utf16_lossy(&buf[..len as usize])))
}

/// The processes that may be run from `folder`, by the letters of their paths: a first sorting, which `inside`
/// then settles for each one.
pub fn processes_under(folder: &Path) -> Vec<Proc> {
    select_under(processes(), folder)
}

/// The processes whose image is inside `folder` (at any depth).
pub fn select_under(all: Vec<Proc>, folder: &Path) -> Vec<Proc> {
    all.into_iter().filter(|p| is_under(&p.image, folder)).collect()
}

/// True if `image` is in `folder` on the disk itself. Both are read back as the disk names them, then compared
/// letter for letter: in a directory that tells `Game` from `game`, those are two folders, and however a path is
/// spelled elsewhere, it is the same folder. What cannot be read back is not in the folder.
fn inside(image: &Path, folder: &Path) -> bool {
    is_under(image, folder)
        && match (std::fs::canonicalize(image), std::fs::canonicalize(folder)) {
            (Ok(image), Ok(folder)) => is_under_as_named(&image, &folder),
            _ => false,
        }
}

/// `is_under` for two paths as the disk names them: letter for letter, but for the drive's.
fn is_under_as_named(image: &Path, folder: &Path) -> bool {
    let parts = |p: &Path| {
        let text = p.to_string_lossy().replace('/', "\\");
        let text = text.strip_prefix(r"\\?\").unwrap_or(&text).trim_end_matches('\\');
        text.split('\\').map(str::to_string).collect::<Vec<String>>()
    };
    let (image, folder) = (parts(image), parts(folder));
    !folder[0].is_empty()
        && image.len() > folder.len()
        && image[0].eq_ignore_ascii_case(&folder[0])
        && image[1..folder.len()] == folder[1..]
}

/// True if `image` is inside `folder` by the letters of the two paths: compared case-insensitively, component by
/// component, so `Games\Hades` does not take `Games\Hades II`.
pub fn is_under(image: &Path, folder: &Path) -> bool {
    let norm = |p: &Path| {
        let s = p.to_string_lossy().replace('/', "\\").to_lowercase();
        let s = s.strip_prefix(r"\\?\").map(str::to_string).unwrap_or(s);
        s.trim_end_matches('\\').to_string()
    };
    let (image, folder) = (norm(image), norm(folder));
    !folder.is_empty() && image.len() > folder.len() + 1 && image.starts_with(&folder) && image[folder.len()..].starts_with('\\')
}

/// A folder is only tracked if it is a real game folder: never a drive root, where "processes from the folder" would be
/// everything on the drive.
pub fn trackable(folder: &Path) -> bool {
    use std::path::Component;
    folder.is_absolute() && folder.components().filter(|c| matches!(c, Component::Normal(_))).count() >= 1
}

// ---------- windows ----------

/// The visible, unowned top-level windows of `pids`: the ones with an X button a player would press.
pub fn top_windows(pids: &[u32]) -> Vec<isize> {
    struct Find<'a> {
        pids: &'a [u32],
        found: Vec<isize>,
    }
    unsafe extern "system" fn each(hwnd: HWND, lp: LPARAM) -> BOOL {
        let f = unsafe { &mut *(lp.0 as *mut Find) };
        let mut pid = 0;
        unsafe { GetWindowThreadProcessId(hwnd, Some(&mut pid)) };
        if f.pids.contains(&pid)
            && unsafe { IsWindowVisible(hwnd) }.as_bool()
            && unsafe { GetWindow(hwnd, GW_OWNER) }.map_or(true, |o| o.0.is_null())
        {
            f.found.push(hwnd.0 as isize);
        }
        BOOL(1)
    }
    let mut f = Find { pids, found: Vec::new() };
    if !pids.is_empty() {
        unsafe {
            let _ = EnumWindows(Some(each), LPARAM(&mut f as *mut Find as isize));
        }
    }
    f.found
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn folder_matching_is_by_component_and_case_insensitive() {
        let f = Path::new(r"W:\games-test\Hades");
        assert!(is_under(Path::new(r"W:\games-test\Hades\Hades.exe"), f));
        assert!(is_under(Path::new(r"w:\GAMES-TEST\hades\x64\bin\Hades.exe"), f));
        assert!(is_under(Path::new(r"\\?\W:\games-test\Hades\Hades.exe"), f));
        assert!(is_under(Path::new(r"W:\games-test\Hades\Hades.exe"), Path::new(r"W:\games-test\Hades\")));
        assert!(is_under(Path::new("W:/games-test/Hades/Hades.exe"), f));
        // a sibling whose name starts the same is another game
        assert!(!is_under(Path::new(r"W:\games-test\Hades II\Hades2.exe"), f));
        assert!(!is_under(Path::new(r"W:\games-test\Hades"), f), "the folder itself is not a process in it");
        assert!(!is_under(Path::new(r"C:\Windows\explorer.exe"), f));
        assert!(!is_under(Path::new(r"W:\games-test\Hades\x.exe"), Path::new("")));
    }

    #[test]
    fn select_under_keeps_only_the_folder() {
        let p = |pid, s: &str| Proc { pid, image: PathBuf::from(s) };
        let all = vec![
            p(1, r"W:\Games\Celeste\Celeste.exe"),
            p(2, r"W:\Games\Celeste\launcher\stub.exe"),
            p(3, r"W:\Games\Celeste 2\Celeste.exe"),
            p(4, r"C:\Program Files\Steam\steam.exe"),
        ];
        let got: Vec<u32> = select_under(all, Path::new(r"W:\Games\Celeste")).iter().map(|p| p.pid).collect();
        assert_eq!(got, vec![1, 2]);
    }

    #[test]
    fn drive_roots_are_never_tracked() {
        assert!(!trackable(Path::new(r"C:\")));
        assert!(!trackable(Path::new("relative")));
        assert!(trackable(Path::new(r"C:\Games\Hades")));
    }

    #[test]
    fn as_the_disk_names_them_folders_match_letter_for_letter() {
        let f = Path::new(r"\\?\W:\games-test\Hades");
        assert!(is_under_as_named(Path::new(r"\\?\W:\games-test\Hades\x64\Hades.exe"), f));
        assert!(is_under_as_named(Path::new(r"\\?\w:\games-test\Hades\Hades.exe"), f), "a drive has one letter, in either case");
        assert!(is_under_as_named(Path::new(r"\\?\W:\games-test\Hades\Hades.exe"), Path::new(r"W:\games-test\Hades\")));
        // where the disk tells them apart, another spelling is another folder
        assert!(!is_under_as_named(Path::new(r"\\?\W:\games-test\hades\Hades.exe"), f));
        assert!(!is_under_as_named(Path::new(r"\\?\W:\Games-Test\Hades\Hades.exe"), f));
        assert!(!is_under_as_named(Path::new(r"\\?\W:\games-test\Hades II\Hades2.exe"), f));
        assert!(!is_under_as_named(Path::new(r"\\?\W:\games-test\Hades"), f), "the folder itself is not a process in it");
        assert!(!is_under_as_named(Path::new(r"\\?\W:\games-test\Hades\x.exe"), Path::new("")));
    }

    // ---------- with real programs ----------
    // The invented game of the installed proofs (tests/windows/FakeGame.cs): it does what the .play file beside it says.

    use std::io::Write;
    use std::process::{Child, Stdio};
    use std::sync::{Arc, OnceLock};

    /// An empty folder of this test's own beside the test program, as the disk names it: the temporary folder may be
    /// spelled with a short name (`RUNNER~1`), which a process image then carries and no folder matches.
    fn room(name: &str) -> PathBuf {
        let here = std::env::current_exe().unwrap();
        let room = here.parent().unwrap().join(format!("oort-session-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&room);
        std::fs::create_dir_all(&room).unwrap();
        let real = std::fs::canonicalize(&room).unwrap();
        let text = real.to_string_lossy();
        // programs are started the way a player's are, without the `\\?\` in front
        PathBuf::from(text.strip_prefix(r"\\?\").unwrap_or(&text).to_string())
    }

    /// The invented game, compiled once with the C# compiler Windows comes with, as the installed proof does.
    fn game() -> &'static Path {
        static GAME: OnceLock<PathBuf> = OnceLock::new();
        GAME.get_or_init(|| {
            let source = Path::new(env!("CARGO_MANIFEST_DIR")).join(r"..\tests\windows\FakeGame.cs");
            let compiler = Path::new(&std::env::var("SystemRoot").unwrap()).join(r"Microsoft.NET\Framework64\v4.0.30319\csc.exe");
            let out = room("tools").join("FakeGame.exe");
            let done = Command::new(&compiler)
                .args(["/nologo", "/target:winexe", "/r:System.Windows.Forms.dll", "/r:System.Drawing.dll"])
                .arg(format!("/out:{}", out.display()))
                .arg(&source)
                .output()
                .unwrap_or_else(|e| panic!("{}: {e}", compiler.display()));
            assert!(done.status.success(), "csc: {}", String::from_utf8_lossy(&done.stdout));
            out
        })
    }

    /// Puts the invented game in `folder` under `name`, with what it does.
    fn put(folder: &Path, name: &str, does: &[&str]) -> PathBuf {
        std::fs::create_dir_all(folder).unwrap();
        let program = folder.join(format!("{name}.exe"));
        std::fs::copy(game(), &program).unwrap();
        std::fs::write(folder.join(format!("{name}.play")), does.join("\r\n")).unwrap();
        program
    }

    /// A program the test starts itself, the way anything but the session would: nothing of it is the session's.
    /// Ended with the test.
    struct Other(Child);

    fn start(program: &Path) -> Other {
        let mut cmd = Command::new(program);
        cmd.current_dir(program.parent().unwrap()).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null());
        Other(cmd.spawn().unwrap())
    }

    impl Other {
        fn runs(&mut self) -> bool {
            matches!(self.0.try_wait(), Ok(None))
        }
        fn has_window(&self) -> bool {
            !top_windows(&[self.0.id()]).is_empty()
        }
        /// Still open, window and all: neither asked to close nor ended.
        fn is_untouched(&mut self) -> bool {
            self.runs() && self.has_window()
        }
    }

    impl Drop for Other {
        fn drop(&mut self) {
            let _ = self.0.kill();
            let _ = self.0.wait();
        }
    }

    /// A session of `program`, started as the host starts a game: its folder is the program's.
    fn session(program: &Path) -> Arc<Tracked> {
        let mut cmd = Command::new(program);
        cmd.current_dir(program.parent().unwrap()).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null());
        Arc::new(Tracked::spawn(&mut cmd, program.parent().map(Path::to_path_buf)).unwrap())
    }

    /// Waits for the session on a thread of its own, as the host does: one waiter for a session, which says when it
    /// is over.
    fn waiting(t: &Arc<Tracked>) -> std::sync::mpsc::Receiver<()> {
        let (tx, rx) = std::sync::mpsc::channel();
        let t = t.clone();
        std::thread::spawn(move || {
            t.wait();
            let _ = tx.send(());
        });
        rx
    }

    /// True if the session ended within `limit`.
    fn ends(t: &Arc<Tracked>, limit: Duration) -> bool {
        waiting(t).recv_timeout(limit).is_ok()
    }

    fn until(what: &str, mut done: impl FnMut() -> bool) {
        let limit = Instant::now() + Duration::from_secs(60);
        while !done() {
            assert!(Instant::now() < limit, "waited a minute for: {what}");
            std::thread::sleep(Duration::from_millis(50));
        }
    }

    /// The pids of the programs run from `folder`, whoever started them.
    fn run_from(folder: &Path) -> Vec<u32> {
        processes_under(folder).iter().map(|p| p.pid).collect()
    }

    // The same program, already open from the same folder, with the same window.
    #[test]
    fn a_program_already_open_is_left_alone() {
        let folder = room("already-open").join("Game");
        let program = put(&folder, "game", &["window=1", "seconds=300"]);
        let mut other = start(&program);
        until("the other program's window", || other.has_window());
        let t = session(&program);
        until("the game's window", || !top_windows(&[t.pid]).is_empty());

        let asked = Instant::now();
        t.close(Duration::from_secs(30));
        assert!(ends(&t, Duration::from_secs(20)), "the session ends once its game has left");
        assert!(asked.elapsed() < Duration::from_secs(25), "the game left when asked, before the 30 s it was given");
        assert!(other.is_untouched(), "the program that was already open stays open");
        until("nothing of the session is left", || run_from(&folder) == vec![other.0.id()]);
    }

    // Resume brings one of the session's windows in front: never one of a program that only shares the folder.
    #[test]
    fn the_windows_to_go_back_to_are_the_session_s_only() {
        let folder = room("windows").join("Game");
        let program = put(&folder, "game", &["window=1", "seconds=300"]);
        let other = start(&program);
        until("the other program's window", || other.has_window());
        let t = session(&program);
        until("the game's window", || !top_windows(&[t.pid]).is_empty());

        let theirs = top_windows(&[other.0.id()]);
        t.with_windows(|windows, ours| {
            assert_eq!(windows, top_windows(&[t.pid]), "the game's windows");
            assert!(windows.iter().all(|w| ours(*w)));
            assert!(!theirs.iter().any(|w| ours(*w)), "the same program, open before the session, is another's");
            assert!(!ours(0), "a window that is gone is nobody's");
        });
        t.close(Duration::from_secs(30));
        assert!(t.with_windows(|windows, _| windows.is_empty()), "nothing to go back to once the game has left");
    }

    // Asked by a program that has not the front, as Oort's own process while its page has the keyboard.
    #[test]
    fn the_game_comes_back_in_front() {
        use windows::Win32::UI::WindowsAndMessaging::{IsIconic, ShowWindowAsync, SW_MINIMIZE};
        let folder = room("front").join("Game");
        let t = session(&put(&folder, "game", &["window=1", "seconds=300"]));
        until("the game's window", || !top_windows(&[t.pid]).is_empty());
        let other = start(&put(&folder, "other", &["window=1", "seconds=300"]));
        until("the other program's window", || other.has_window());
        // the windows of the other tests come and go meanwhile: it is asked again
        until("the game covered by another window comes in front", || crate::front::bring(&t));

        let game = || HWND(top_windows(&[t.pid])[0] as _);
        let minimized = || unsafe { IsIconic(game()) }.as_bool();
        let _ = unsafe { ShowWindowAsync(game(), SW_MINIMIZE) };
        until("the game is minimized", minimized);
        until("the minimized game comes in front", || crate::front::bring(&t));
        assert!(!minimized(), "and is a window again");
        t.close(Duration::from_secs(30));

        let bare = session(&put(&folder, "bare", &["seconds=300"]));
        assert!(!crate::front::bring(&bare), "a game without a window: Oort steps aside instead");
        bare.close(Duration::from_secs(1));
    }

    // Another program of the same folder, opened while the game runs. The game ignores its X button: it is ended.
    #[test]
    fn a_program_opened_beside_the_game_is_left_alone() {
        let folder = room("beside").join("Game");
        let program = put(&folder, "game", &["window=1", "seconds=300", "ignore=1"]);
        let beside = put(&folder, "other", &["window=1", "seconds=300"]);
        let t = session(&program);
        until("the game's window", || !top_windows(&[t.pid]).is_empty());
        let mut other = start(&beside);
        until("the other program's window", || other.has_window());

        t.close(Duration::from_secs(2));
        assert!(ends(&t, Duration::from_secs(20)), "a game that ignores its X button is ended, and the session with it");
        assert!(other.is_untouched(), "the program opened beside the game stays open");
        until("nothing of the session is left", || run_from(&folder) == vec![other.0.id()]);
    }

    // A launcher that leaves at once. In the first case it starts the game outside its job (CREATE_BREAKAWAY_FROM_JOB).
    #[test]
    fn a_game_its_launcher_started_is_the_session() {
        for (name, launcher) in [("let-go", &["start=game", "breakaway=1"][..]), ("kept", &["start=game"][..])] {
            let folder = room(name).join("Game");
            let launcher = put(&folder, "launcher", launcher);
            put(&folder, "game", &["window=1", "seconds=300", "ignore=1"]);
            let t = session(&launcher);
            until("the launcher leaves", || t.exit_code().is_some());
            assert_eq!(t.exit_code(), Some(0), "{name}: the launcher started its game");
            until("the game's window", || !top_windows(&run_from(&folder)).is_empty());
            let over = waiting(&t);
            assert!(over.recv_timeout(Duration::from_secs(3)).is_err(), "{name}: the session lasts as long as the game");
            assert!(t.is_running(), "{name}");

            t.close(Duration::from_secs(2));
            assert!(over.recv_timeout(Duration::from_secs(20)).is_ok(), "{name}: closing ends the game the launcher started");
            until("nothing of the session is left", || run_from(&folder).is_empty());
        }
    }

    // Steam starts its games itself: the session is given the game's folder, nothing else.
    #[test]
    fn of_a_steam_game_only_what_started_after_is_the_session() {
        let folder = room("steam").join("Game");
        let program = put(&folder, "game", &["window=1", "seconds=300"]);
        let mut other = start(&program);
        until("the other program's window", || other.has_window());

        let t = Tracked::of_folder(folder, 7).unwrap();
        assert!(!t.is_running(), "a program that was already open is not the game Steam is about to start");
        // Steam takes longer than this; a process created in the very instant the session began may carry an earlier time
        std::thread::sleep(Duration::from_millis(200));
        let mut game = start(&program);
        until("the session sees the game", || t.is_running());
        until("the game's window", || game.has_window());

        t.close(Duration::from_secs(30));
        assert!(!game.runs(), "the game is closed");
        assert!(!t.is_running());
        assert!(other.is_untouched(), "the program that was already open stays open");
    }

    // NTFS tells `Game` from `game` in a directory marked case sensitive: two folders, two games.
    #[test]
    fn a_folder_that_differs_by_case_is_another_folder() {
        let room = room("case");
        let marked = Command::new("fsutil.exe").args(["file", "setCaseSensitiveInfo"]).arg(&room).arg("enable").output().unwrap();
        if !marked.status.success() || std::fs::create_dir(room.join("Game")).and(std::fs::create_dir(room.join("game"))).is_err() {
            // written past the test harness, which hides what a passing test prints
            let said = String::from_utf8_lossy(&marked.stdout);
            let _ = writeln!(std::io::stderr(), "oort: a_folder_that_differs_by_case_is_another_folder was NOT RUN, no case-sensitive directory here: {}", said.trim());
            return;
        }
        let does = ["window=1", "seconds=300"];
        let (upper, lower) = (put(&room.join("Game"), "game", &does), put(&room.join("game"), "game", &does));
        let t = Tracked::of_folder(room.join("Game"), 7).unwrap();
        std::thread::sleep(Duration::from_millis(200));
        let (mut game, mut other) = (start(&upper), start(&lower));
        until("both windows", || game.has_window() && other.has_window());
        assert!(t.is_running());

        t.close(Duration::from_secs(30));
        assert!(!game.runs(), "the game of `Game` is closed");
        assert!(other.is_untouched(), "the program of `game` stays open");
    }

    // Windows itself does not tell `Game` from `GAME`: however the path is spelled, it is the same folder.
    #[test]
    fn a_folder_spelled_in_other_letters_is_the_same_folder() {
        let room = room("spelled");
        put(&room.join("Game"), "game", &["window=1", "seconds=300"]);
        let t = Tracked::of_folder(room.join("GAME"), 7).unwrap();
        std::thread::sleep(Duration::from_millis(200));
        let mut game = start(&room.join("game").join("GAME.EXE"));
        until("the session sees the game", || t.is_running());
        until("the game's window", || game.has_window());

        t.close(Duration::from_secs(30));
        assert!(!game.runs(), "the game is closed");
    }
}
