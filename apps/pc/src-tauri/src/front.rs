//! The window of the game that runs, brought back in front. Only a window of the session's own processes is ever touched.

/// The game's window among those of its processes, given front to back with the room each takes: the largest, since a
/// launcher or a console may stay open beside the game, and the one in front between equals. One without room is no
/// window a player sees.
#[cfg(any(windows, target_os = "linux", test))]
fn choose<T: Copy>(windows: &[(T, i64)]) -> Option<T> {
    windows.iter().filter(|w| w.1 > 1).rev().max_by_key(|w| w.1).map(|w| w.0)
}

/// How long a game has to open its window again, then to take the front.
#[cfg(windows)]
const ANSWER: std::time::Duration = std::time::Duration::from_millis(1500);

/// True once a window of the game is in front, which is seen, not believed: Windows may refuse, and answers before the
/// window is there. Waits up to twice `ANSWER`: never on the main thread, nor under a lock.
#[cfg(windows)]
pub fn bring(session: &crate::session::Tracked) -> bool {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::UI::Input::KeyboardAndMouse::{SendInput, INPUT, INPUT_MOUSE};
    use windows::Win32::UI::WindowsAndMessaging::{GetForegroundWindow, IsIconic, SetForegroundWindow, ShowWindowAsync, SW_RESTORE};
    session.with_windows(|windows, ours| {
        let windows: Vec<(isize, i64)> = windows.into_iter().map(|w| (w, room(w))).collect();
        // The one chosen may have closed since, and its number gone to another program's window.
        let Some(game) = choose(&windows).filter(|w| ours(*w)).map(|w| HWND(w as _)) else { return false };
        unsafe {
            // Asked, not waited for: a game that hangs must not hang Oort.
            if IsIconic(game).as_bool() {
                let _ = ShowWindowAsync(game, SW_RESTORE);
                seen(ANSWER, || !IsIconic(game).as_bool());
            }
            // While the page has the keyboard, the right to give the front away is WebView2's process's, not Oort's
            // (MicrosoftEdge/WebView2Feedback#1526). It is also the last one's to have sent input: a mouse event that
            // says nothing, as PowerToys sends before it switches windows. No key, which the game would hear.
            SendInput(&[INPUT { r#type: INPUT_MOUSE, ..Default::default() }], std::mem::size_of::<INPUT>() as i32);
            let _ = SetForegroundWindow(game);
            seen(ANSWER, || ours(GetForegroundWindow().0 as isize) && !IsIconic(game).as_bool())
        }
    })
}

/// Whether `done` came true within `limit`.
#[cfg(any(windows, test))]
fn seen(limit: std::time::Duration, done: impl Fn() -> bool) -> bool {
    let until = std::time::Instant::now() + limit;
    while !done() {
        if std::time::Instant::now() >= until {
            return false;
        }
        std::thread::sleep(std::time::Duration::from_millis(20));
    }
    true
}

/// The room a window takes once restored: a minimized one would say nothing of itself.
#[cfg(windows)]
fn room(window: isize) -> i64 {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::UI::WindowsAndMessaging::{
        GetSystemMetrics, GetWindowPlacement, SM_CXSCREEN, SM_CYSCREEN, SW_SHOWMAXIMIZED, WINDOWPLACEMENT, WPF_RESTORETOMAXIMIZED,
    };
    let mut at = WINDOWPLACEMENT { length: std::mem::size_of::<WINDOWPLACEMENT>() as u32, ..Default::default() };
    if unsafe { GetWindowPlacement(HWND(window as _), &mut at) }.is_err() {
        return 0;
    }
    if at.showCmd == SW_SHOWMAXIMIZED.0 as u32 || at.flags.contains(WPF_RESTORETOMAXIMIZED) {
        return unsafe { i64::from(GetSystemMetrics(SM_CXSCREEN)) * i64::from(GetSystemMetrics(SM_CYSCREEN)) };
    }
    let r = at.rcNormalPosition;
    i64::from(r.right - r.left) * i64::from(r.bottom - r.top)
}

/// `oort`: Oort's own window, whose clock dates the request, or the window manager takes it for a theft of focus.
/// Under Wayland no window can ask for another: nothing is done. On the main thread, as all of GTK.
#[cfg(target_os = "linux")]
pub fn bring(oort: &gtk::gdk::Window, pids: &[u32]) -> bool {
    use gtk::{gdk, prelude::*};
    let Some(clock) = oort.downcast_ref::<gdkx11::X11Window>() else { return false };
    // Given back to front.
    let windows = oort.screen().window_stack();
    let of_game: Vec<(&gdk::Window, i64)> = windows
        .iter()
        .rev()
        .filter(|w| owner(w).is_some_and(|pid| pids.contains(&pid)))
        .map(|w| (w, i64::from(w.width()) * i64::from(w.height())))
        .collect();
    let Some(game) = choose(&of_game) else { return false };
    game.focus(gdkx11::x11_get_server_time(clock));
    true
}

#[cfg(target_os = "linux")]
fn owner(window: &gtk::gdk::Window) -> Option<u32> {
    use gtk::gdk::{property_get, Atom};
    let (_, format, value) = property_get(window, &Atom::intern("_NET_WM_PID"), &Atom::intern("CARDINAL"), 0, 4, 0)?;
    // A 32-bit property comes as the system's long.
    let long = value.get(..std::mem::size_of::<libc::c_ulong>())?.try_into().ok()?;
    (format == 32).then(|| libc::c_ulong::from_ne_bytes(long) as u32)
}

#[cfg(test)]
mod tests {
    use super::{choose, seen};

    // The front changes some time after it was asked for, or never: Oort steps aside only in the second case.
    #[test]
    fn the_game_is_in_front_once_it_is_seen_there() {
        let (asked, limit) = (std::cell::Cell::new(0), std::time::Duration::from_millis(100));
        assert!(seen(std::time::Duration::from_secs(30), || asked.replace(asked.get() + 1) == 2), "in front a little later");
        assert!(!seen(limit, || false), "never in front, whatever Windows answered");
    }

    #[test]
    fn the_window_gone_back_to_is_the_game_s_own() {
        assert_eq!(choose::<u8>(&[]), None, "no window: Oort steps aside instead");
        assert_eq!(choose(&[('a', 0), ('b', 1)]), None, "a helper nobody sees is not the game");
        assert_eq!(choose(&[('l', 300 * 200), ('g', 1920 * 1080)]), Some('g'), "the game, not the launcher in front of it");
        assert_eq!(choose(&[('f', 1920 * 1080), ('b', 1920 * 1080)]), Some('f'), "the one in front between equals");
    }
}
