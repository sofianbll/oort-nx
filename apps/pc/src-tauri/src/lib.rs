//! Oort NX for Windows and Linux: the window, the controller, and the processes games run in.
//! Everything the app knows or decides is in oort-core (Swift), asked through `companion`.

mod companion;
#[cfg(any(windows, target_os = "linux", test))]
mod front;
mod online;
mod pad;
#[cfg(all(debug_assertions, target_os = "macos"))]
mod probe;
#[cfg(unix)]
#[path = "session_unix.rs"]
mod session;
#[cfg(windows)]
#[path = "session_windows.rs"]
mod session;
#[cfg(windows)]
mod shortcut;
mod steam;

use companion::Companion;
use online::Online;
use serde_json::{json, Value};
use session::Tracked;
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tauri::{AppHandle, Emitter, Manager, RunEvent, State, WebviewWindowBuilder};

/// A sign of life for the session, so a power cut loses less than this.
const BEAT: Duration = Duration::from_secs(30);
/// The launch screen is seen before the window steps aside.
const STEP_ASIDE: Duration = Duration::from_millis(1600);
const CLOSE_GRACE: Duration = Duration::from_secs(8);
/// How often the processes of a game Steam started are looked at.
const LOOK: Duration = Duration::from_secs(1);
/// The waiting screen gives way to Steam after this.
const STEAM_ASIDE: Duration = Duration::from_secs(12);
const MAX_ART: u64 = 24 << 20;

#[derive(Default)]
struct Playing {
    game: Option<(Arc<Tracked>, Arc<AtomicBool>)>,
    preparing: Option<(Arc<Tracked>, Arc<AtomicBool>)>,
}

struct Host {
    core: Companion,
    data: PathBuf,
    playing: Mutex<Playing>,
    online: Arc<Online>,
    /// Names of the controllers plugged in, as the system gives them.
    pads: Mutex<Vec<String>>,
    /// The window stepped aside for a game, and has to come back.
    aside: AtomicBool,
    /// The player went back to the library while the game starts: the window no longer steps aside by itself.
    stay: AtomicBool,
    /// Held while this Oort runs on its library folder (`hold`).
    lock: Mutex<Option<std::fs::File>>,
}

impl Host {
    fn playing(&self) -> std::sync::MutexGuard<'_, Playing> {
        self.playing.lock().unwrap_or_else(|e| e.into_inner())
    }
}

/// The page's questions to the core. Requests that start or end something are the host's own.
#[tauri::command(async)]
fn core(host: State<'_, Arc<Host>>, method: String, params: Value) -> Result<Value, String> {
    let own = ["launch.plan", "prepare.plan", "prepare.end", "prepare.line", "game.art", "online.start", "online.answer", "steam.where", "steam.updating"];
    if own.contains(&method.as_str()) || method.starts_with("session.") {
        return Err("method".into());
    }
    if ["library.rescan", "steam", "steam.set", "integrations", "integrations.act", "integrations.keep"].contains(&method.as_str()) {
        find_steam(&host);
    }
    #[cfg(windows)]
    let params = shortcut::follow(&method, params)?;
    #[cfg(windows)]
    if method == "files" && params["programs"] == json!(true) {
        let mut page = host.core.ask(&method, params)?;
        shortcut::describe(&mut page);
        return Ok(page);
    }
    #[cfg(windows)]
    if method == "programs.found" {
        return found(|params| host.core.ask(&method, params), &params);
    }
    host.core.ask(&method, params)
}

/// A part of the Start menu: the core names a few shortcuts, they are read here, and it says which programs to offer. One
/// that does not read, or opens the network, is not given back. The page asks again until the core has no `more`.
#[cfg(windows)]
fn found(ask: impl Fn(Value) -> Result<Value, String>, params: &Value) -> Result<Value, String> {
    let page = ask(json!({ "more": params["more"] }))?;
    let Some(files) = page["read"].as_array().filter(|f| !f.is_empty()) else { return Ok(page) };
    ask(json!({ "links": files.iter().filter_map(|f| shortcut::follow("programs.about", json!({ "path": f })).ok()).collect::<Vec<_>>() }))
}

/// Steam may be installed while Oort is open: the registry is asked each time it matters.
fn find_steam(host: &Host) {
    if let Some(path) = steam::folder() {
        let _ = host.core.ask("steam.where", json!({ "path": path }));
    }
}

fn command(plan: &Value) -> Result<Command, String> {
    let text = |k: &str| plan[k].as_str().map(str::to_string).ok_or(format!("plan-{k}"));
    let mut cmd = Command::new(text("program")?);
    cmd.args(plan["args"].as_array().into_iter().flatten().filter_map(Value::as_str)).current_dir(text("directory")?);
    for (name, value) in plan["env"].as_object().into_iter().flatten() {
        if let Some(value) = value.as_str() {
            cmd.env(name, value);
        }
    }
    cmd.stdin(Stdio::null());
    Ok(cmd)
}

/// What the game prints goes to one file per game, the last launch only.
fn log(data: &Path, id: &str) -> Result<(Stdio, Stdio), String> {
    let folder = data.join("logs");
    std::fs::create_dir_all(&folder).map_err(|e| e.to_string())?;
    let name: String = id.chars().filter(|c| c.is_ascii_alphanumeric() || *c == '-').collect();
    let file = std::fs::File::create(folder.join(name + ".log")).map_err(|e| e.to_string())?;
    Ok((file.try_clone().map_err(|e| e.to_string())?.into(), file.into()))
}

/// Why a program did not start, as a code the page puts into words; the system's own text goes to the error output.
pub(crate) fn not_started(e: std::io::Error) -> String {
    eprintln!("oort: start: {e}");
    match e.raw_os_error() {
        // ERROR_ELEVATION_REQUIRED: the program asks to be run as administrator.
        Some(740) if cfg!(windows) => "start-elevation".into(),
        _ => match e.kind() {
            std::io::ErrorKind::NotFound => "program-missing".into(),
            std::io::ErrorKind::PermissionDenied => "start-denied".into(),
            _ => "start".into(),
        },
    }
}

/// The codes of `not_started` pass; any other reason a start failed (a job object, a handle) is `start`.
fn start_code(e: String) -> String {
    if ["start", "start-elevation", "start-denied", "program-missing"].contains(&e.as_str()) {
        return e;
    }
    eprintln!("oort: start: {e}");
    "start".into()
}

/// One thing at a time: a game, or a game's setup step. Each says which.
fn busy(playing: &Playing) -> Result<(), String> {
    busy_with(playing.game.is_some(), playing.preparing.is_some())
}

fn busy_with(game: bool, preparing: bool) -> Result<(), String> {
    if preparing {
        return Err("already-preparing".into());
    }
    if game {
        return Err("already-playing".into());
    }
    Ok(())
}

#[tauri::command(async)]
fn launch(app: AppHandle, host: State<'_, Arc<Host>>, id: String, fullscreen: bool) -> Result<Value, String> {
    let host = host.inner().clone();
    let mut playing = host.playing();
    busy(&playing)?;
    host.stay.store(false, Ordering::SeqCst);
    let plan = host.core.ask("launch.plan", json!({ "id": id, "mode": if fullscreen { "bigpicture" } else { "desktop" } }))?;
    if let Some(number) = plan["steam"].as_u64().and_then(|n| u32::try_from(n).ok()) {
        let folder = plan["folder"].as_str().map(PathBuf::from).ok_or("folder-missing")?;
        let tracked = Arc::new(Tracked::of_folder(folder, number)?);
        steam::start(number)?;
        let closed = Arc::new(AtomicBool::new(false));
        playing.game = Some((tracked.clone(), closed.clone()));
        drop(playing);
        std::thread::spawn(move || follow_steam(app, host, id, tracked, closed));
        return Ok(Value::Null);
    }
    let mut cmd = command(&plan)?;
    let (out, err) = log(&host.data, &id)?;
    cmd.stdout(out).stderr(err);
    let tracked = Arc::new(Tracked::spawn(&mut cmd, plan["folder"].as_str().map(PathBuf::from)).map_err(start_code)?);
    let closed = Arc::new(AtomicBool::new(false));
    playing.game = Some((tracked.clone(), closed.clone()));
    drop(playing);
    let (session, uncounted) = started_session(host.core.ask("session.start", json!({ "id": id })));
    let ended = Arc::new(AtomicBool::new(false));

    let (beat_host, beat_session, beat_ended) = (host.clone(), session.clone(), ended.clone());
    std::thread::spawn(move || loop {
        std::thread::park_timeout(BEAT);
        if beat_ended.load(Ordering::Relaxed) {
            break;
        }
        // One that fails loses nothing by itself: `session.end` saves the whole time, or gives its own code.
        if beat_session.is_string() {
            let _ = beat_host.core.ask("session.beat", json!({ "session": beat_session }));
        }
    });

    let (aside_app, aside_host, aside_game) = (app.clone(), host.clone(), tracked.clone());
    std::thread::spawn(move || {
        std::thread::sleep(STEP_ASIDE);
        if !aside_host.stay.load(Ordering::SeqCst) {
            step_aside(&aside_app, &aside_host, &aside_game);
        }
    });

    std::thread::spawn(move || {
        tracked.wait();
        ended.store(true, Ordering::Relaxed);
        let code = tracked.exit_code().map(|c| json!(c)).unwrap_or(Value::Null);
        let how = json!({ "id": id, "session": session, "code": code, "closed": closed.load(Ordering::Relaxed) });
        // A time that could not be kept hides nothing of how the game ended.
        let end = host.core.ask("session.end", how.clone()).unwrap_or_else(|e| unsaved_session(&id, e, host.core.ask("session.ending", how)));
        come_back(&app, &host, ended_session(end, uncounted));
    });
    Ok(Value::Null)
}

/// The session a game is counted in, or the code of why there is none: the game runs all the same.
fn started_session(answer: Result<Value, String>) -> (Value, Option<String>) {
    match answer {
        Ok(session) => (session, None),
        Err(code) => {
            eprintln!("oort: session.start: {code}");
            (Value::Null, Some(code))
        }
    }
}

/// The end of a session that could not be saved: why, with how the game itself ended when the core can still tell.
fn unsaved_session(id: &str, error: String, ending: Result<Value, String>) -> Value {
    let mut end = ending.ok().filter(Value::is_object).unwrap_or_else(|| json!({}));
    end["id"] = json!(id);
    end["error"] = json!(error);
    end
}

/// `uncounted`: this play time was not kept, and why. The page says so, and gives no time.
fn ended_session(mut end: Value, uncounted: Option<String>) -> Value {
    if let Some(code) = uncounted {
        end["uncounted"] = json!(code);
    }
    end
}

fn come_back(app: &AppHandle, host: &Host, end: Value) {
    host.playing().game = None;
    let aside = host.aside.swap(false, Ordering::SeqCst);
    let here = |w: &tauri::WebviewWindow| w.is_focused().unwrap_or(false) && !w.is_minimized().unwrap_or(true);
    // The player who already went back to the library sees no window move.
    if let Some(w) = app.get_webview_window("main").filter(|w| !here(w)) {
        // GNOME leaves a minimized window where it is when it asks to come back (Wayland has no such request, and X11
        // refuses one that no key or click made): hidden, then shown anew, it is in front again.
        // shortcut: under X11 a full screen window comes back as a window (F11 twice); Wayland keeps it. Ceiling: asked
        // right after `show`, X11 ignores it; the next try asks once the window is mapped again.
        if aside && cfg!(target_os = "linux") {
            let _ = w.hide();
        }
        let _ = w.show();
        let _ = w.unminimize();
        let _ = w.set_focus();
    }
    let _ = app.emit("session", end);
}

fn step_aside(app: &AppHandle, host: &Host, game: &Arc<Tracked>) {
    leave_front(app, host, game, false);
}

/// Oort no longer in front, for this game only: the lock keeps its end, which brings Oort back, from coming in between.
/// `covered`: the game's window already took the front.
fn leave_front(app: &AppHandle, host: &Host, game: &Arc<Tracked>, covered: bool) {
    let playing = host.playing();
    if !playing.game.as_ref().is_some_and(|(now, _)| Arc::ptr_eq(now, game)) {
        return;
    }
    if let Some(w) = app.get_webview_window("main") {
        host.aside.store(true, Ordering::SeqCst);
        if !covered {
            let _ = w.minimize();
        }
    }
}

/// The library while the game runs: the window stays, whatever was about to move it.
#[tauri::command]
fn stay(host: State<'_, Arc<Host>>) {
    host.stay.store(true, Ordering::SeqCst);
}

/// Back to the game that runs: its own window in front. Where the system lets no window ask for another (Wayland), or
/// the game has none to be found, Oort gives way instead. The page says nothing of which window.
#[tauri::command(async)]
fn resume_game(app: AppHandle, host: State<'_, Arc<Host>>) -> Result<(), String> {
    let (game, _) = host.playing().game.clone().ok_or("not-playing")?;
    // Not under the lock: under Linux this waits for the main thread, which may itself wait for the lock (`quit`).
    let found = bring_forward(&app, &game);
    leave_front(&app, &host, &game, found);
    Ok(())
}

#[cfg(windows)]
fn bring_forward(_app: &AppHandle, game: &Tracked) -> bool {
    front::bring(game)
}

#[cfg(target_os = "linux")]
fn bring_forward(app: &AppHandle, game: &Tracked) -> bool {
    use gtk::prelude::WidgetExt;
    let (pids, (tell, told), of) = (game.pids(), std::sync::mpsc::channel(), app.clone());
    let asked = app.run_on_main_thread(move || {
        let oort = of.get_webview_window("main").and_then(|w| w.gtk_window().ok()).and_then(|w| w.window());
        let _ = tell.send(oort.is_some_and(|w| front::bring(&w, &pids)));
    });
    asked.is_ok() && told.recv_timeout(Duration::from_secs(2)).unwrap_or(false)
}

#[cfg(not(any(windows, target_os = "linux")))]
fn bring_forward(_app: &AppHandle, _game: &Tracked) -> bool {
    false
}

/// Looks at the game's own processes until they are gone for good. Play time counts from the first one to the last.
fn follow_steam(app: AppHandle, host: Arc<Host>, id: String, tracked: Arc<Tracked>, closed: Arc<AtomicBool>) {
    let from = Instant::now();
    let (mut game, mut session, mut beat, mut aside, mut said) = (steam::Session::default(), Value::Null, Instant::now(), None, "");
    let mut uncounted = None;
    let updating = || host.core.ask("steam.updating", json!({ "id": id })).unwrap_or(Value::Null) == json!(true);
    loop {
        let seen = tracked.is_running();
        // Steam's own files are read only while they can change the answer.
        let update = !seen && updating();
        let phase = if seen || game.has_started() { "playing" } else if update { "updating" } else { "waiting" };
        if phase != said {
            said = phase;
            let _ = app.emit("steam", json!({ "id": id, "phase": phase }));
        }
        match game.look(from.elapsed(), seen, update) {
            Some(steam::Event::Started) => {
                (session, uncounted) = started_session(host.core.ask("session.start", json!({ "id": id })));
                (beat, aside) = (Instant::now(), Some(Instant::now() + STEP_ASIDE));
            }
            Some(steam::Event::Ended(_)) => break,
            Some(steam::Event::NeverCame) => return come_back(&app, &host, json!({ "id": id, "error": "steam-not-started" })),
            None => {}
        }
        if closed.load(Ordering::Relaxed) && !seen {
            break;
        }
        // A window of Steam's own may be waiting for an answer behind Oort.
        if aside.is_none() && !game.has_started() && from.elapsed() > STEAM_ASIDE {
            aside = Some(Instant::now());
        }
        if aside.is_some_and(|at| Instant::now() >= at) {
            if !host.stay.load(Ordering::SeqCst) {
                step_aside(&app, &host, &tracked);
            }
            aside = Some(from + Duration::from_secs(u32::MAX.into()));
        }
        if beat.elapsed() > BEAT && session.is_string() {
            beat = Instant::now();
            let _ = host.core.ask("session.beat", json!({ "session": session }));
        }
        std::thread::sleep(LOOK);
    }
    let end = if session.is_string() {
        // Steam keeps the game's code to itself: a game of Steam's never counts as a crash.
        host.core
            .ask("session.end", json!({ "session": session, "code": 0, "closed": true, "idle": game.idle(from.elapsed()).as_secs_f64() }))
            .unwrap_or_else(|e| json!({ "id": id, "error": e }))
    } else {
        json!({ "id": id, "cancelled": true })
    };
    come_back(&app, &host, ended_session(end, uncounted));
}

#[tauri::command(async)]
fn close_game(host: State<'_, Arc<Host>>) -> Result<(), String> {
    let playing = host.playing();
    let (tracked, closed) = playing.game.as_ref().or(playing.preparing.as_ref()).cloned().ok_or("not-playing")?;
    drop(playing);
    closed.store(true, Ordering::Relaxed);
    tracked.close(CLOSE_GRACE);
    Ok(())
}

/// The game's own setup step: no window, its progress lines shown as they come.
#[tauri::command(async)]
fn prepare(app: AppHandle, host: State<'_, Arc<Host>>, id: String) -> Result<(), String> {
    let host = host.inner().clone();
    let mut playing = host.playing();
    busy(&playing)?;
    let plan = host.core.ask("prepare.plan", json!({ "id": id }))?;
    let mut cmd = command(&plan)?;
    let (_, err) = log(&host.data, &format!("{id}-prepare"))?;
    cmd.stdout(Stdio::piped()).stderr(err);
    let tracked = Tracked::spawn_read(&mut cmd, plan["folder"].as_str().map(PathBuf::from)).map_err(start_code)?;
    let (tracked, output) = (Arc::new(tracked.0), tracked.1);
    let cancelled = Arc::new(AtomicBool::new(false));
    playing.preparing = Some((tracked.clone(), cancelled.clone()));
    drop(playing);
    std::thread::spawn(move || {
        if let Some(output) = output {
            for line in BufReader::new(output).lines().map_while(Result::ok) {
                if let Ok(Value::Object(progress)) = host.core.ask("prepare.line", json!({ "line": line })) {
                    let _ = app.emit("prepare", json!({ "id": id, "progress": progress }));
                }
            }
        }
        tracked.wait();
        let code = tracked.exit_code().map(|c| json!(c)).unwrap_or(Value::Null);
        let end = host.core.ask("prepare.end", json!({ "id": id, "code": code })).unwrap_or_else(|e| json!({ "done": false, "error": e }));
        host.playing().preparing = None;
        let _ = app.emit("prepare", json!({ "id": id, "end": ended_setup(end, cancelled.load(Ordering::Relaxed)) }));
    });
    Ok(())
}

/// A setup step the player cancelled is not a failure: the page shows no code for it.
fn ended_setup(mut end: Value, cancelled: bool) -> Value {
    if cancelled && end["done"] != json!(true) {
        end["cancelled"] = json!(true);
    }
    end
}

/// Asks the public services about these games, one after the other; `front` before the ones that wait.
#[tauri::command]
fn online_look(host: State<'_, Arc<Host>>, ids: Vec<String>, front: bool) {
    host.online.want(ids, front);
}

/// Results for a name the player typed.
#[tauri::command(async)]
fn online_search(host: State<'_, Arc<Host>>, id: String, text: String) -> Result<Value, String> {
    host.online.run(&host, json!({ "id": id, "want": "choices", "text": text }))
}

/// The result the player chose.
#[tauri::command(async)]
fn online_pick(host: State<'_, Arc<Host>>, id: String, choice: Value) -> Result<Value, String> {
    host.online.run(&host, json!({ "id": id, "appID": choice["appID"], "item": choice["item"] }))
}

/// Opens a project's page or a licence in the player's browser: https only, and only what the app itself lists.
#[tauri::command(async)]
fn open_link(host: State<'_, Arc<Host>>, url: String) -> Result<(), String> {
    let own = ["https://github.com/sofianbll/oort-nx", "https://github.com/sofianbll/oort-nx/releases", "https://github.com/elripalda/RecompLauncher-SDK", "https://github.com/ddoinn/padwake"];
    let known = own.contains(&url.as_str());
    if !known && !host.core.ask("game.link", json!({ "url": url })).is_ok_and(|v| v == json!(true)) {
        return Err("link".into());
    }
    open(&url)
}

#[tauri::command(async)]
fn open_folder(host: State<'_, Arc<Host>>, id: String, name: Option<String>) -> Result<(), String> {
    let path = host.core.ask("game.folder", json!({ "id": id, "name": name }))?;
    let path = path.as_str().ok_or("folder-missing")?;
    if !Path::new(path).is_dir() {
        return Err("folder-missing".into());
    }
    open(path)
}

/// Shows a folder of the file picker in the system's own window; a file is never opened.
#[tauri::command(async)]
fn show_folder(path: String) -> Result<(), String> {
    let path = if cfg!(windows) { path.replace('/', "\\") } else { path };
    if !is_folder(&path) {
        return Err("folder-missing".into());
    }
    open(&path)
}

fn is_folder(path: &str) -> bool {
    Path::new(path).is_absolute() && Path::new(path).is_dir()
}

fn open(target: &str) -> Result<(), String> {
    // Explorer opens Documents instead of an address that holds a query (?title=…).
    #[cfg(windows)]
    if target.starts_with("https://") {
        return if steam::shell_open(target) { Ok(()) } else { Err("link".into()) };
    }
    #[cfg(windows)]
    let mut cmd = Command::new("explorer.exe");
    #[cfg(target_os = "macos")]
    let mut cmd = Command::new("/usr/bin/open");
    #[cfg(all(unix, not(target_os = "macos")))]
    let mut cmd = Command::new("xdg-open");
    cmd.arg(target).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null());
    let mut child = cmd.spawn().map_err(|e| e.to_string())?;
    std::thread::spawn(move || child.wait());
    Ok(())
}

#[tauri::command]
fn set_fullscreen(window: tauri::WebviewWindow, on: bool) -> Result<(), String> {
    // Windows can restore the window without Tao seeing SC_RESTORE. Refresh its minimized flag before changing styles.
    #[cfg(target_os = "windows")]
    if on {
        window.unminimize().map_err(|e| e.to_string())?;
    }
    window.set_fullscreen(on).map_err(|e| e.to_string())
}

#[tauri::command]
fn pads(host: State<'_, Arc<Host>>) -> Vec<String> {
    host.pads.lock().unwrap_or_else(|e| e.into_inner()).clone()
}

fn named(app: &AppHandle, names: Vec<String>) {
    let host = app.state::<Arc<Host>>();
    *host.pads.lock().unwrap_or_else(|e| e.into_inner()) = names.clone();
    let _ = app.emit("pads", names);
}

/// Never while a game runs or gets ready, like `restart`.
#[tauri::command]
fn quit(app: AppHandle, host: State<'_, Arc<Host>>) -> Result<(), String> {
    leave(&host.playing(), || app.exit(0))
}

fn leave(playing: &Playing, exit: impl FnOnce()) -> Result<(), String> {
    busy(playing)?;
    exit();
    Ok(())
}

/// What the page may offer here, the Power card in its order. Steam Deck's own game mode keeps every window full screen
/// and goes from one to the other by itself: there is nothing to change, and no `resume`.
fn abilities_of(game_mode: bool) -> Vec<&'static str> {
    if game_mode { vec!["restart", "quit"] } else { vec!["resume", "fullscreen", "hide", "restart", "quit"] }
}

#[tauri::command]
fn abilities() -> Vec<&'static str> {
    let set = |name| std::env::var_os(name).is_some_and(|v| !v.is_empty());
    abilities_of(set("GAMESCOPE_WAYLAND_DISPLAY") || std::env::var("XDG_CURRENT_DESKTOP").is_ok_and(|v| v.eq_ignore_ascii_case("gamescope")))
}

#[tauri::command]
fn hide(window: tauri::WebviewWindow) -> Result<(), String> {
    window.minimize().map_err(|e| e.to_string())
}

/// Never while a game runs or gets ready: its play time is being counted, its setup would stop halfway.
#[tauri::command]
fn restart(app: AppHandle, host: State<'_, Arc<Host>>) -> Result<(), String> {
    busy(&host.playing())?;
    // The next one starts while this one ends: it finds the library free.
    drop(host.lock.lock().unwrap_or_else(|e| e.into_inner()).take());
    app.restart()
}

/// The folder of what games printed, the last launch of each.
#[tauri::command(async)]
fn open_logs(host: State<'_, Arc<Host>>) -> Result<(), String> {
    let folder = host.data.join("logs");
    std::fs::create_dir_all(&folder).map_err(|e| e.to_string())?;
    open(&folder.to_string_lossy())
}

/// `/<game id>/<kind>`: only a picture the core names for that game, and only if it is one.
fn art(host: &Host, path: &str) -> Option<(&'static str, Vec<u8>)> {
    let mut parts = path.trim_start_matches('/').split('/');
    let (id, kind) = (parts.next()?, parts.next()?);
    let file = host.core.ask("game.art", json!({ "id": id, "kind": kind })).ok()?;
    let file = PathBuf::from(file.as_str()?);
    if std::fs::metadata(&file).ok()?.len() > MAX_ART {
        return None;
    }
    let bytes = std::fs::read(&file).ok()?;
    Some((picture(&bytes)?, bytes))
}

fn picture(bytes: &[u8]) -> Option<&'static str> {
    match bytes {
        [0x89, b'P', b'N', b'G', ..] => Some("image/png"),
        [0xff, 0xd8, 0xff, ..] => Some("image/jpeg"),
        [b'R', b'I', b'F', b'F', _, _, _, _, b'W', b'E', b'B', b'P', ..] => Some("image/webp"),
        _ => None,
    }
}

fn system() -> &'static str {
    if cfg!(windows) { "windows" } else if cfg!(target_os = "macos") { "macos" } else { "linux" }
}

/// Up to 0.6.2 the app's own folder was named after its previous identifier.
const PREVIOUS_IDENTIFIER: &str = "io.github.sofianbll.oort-nx.desktop";
/// Not carried over: the lock of a running Oort, and WebView2's cache, which it makes again.
const NOT_CARRIED: [&str; 2] = ["oort.lock", "EBWebView"];
#[cfg(target_os = "linux")]
const WEBKIT_CACHE: &str = "WebKitCache";

#[derive(Debug, PartialEq)]
enum Adopted {
    Nothing,
    Copied,
}

/// The first start under `app.oortnx.desktop` copies the previous folder beside the new one, checks the copy against
/// the original, then moves it in. The previous folder is only read: the previous version still opens it, and it is
/// the way back. A folder already in use, or no previous folder, is left alone. The previous folder's lock is held
/// during the copy: a previous version still open, or another start doing the copy, is waited for, then refused.
fn adopt_previous(data: &Path) -> std::io::Result<Adopted> {
    let (Some(parent), Some(name)) = (data.parent(), data.file_name()) else { return Ok(Adopted::Nothing) };
    let previous = parent.join(PREVIOUS_IDENTIFIER);
    if previous == data || !previous.is_dir() || in_use(data)? {
        return Ok(Adopted::Nothing);
    }
    let _held = match std::fs::OpenOptions::new().read(true).open(previous.join("oort.lock")) {
        Ok(file) => {
            let mut tries = 30;
            loop {
                match file.try_lock() {
                    Ok(()) => break Some(file),
                    Err(std::fs::TryLockError::WouldBlock) if tries > 0 => {
                        tries -= 1;
                        std::thread::sleep(Duration::from_millis(100));
                    }
                    Err(std::fs::TryLockError::WouldBlock) => return Err(std::io::Error::other("the previous version is open")),
                    Err(std::fs::TryLockError::Error(error)) => return Err(error),
                }
            }
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => None,
        Err(error) => return Err(error),
    };
    // Another start may have made the copy while this one waited.
    if in_use(data)? {
        return Ok(Adopted::Nothing);
    }
    let stage = parent.join(format!(".{}-copy", name.to_string_lossy()));
    if stage.exists() {
        std::fs::remove_dir_all(&stage)?;
    }
    let result = copy_tree(&previous, &stage, Path::new("")).and_then(|copied| {
        if listing(&previous, Path::new(""))? != copied {
            return Err(std::io::Error::other("the previous folder changed during the copy"));
        }
        #[cfg(target_os = "linux")]
        let parked_cache = park_webkit_cache(data)?;
        let promoted = (|| {
            if data.exists() {
                // Only a lock or a web cache, made again by the app: an earlier start that used the previous folder.
                for entry in NOT_CARRIED.iter().map(|n| data.join(n)) {
                    if entry.is_dir() { std::fs::remove_dir_all(&entry)? } else if entry.exists() { std::fs::remove_file(&entry)? }
                }
                std::fs::remove_dir(data)?;
            }
            std::fs::rename(&stage, data)
        })();
        #[cfg(target_os = "linux")]
        if let Some(parked) = parked_cache {
            if let Err(error) = restore_webkit_cache(data, &parked) {
                eprintln!("oort: WebKit cache kept at {} ({error})", parked.display());
            }
        }
        promoted
    });
    if result.is_err() {
        let _ = std::fs::remove_dir_all(&stage);
    }
    result.map(|()| Adopted::Copied)
}

/// A folder is in use once it holds anything but a lock or a web cache.
fn in_use(data: &Path) -> std::io::Result<bool> {
    match std::fs::read_dir(data) {
        Ok(entries) => {
            for entry in entries {
                let entry = entry?;
                let name = entry.file_name();
                if NOT_CARRIED.iter().any(|n| name == *n) {
                    continue;
                }
                #[cfg(target_os = "linux")]
                if name == WEBKIT_CACHE && entry.file_type()?.is_dir() {
                    continue;
                }
                return Ok(true);
            }
            Ok(false)
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(false),
        Err(error) => Err(error),
    }
}

#[cfg(target_os = "linux")]
fn park_webkit_cache(data: &Path) -> std::io::Result<Option<PathBuf>> {
    use std::{fs, io::{Error, ErrorKind}};
    let cache = data.join(WEBKIT_CACHE);
    match fs::symlink_metadata(&cache) {
        Err(error) if error.kind() == ErrorKind::NotFound => return Ok(None),
        Ok(meta) if meta.is_dir() && fs::symlink_metadata(data)?.is_dir() => (),
        Ok(_) => return Err(Error::other("not a WebKit cache directory")),
        Err(error) => return Err(error),
    }
    let name = data.file_name().unwrap_or_default().to_string_lossy();
    for suffix in 0..100 {
        let parked = data.with_file_name(format!(".{name}-webkit-cache-{suffix}"));
        // Reserve an empty sibling for rename; a previously parked cache is never a target.
        match fs::create_dir(&parked) {
            Ok(()) => {
                fs::rename(&cache, &parked)?;
                return Ok(Some(parked));
            }
            Err(error) if error.kind() == ErrorKind::AlreadyExists => continue,
            Err(error) => return Err(error),
        }
    }
    Err(Error::new(ErrorKind::AlreadyExists, "no free WebKit cache parking directory"))
}

#[cfg(target_os = "linux")]
fn restore_webkit_cache(data: &Path, parked: &Path) -> std::io::Result<()> {
    use std::{fs, io::{Error, ErrorKind}};
    match fs::symlink_metadata(data) {
        Err(error) if error.kind() == ErrorKind::NotFound => fs::create_dir(data)?,
        Ok(meta) if meta.is_dir() => (),
        Ok(_) => return Err(Error::other("not a data directory")),
        Err(error) => return Err(error),
    }
    let cache = data.join(WEBKIT_CACHE);
    fs::create_dir(&cache)?;
    fs::rename(parked, cache)
}

/// Each file below `root`, with its size, in order; a link or a special file stops the copy.
fn listing(root: &Path, relative: &Path) -> std::io::Result<Vec<(PathBuf, u64)>> {
    let mut found = Vec::new();
    let mut entries = std::fs::read_dir(root.join(relative))?.collect::<Result<Vec<_>, _>>()?;
    entries.sort_by_key(|e| e.file_name());
    for entry in entries {
        let name = relative.join(entry.file_name());
        if relative.as_os_str().is_empty() && NOT_CARRIED.iter().any(|n| entry.file_name() == *n) {
            continue;
        }
        let kind = std::fs::symlink_metadata(entry.path())?;
        if kind.is_dir() {
            found.push((name.clone(), 0));
            found.extend(listing(root, &name)?);
        } else if kind.is_file() {
            found.push((name, kind.len()));
        } else {
            return Err(std::io::Error::other(format!("not a file or a folder: {}", name.display())));
        }
    }
    Ok(found)
}

/// Copies what `listing` lists, and returns what it wrote.
fn copy_tree(from: &Path, to: &Path, relative: &Path) -> std::io::Result<Vec<(PathBuf, u64)>> {
    std::fs::create_dir_all(to.join(relative))?;
    let mut written = Vec::new();
    for (name, size) in listing(from, relative)? {
        if name.parent() != Some(relative) {
            continue;
        }
        if std::fs::symlink_metadata(from.join(&name))?.is_dir() {
            written.push((name.clone(), size));
            written.extend(copy_tree(from, to, &name)?);
        } else {
            written.push((name.clone(), std::fs::copy(from.join(&name), to.join(&name))?));
        }
    }
    Ok(written)
}

/// Where this start keeps the library: the new folder, or the previous one as it is when its copy could not be
/// made. The next start tries the copy again.
fn start_folder(data: &Path) -> PathBuf {
    match adopt_previous(data) {
        Ok(_) => data.to_path_buf(),
        Err(error) => {
            let previous = data.with_file_name(PREVIOUS_IDENTIFIER);
            eprintln!("oort: the previous folder was not copied ({error}); this start uses it as it is");
            if previous.is_dir() { previous } else { data.to_path_buf() }
        }
    }
}

/// `OORT_DATA` keeps everything in one folder: a portable copy, or a test.
fn setup(app: &AppHandle) -> Result<Arc<Host>, Box<dyn std::error::Error>> {
    let paths = app.path();
    let data = match std::env::var_os("OORT_DATA") {
        Some(p) => PathBuf::from(p),
        None => start_folder(&paths.app_local_data_dir()?),
    };
    std::fs::create_dir_all(&data)?;
    let exe = std::env::current_exe()?;
    let program = exe.with_file_name(if cfg!(windows) { "oort-core.exe" } else { "oort-core" });
    let text = |p: PathBuf| p.to_string_lossy().into_owned();
    let mut args = Vec::new();
    for (name, value) in [
        ("--data", Some(text(data.clone()))),
        ("--system", Some(system().to_string())),
        ("--home", paths.home_dir().ok().map(text)),
        ("--documents", paths.document_dir().ok().map(text)),
        ("--local", paths.local_data_dir().ok().map(text)),
        ("--config", paths.config_dir().ok().map(text)),
        ("--desktop", paths.desktop_dir().ok().map(text)),
        ("--downloads", paths.download_dir().ok().map(text)),
        // The Start menu of every player of a Windows computer is in it.
        ("--shared", std::env::var("ProgramData").ok()),
        // An AppImage runs from a folder of the moment: the file the player has is the one it says.
        ("--app", std::env::var("APPIMAGE").ok().or_else(|| Some(text(exe.clone())))),
        ("--languages", Some(languages())),
    ] {
        if let Some(value) = value {
            args.extend([name.to_string(), value]);
        }
    }
    // A second Oort on the same folder would write the library over the first one's: it opens, says so, and offers Quit.
    let (core, lock) = match hold(&data, 30) {
        Held::Here(file) => (Companion::new(program, args), Some(file)),
        Held::Unknown => (Companion::new(program, args), None),
        Held::Elsewhere => (Companion::refused("already-open"), None),
    };
    Ok(Arc::new(Host { core, data, playing: Mutex::default(), online: Arc::default(), pads: Mutex::default(), aside: AtomicBool::default(), stay: AtomicBool::default(), lock: Mutex::new(lock) }))
}

enum Held {
    Here(std::fs::File),
    /// The lock file cannot be opened or locked (a read-only or network folder): Oort runs as before.
    Unknown,
    Elsewhere,
}

/// The library folder's lock, tried for `tries` tenths of a second: a restart starts the next Oort while this one ends.
/// The system lets it go when the process ends, however it ends.
fn hold(data: &Path, tries: u32) -> Held {
    let Ok(file) = std::fs::OpenOptions::new().create(true).truncate(false).write(true).open(data.join("oort.lock")) else { return Held::Unknown };
    for attempt in 0..tries.max(1) {
        match file.try_lock() {
            Ok(()) => return Held::Here(file),
            Err(std::fs::TryLockError::WouldBlock) if attempt + 1 < tries => std::thread::sleep(Duration::from_millis(100)),
            Err(std::fs::TryLockError::WouldBlock) => return Held::Elsewhere,
            Err(std::fs::TryLockError::Error(_)) => return Held::Unknown,
        }
    }
    Held::Elsewhere
}

fn languages() -> String {
    if let Ok(forced) = std::env::var("OORT_LANGUAGE") {
        return forced;
    }
    environment_language().unwrap_or_default()
}

/// The language of the environment, on Linux; elsewhere the page sends the system's with `hello`.
fn environment_language() -> Option<String> {
    ["LC_ALL", "LC_MESSAGES", "LANG"].iter().find_map(|n| std::env::var(n).ok()).filter(|l| l != "C" && l != "POSIX").map(|l| l.split('.').next().unwrap_or("").replace('_', "-"))
}

pub fn run() {
    let app = tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![
            core, launch, stay, resume_game, close_game, prepare, open_link, open_folder, show_folder, set_fullscreen, pads, quit, abilities, hide, restart, open_logs, online_look, online_search, online_pick,
            #[cfg(all(debug_assertions, target_os = "macos"))]
            probe::shot,
            #[cfg(all(debug_assertions, target_os = "macos"))]
            probe::report
        ])
        .register_asynchronous_uri_scheme_protocol("oort-art", |ctx, request, responder| {
            let app = ctx.app_handle().clone();
            std::thread::spawn(move || {
                let host = app.state::<Arc<Host>>();
                let found = art(&host, request.uri().path());
                let reply = match found {
                    Some((kind, bytes)) => tauri::http::Response::builder().header("Content-Type", kind).header("Cache-Control", "max-age=60").body(bytes),
                    None => tauri::http::Response::builder().status(404).body(Vec::new()),
                };
                if let Ok(reply) = reply {
                    responder.respond(reply);
                }
            });
        })
        .setup(|app| {
            let handle = app.handle().clone();
            let host = setup(&handle)?;
            app.manage(host.clone());
            find_steam(&host);
            host.online.clone().work(host.clone(), handle.clone());
            let view = host.core.ask("view", json!({})).unwrap_or(Value::Null);
            let window = WebviewWindowBuilder::from_config(&handle, &handle.config().app.windows[0])?;
            #[cfg(all(debug_assertions, target_os = "macos"))]
            let window = probe::prepare(window);
            let window = window.build()?;
            if view["fullscreen"] == json!(true) {
                let _ = window.set_fullscreen(true);
            }
            // WebKitGTK has no Gamepad API; elsewhere the page reads the controller itself.
            if cfg!(target_os = "linux") || std::env::var_os("OORT_PAD").is_some() {
                let names = handle.clone();
                pad::run(
                    move |state| {
                        let focused = handle.get_webview_window("main").is_some_and(|w| w.is_focused().unwrap_or(false));
                        if focused {
                            let _ = handle.emit("pad", state);
                        }
                    },
                    move |list| named(&names, list),
                );
                return Ok(());
            }
            #[cfg(windows)]
            pad::watch(move |list| named(&handle, list));
            Ok(())
        })
        .build(tauri::generate_context!());
    match app {
        Ok(app) => app.run(|app, event| {
            // The window's own close button, Alt F4, Quit: a program whose removal was waiting leaves now, as the player
            // confirmed. The page did it already when it asked to quit; a crash comes through none of these.
            if let (RunEvent::Exit, Some(host)) = (event, app.try_state::<Arc<Host>>()) {
                let _ = host.core.ask("programs.left", json!({}));
            }
        }),
        Err(e) => {
            eprintln!("oort: {e}");
            std::process::exit(1);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn power_offers_what_this_system_does_and_quit_is_last() {
        for game_mode in [false, true] {
            assert_eq!(abilities_of(game_mode).last(), Some(&"quit"));
        }
        assert!(!abilities_of(true).contains(&"fullscreen"));
        assert_eq!([false, true].map(|mode| abilities_of(mode).contains(&"resume")), [true, false], "Steam Deck changes windows itself");
    }

    // The page names the folder: nothing else may reach the system's opener.
    #[test]
    fn only_a_folder_is_shown_in_the_systems_window() {
        let folder = std::env::temp_dir();
        assert!(is_folder(&folder.to_string_lossy()));
        assert!(!is_folder(&std::env::current_exe().unwrap().to_string_lossy()), "a program is not started");
        for other in ["", ".", "https://github.com", "/nowhere/at/all"] {
            assert!(!is_folder(other), "{other}");
        }
    }

    #[test]
    fn only_pictures_are_served() {
        assert_eq!(picture(b"\x89PNG\r\n"), Some("image/png"));
        assert_eq!(picture(b"RIFF\0\0\0\0WEBPVP8 "), Some("image/webp"));
        assert_eq!(picture(b"<svg onload=x>"), None);
        assert_eq!(picture(b""), None);
    }

    #[test]
    fn a_start_that_fails_is_a_code_never_the_system_text() {
        use std::io::{Error, ErrorKind};
        assert_eq!(not_started(Error::from(ErrorKind::NotFound)), "program-missing");
        assert_eq!(not_started(Error::from(ErrorKind::PermissionDenied)), "start-denied");
        assert_eq!(not_started(Error::other("odd")), "start");
        assert_eq!(not_started(Error::from_raw_os_error(740)), if cfg!(windows) { "start-elevation" } else { "start" });
        assert_eq!(start_code("start-denied".into()), "start-denied");
        assert_eq!(start_code("job: Access is denied. (0x80070005)".into()), "start");
        let err = Command::new("/nowhere/at/all").spawn().map_err(not_started).unwrap_err();
        assert_eq!(err, "program-missing");
    }

    // The game ran and its time is lost: the page must be able to tell that from a game that ended well.
    #[test]
    fn a_session_that_did_not_start_gives_its_code_when_the_game_ends() {
        let (session, uncounted) = started_session(Err("disk".into()));
        assert_eq!(session, Value::Null, "no session to beat or to end");
        assert_eq!(ended_session(json!({ "id": "a", "error": "session" }), uncounted.clone()), json!({ "id": "a", "error": "session", "uncounted": "disk" }));
        assert_eq!(ended_session(json!({ "id": "a", "cancelled": true }), uncounted)["uncounted"], json!("disk"), "a game of Steam's too");
        let (session, uncounted) = started_session(Ok(json!("one")));
        assert_eq!((session, &uncounted), (json!("one"), &None));
        assert_eq!(ended_session(json!({ "seconds": 3 }), uncounted), json!({ "seconds": 3 }), "a counted game says nothing of it");
    }

    // A crash is said even when its time is lost: the player needs its last messages.
    #[test]
    fn an_end_that_was_not_saved_still_says_how_the_game_ended() {
        let crash = Ok(json!({ "name": "Tidal", "crashed": true, "message": "No disc." }));
        assert_eq!(unsaved_session("a", "disk".into(), crash), json!({ "id": "a", "error": "disk", "name": "Tidal", "crashed": true, "message": "No disc." }));
        for unknown in [Err("core-lost".into()), Ok(Value::Null)] {
            assert_eq!(unsaved_session("a", "disk".into(), unknown), json!({ "id": "a", "error": "disk" }));
        }
    }

    #[test]
    fn a_setup_step_running_is_named_and_its_cancel_is_no_failure() {
        assert_eq!(busy(&Playing::default()), Ok(()));
        assert_eq!(busy_with(false, true), Err("already-preparing".into()));
        assert_eq!(busy_with(true, false), Err("already-playing".into()));
        assert_eq!(ended_setup(json!({ "done": false, "code": null }), true)["cancelled"], json!(true));
        assert_eq!(ended_setup(json!({ "done": false, "code": 2 }), false).get("cancelled"), None);
        assert_eq!(ended_setup(json!({ "done": true }), true).get("cancelled"), None, "done before the cancel came");
    }

    // Oort counts the play time: once it is gone, the rest of the game is not counted.
    #[test]
    fn quit_waits_for_a_game_and_for_a_setup_step_as_restart_does() {
        let root = scratch("quit");
        let folder = root.join("game");
        std::fs::create_dir_all(&folder).unwrap();
        let running = || Some((Arc::new(Tracked::of_folder(folder.clone(), 1).unwrap()), Arc::new(AtomicBool::new(false))));
        let asked = |playing: Playing| {
            let mut left = false;
            let answer = leave(&playing, || left = true);
            (answer, left)
        };
        assert_eq!(asked(Playing { game: running(), preparing: None }), (Err("already-playing".into()), false));
        assert_eq!(asked(Playing { game: None, preparing: running() }), (Err("already-preparing".into()), false));
        assert_eq!(asked(Playing::default()), (Ok(()), true), "nothing runs: it quits");
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn one_oort_holds_its_library_folder() {
        let folder = std::env::temp_dir().join(format!("oort-lock-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        let Held::Here(first) = hold(&folder, 1) else { panic!("the first one holds it") };
        assert!(matches!(hold(&folder, 2), Held::Elsewhere), "a second one, even after a wait, does not");
        drop(first);
        assert!(matches!(hold(&folder, 1), Held::Here(_)), "free again once the first one lets it go");
        assert!(matches!(hold(&folder.join("missing/deeper"), 1), Held::Unknown), "no lock file: as before");
        let _ = std::fs::remove_dir_all(&folder);
    }

    fn scratch(name: &str) -> PathBuf {
        let root = std::env::temp_dir().join(format!("oort-adopt-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root).unwrap();
        root
    }

    fn write(path: &Path, text: &str) {
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(path, text).unwrap();
    }

    #[test]
    fn the_first_start_under_the_new_identifier_copies_the_previous_folder_and_leaves_it() {
        let root = scratch("copy");
        let previous = root.join(PREVIOUS_IDENTIFIER);
        let data = root.join("app.oortnx.desktop");
        for (file, text) in [("library.json", "{\"games\":[1]}"), ("sessions.json", "[60]"), ("settings.json", "{\"theme\":\"nord\"}"),
                             ("art/one/cover.png", "png"), ("oort.lock", ""), ("EBWebView/Default/cache", "web")] {
            write(&previous.join(file), text);
        }
        assert_eq!(adopt_previous(&data).unwrap(), Adopted::Copied);
        for file in ["library.json", "sessions.json", "settings.json", "art/one/cover.png"] {
            assert_eq!(std::fs::read(data.join(file)).unwrap(), std::fs::read(previous.join(file)).unwrap(), "{file}");
        }
        assert!(!data.join("oort.lock").exists() && !data.join("EBWebView").exists(), "no lock, no web cache");
        assert!(previous.join("EBWebView/Default/cache").exists() && previous.join("oort.lock").exists(), "the previous folder is only read");
        assert_eq!(adopt_previous(&data).unwrap(), Adopted::Nothing, "once: the new folder is in use");
        assert_eq!(std::fs::read_dir(&root).unwrap().count(), 2, "no staging folder left");
        let _ = std::fs::remove_dir_all(&root);
    }

    // After the copy this start must open the new folder with the player's play time, not the previous one.
    #[test]
    fn the_start_after_a_copy_opens_the_new_folder_with_the_previous_data() {
        let root = scratch("start-copy");
        let previous = root.join(PREVIOUS_IDENTIFIER);
        let data = root.join("app.oortnx.desktop");
        write(&previous.join("sessions.json"), "[60]");
        write(&previous.join("settings.json"), "{\"theme\":\"nord\"}");
        assert_eq!(start_folder(&data), data);
        assert_eq!(std::fs::read_to_string(data.join("sessions.json")).unwrap(), "[60]");
        assert_eq!(std::fs::read_to_string(data.join("settings.json")).unwrap(), "{\"theme\":\"nord\"}");
        assert_eq!(std::fs::read_to_string(previous.join("sessions.json")).unwrap(), "[60]", "the previous folder is only read");
        assert_eq!(start_folder(&data), data, "and the next start stays there");
        let _ = std::fs::remove_dir_all(&root);
    }

    // A new folder already in use must stay the one opened, even when an old one with play time is still there.
    #[test]
    fn a_new_folder_in_use_is_opened_as_it_is_beside_a_previous_one() {
        let root = scratch("start-used");
        let previous = root.join(PREVIOUS_IDENTIFIER);
        let data = root.join("app.oortnx.desktop");
        write(&previous.join("sessions.json"), "[60]");
        write(&data.join("sessions.json"), "[7]");
        assert_eq!(start_folder(&data), data);
        assert_eq!(std::fs::read_to_string(data.join("sessions.json")).unwrap(), "[7]");
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn a_fresh_install_or_a_folder_in_use_is_left_alone() {
        let root = scratch("alone");
        let data = root.join("app.oortnx.desktop");
        assert_eq!(adopt_previous(&data).unwrap(), Adopted::Nothing, "nothing before");
        assert!(!data.exists());
        write(&root.join(PREVIOUS_IDENTIFIER).join("library.json"), "old");
        write(&data.join("library.json"), "new");
        assert_eq!(adopt_previous(&data).unwrap(), Adopted::Nothing);
        assert_eq!(std::fs::read_to_string(data.join("library.json")).unwrap(), "new");
        // An empty folder left by an earlier start is not "in use".
        std::fs::remove_file(data.join("library.json")).unwrap();
        assert_eq!(adopt_previous(&data).unwrap(), Adopted::Copied);
        assert_eq!(std::fs::read_to_string(data.join("library.json")).unwrap(), "old");
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn a_folder_with_only_a_web_cache_or_a_lock_is_not_in_use() {
        let root = scratch("cache");
        let data = root.join("app.oortnx.desktop");
        write(&root.join(PREVIOUS_IDENTIFIER).join("library.json"), "old");
        write(&data.join("EBWebView/Default/cache"), "web");
        write(&data.join("oort.lock"), "");
        assert_eq!(adopt_previous(&data).unwrap(), Adopted::Copied);
        assert_eq!(std::fs::read_to_string(data.join("library.json")).unwrap(), "old");
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn a_previous_version_still_open_is_not_copied() {
        let root = scratch("open");
        let previous = root.join(PREVIOUS_IDENTIFIER);
        let data = root.join("app.oortnx.desktop");
        write(&previous.join("library.json"), "old");
        let Held::Here(open) = hold(&previous, 1) else { panic!("the previous version holds its folder") };
        assert!(adopt_previous(&data).is_err(), "waited, then refused");
        assert!(!data.exists());
        assert_eq!(start_folder(&data), previous, "this start opens the previous folder, whose lock then says it is open");
        drop(open);
        assert_eq!(adopt_previous(&data).unwrap(), Adopted::Copied);
        let _ = std::fs::remove_dir_all(&root);
    }

    #[cfg(windows)]
    #[test]
    fn a_start_retries_the_previous_library_copy_after_a_temporary_failure() {
        let root = scratch("retry");
        let previous = root.join(PREVIOUS_IDENTIFIER);
        let data = root.join("app.oortnx.desktop");
        let stage = root.join(".app.oortnx.desktop-copy");
        let files = [("library.json", r#"{"games":[1]}"#), ("settings.json", r#"{"theme":"nord"}"#)];
        for (file, contents) in files {
            write(&previous.join(file), contents);
        }
        write(&stage, "blocked");
        assert_eq!(start_folder(&data), previous, "the failed start uses the existing library");
        assert!(!data.exists(), "a failed copy does not leave a new library");
        assert_eq!(std::fs::read_to_string(&stage).unwrap(), "blocked");
        for (file, contents) in files {
            assert_eq!(std::fs::read_to_string(previous.join(file)).unwrap(), contents);
        }

        std::fs::rename(&stage, root.join("released-blocker")).unwrap();
        assert_eq!(start_folder(&data), data, "the next start retries the copy");
        for (file, contents) in files {
            assert_eq!(std::fs::read_to_string(data.join(file)).unwrap(), contents);
            assert_eq!(std::fs::read_to_string(previous.join(file)).unwrap(), contents);
        }
        assert!(!stage.exists(), "the completed copy has been moved into place");
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn a_start_retries_the_previous_library_copy_after_a_temporary_failure_and_webkit_start() {
        let root = scratch("retry");
        let previous = root.join(PREVIOUS_IDENTIFIER);
        let data = root.join("app.oortnx.desktop");
        let stage = root.join(".app.oortnx.desktop-copy");
        let files = [("library.json", r#"{"games":[1]}"#), ("settings.json", r#"{"theme":"nord"}"#)];
        for (file, contents) in files {
            write(&previous.join(file), contents);
        }
        // A regular file where the copy needs a directory prevents staging on every platform.
        write(&stage, "blocked");
        assert_eq!(start_folder(&data), previous, "the failed start uses the existing library");
        assert!(!data.exists(), "a failed copy does not leave a new library");

        // The Linux webview uses the new identifier even while the old library is open.
        let cache = data.join("WebKitCache/Version 17/records/entry");
        let earlier_cache = root.join(".app.oortnx.desktop-webkit-cache-0/records/entry");
        write(&cache, "web");
        write(&earlier_cache, "earlier web");
        std::fs::rename(&stage, root.join("released-blocker")).unwrap();
        assert_eq!(start_folder(&data), data, "the next start uses the new folder");
        for (file, contents) in files {
            assert_eq!(std::fs::read_to_string(data.join(file)).ok().as_deref(), Some(contents), "the retry copied {file}");
            assert_eq!(std::fs::read_to_string(previous.join(file)).unwrap(), contents);
        }
        assert!(!stage.exists(), "the completed copy has been moved into place");
        assert_eq!(std::fs::read_to_string(&cache).unwrap(), "web");
        assert_eq!(std::fs::read_to_string(&earlier_cache).unwrap(), "earlier web");
        assert!(!root.join(".app.oortnx.desktop-webkit-cache-1").exists());
        write(&data.join("library.json"), r#"{"games":[2]}"#);
        assert_eq!(adopt_previous(&data).unwrap(), Adopted::Nothing, "do not replace a new library alongside a cache");
        assert_eq!(std::fs::read_to_string(data.join("library.json")).unwrap(), r#"{"games":[2]}"#);
        assert_eq!(std::fs::read_to_string(previous.join("library.json")).unwrap(), files[0].1);
        assert_eq!(std::fs::read_to_string(cache).unwrap(), "web");
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn a_file_or_a_link_named_webkit_cache_is_left_alone() {
        let root = scratch("webkit-entry");
        let data = root.join("app.oortnx.desktop");
        let cache = data.join(WEBKIT_CACHE);
        write(&root.join(PREVIOUS_IDENTIFIER).join("library.json"), "old");
        write(&cache, "personal");
        assert_eq!(adopt_previous(&data).unwrap(), Adopted::Nothing);
        assert!(!data.join("library.json").exists());

        let personal = root.join("personal");
        std::fs::rename(&cache, &personal).unwrap();
        std::os::unix::fs::symlink(&root, &cache).unwrap();
        assert_eq!(adopt_previous(&data).unwrap(), Adopted::Nothing);
        assert!(!data.join("library.json").exists());
        assert_eq!(std::fs::read_link(cache).unwrap(), root);
        assert_eq!(std::fs::read_to_string(personal).unwrap(), "personal");
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn a_webkit_cache_that_cannot_be_restored_is_kept_beside_the_copy() {
        let root = scratch("webkit-restore");
        let previous = root.join(PREVIOUS_IDENTIFIER);
        let data = root.join("app.oortnx.desktop");
        let cache = Path::new("WebKitCache/records/entry");
        write(&previous.join("library.json"), "old");
        write(&previous.join(cache), "old web");
        write(&data.join(cache), "new web");
        assert_eq!(adopt_previous(&data).unwrap(), Adopted::Copied);
        assert_eq!(std::fs::read_to_string(data.join("library.json")).unwrap(), "old");
        assert_eq!(std::fs::read_to_string(data.join(cache)).unwrap(), "old web");
        assert_eq!(std::fs::read_to_string(previous.join(cache)).unwrap(), "old web");
        assert_eq!(std::fs::read_to_string(root.join(".app.oortnx.desktop-webkit-cache-0/records/entry")).unwrap(), "new web");
    }

    #[test]
    fn a_copy_that_cannot_finish_leaves_both_folders_as_they_were() {
        let root = scratch("stale");
        let previous = root.join(PREVIOUS_IDENTIFIER);
        let data = root.join("app.oortnx.desktop");
        write(&previous.join("library.json"), "old");
        // A staging folder left by a copy that was cut: it is not the library, and the next copy replaces it.
        write(&root.join(".app.oortnx.desktop-copy").join("library.json"), "half");
        assert_eq!(adopt_previous(&data).unwrap(), Adopted::Copied);
        assert_eq!(std::fs::read_to_string(data.join("library.json")).unwrap(), "old");
        #[cfg(unix)]
        {
            let root = scratch("link");
            let previous = root.join(PREVIOUS_IDENTIFIER);
            write(&previous.join("library.json"), "old");
            std::os::unix::fs::symlink("/etc", previous.join("odd")).unwrap();
            let data = root.join("app.oortnx.desktop");
            assert!(adopt_previous(&data).is_err(), "an odd entry stops the copy");
            assert!(!data.exists() && !root.join(".app.oortnx.desktop-copy").exists());
            assert_eq!(start_folder(&data), previous, "this start opens the previous folder; the next one copies again");
            let _ = std::fs::remove_dir_all(&root);
        }
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn a_plan_becomes_a_command() {
        let plan = json!({ "program": "/g/run", "args": ["--a", "b c"], "env": { "X": "1" }, "directory": "/g" });
        let cmd = command(&plan).unwrap();
        assert_eq!(cmd.get_args().collect::<Vec<_>>(), ["--a", "b c"]);
        assert_eq!(cmd.get_current_dir(), Some(Path::new("/g")));
        assert!(command(&json!({ "args": [] })).is_err());
    }
}
