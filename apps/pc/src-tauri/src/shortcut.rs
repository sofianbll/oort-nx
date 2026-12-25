//! Windows shortcuts (.lnk): what one opens, its options and its folder, read from its file. Nothing is started, and
//! `IShellLink::Resolve` is never called: it looks for a target that moved, may show a window and may ask the network.

use serde_json::{json, Value};
use std::io::Read;
use std::path::Path;
use windows::core::{Interface, Result as Outcome, HSTRING};
use windows::Win32::Foundation::{LocalFree, HLOCAL};
use windows::Win32::Storage::FileSystem::{GetDriveTypeW, QueryDosDeviceW};
use windows::Win32::System::Com::{CoCreateInstance, CoInitializeEx, CoUninitialize, IPersistFile, CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED, STGM_READ};
use windows::Win32::System::Environment::ExpandEnvironmentStringsW;
use windows::Win32::UI::Shell::{CommandLineToArgvW, IShellLinkW, ShellLink, SLGP_RAWPATH};

/// A shortcut is a few kilobytes; a larger file is not read.
const MAX_FILE: u64 = 1 << 20;
/// The longest path or command line Windows has, in UTF-16 units.
const MAX_TEXT: usize = 32_768;
/// `HasDarwinID` among the flags of a shortcut's header (MS-SHLLINK 2.1.1), in its byte 21.
const INSTALLER: (usize, u8) = (21, 0x10);
/// `DRIVE_REMOTE` of GetDriveTypeW.
const REMOTE: u32 = 4;
/// What this app starts on Windows, as the file picker lists it (Files.swift).
const PROGRAMS: [&str; 3] = ["exe", "bat", "cmd"];

#[derive(Debug, PartialEq)]
struct Shortcut {
    program: String,
    args: Vec<String>,
    directory: Option<String>,
    /// The program is on the network: nothing asked whether it is there.
    network: bool,
}

/// The page names a shortcut as the program: the core gets what it opens. The codes are the page's (app.js, `reasons`).
pub fn follow(method: &str, mut params: Value) -> Result<Value, String> {
    let key = match method {
        "programs.add" | "programs.relink" => "program",
        "programs.about" => "path",
        _ => return Ok(params),
    };
    let Some(file) = params[key].as_str().filter(|p| is_shortcut(p)).map(str::to_string) else { return Ok(params) };
    let link = apart(|| read(&file)).ok_or("program-missing")?;
    if link.network {
        return Err("shortcut-network".into());
    }
    params["link"] = json!({ "program": link.program, "args": link.args, "directory": link.directory });
    Ok(params)
}

/// The file picker's answer, with what each of its shortcuts opens and whether that is there.
pub fn describe(page: &mut Value) {
    let Some(entries) = page["entries"].as_array_mut() else { return };
    apart(|| {
        for entry in entries {
            let Some(file) = entry["path"].as_str().filter(|p| is_shortcut(p)) else { continue };
            if let Some(link) = read(file) {
                let found = link.network || Path::new(&link.program).is_file();
                entry["link"] = json!({ "kind": "shortcut", "found": found, "opens": link.program });
            }
        }
    });
}

fn is_shortcut(path: &str) -> bool {
    Path::new(path).extension().is_some_and(|e| e.eq_ignore_ascii_case("lnk"))
}

/// The shell's objects need a thread that is only theirs: the one that asks may already belong to another kind.
fn apart<T: Send>(work: impl FnOnce() -> T + Send) -> T {
    let run = || {
        let ready = unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED) }.is_ok();
        let out = work();
        if ready {
            unsafe { CoUninitialize() };
        }
        out
    };
    std::thread::scope(|s| s.spawn(run).join()).unwrap_or_else(|e| std::panic::resume_unwind(e))
}

/// None for a file that is not a shortcut, is damaged, or opens anything but a program. Also for one Windows Installer
/// keeps for a program it can repair: the path in it can be an icon's, and only Windows Installer knows the program's.
fn read(file: &str) -> Option<Shortcut> {
    let file = file.replace('/', "\\");
    if !std::fs::metadata(&file).is_ok_and(|m| m.is_file() && m.len() <= MAX_FILE) {
        return None;
    }
    let mut header = [0; INSTALLER.0 + 1];
    std::fs::File::open(&file).ok()?.read_exact(&mut header).ok()?;
    if header[INSTALLER.0] & INSTALLER.1 != 0 {
        return None;
    }
    let [program, args, directory] = unsafe { load(&file) }.ok()?;
    let (program, args, directory) = (expand(&text(&program)?)?, expand(&text(&args)?)?, expand(&text(&directory)?)?);
    let runs = Path::new(&program).extension().is_some_and(|e| PROGRAMS.iter().any(|p| e.eq_ignore_ascii_case(p)));
    if !runs || !Path::new(&program).is_absolute() {
        return None;
    }
    // A folder on the network would be asked for at each launch: the program's own is used instead.
    let directory = Some(directory).filter(|d| Path::new(d).is_absolute() && !is_network(d));
    Some(Shortcut { network: is_network(&program), args: split(&args)?, program, directory })
}

unsafe fn load(file: &str) -> Outcome<[Vec<u16>; 3]> {
    let link: IShellLinkW = CoCreateInstance(&ShellLink, None, CLSCTX_INPROC_SERVER)?;
    link.cast::<IPersistFile>()?.Load(&HSTRING::from(file), STGM_READ)?;
    let (mut program, mut args, mut directory) = (vec![0; MAX_TEXT], vec![0; MAX_TEXT], vec![0; MAX_TEXT]);
    // The path as it is written: Windows does not look at the target.
    link.GetPath(&mut program, std::ptr::null_mut(), SLGP_RAWPATH.0 as u32)?;
    link.GetArguments(&mut args)?;
    link.GetWorkingDirectory(&mut directory)?;
    Ok([program, args, directory])
}

/// Up to its zero; None when it has none or is not valid UTF-16.
fn text(letters: &[u16]) -> Option<String> {
    String::from_utf16(&letters[..letters.iter().position(|c| *c == 0)?]).ok()
}

/// `%ProgramFiles%` and the like, as Windows fills them when it opens a shortcut.
fn expand(value: &str) -> Option<String> {
    if !value.contains('%') {
        return Some(value.into());
    }
    let mut out = vec![0; MAX_TEXT];
    match unsafe { ExpandEnvironmentStringsW(&HSTRING::from(value), Some(&mut out)) } as usize {
        1..=MAX_TEXT => text(&out),
        _ => None,
    }
}

/// The options one by one, as Windows gives them to a program.
fn split(args: &str) -> Option<Vec<String>> {
    if args.trim().is_empty() {
        return Some(Vec::new());
    }
    let mut count = 0;
    // The first word of a command line is the program, which has rules of its own.
    let list = unsafe { CommandLineToArgvW(&HSTRING::from(format!("x {args}")), &mut count) };
    if list.is_null() {
        return None;
    }
    let out = (1..count as usize).map(|i| unsafe { (*list.add(i)).to_string() }.ok()).collect();
    unsafe { LocalFree(Some(HLOCAL(list.cast()))) };
    out
}

/// A server's folder, by its name or by a drive letter. Only this computer's own tables are read: no server is asked.
fn is_network(path: &str) -> bool {
    let path = path.replace('/', "\\");
    let local = [r"\\?\", r"\\.\"].iter().find_map(|p| path.strip_prefix(p)).unwrap_or(&path);
    match local.as_bytes() {
        [letter, b':', ..] if letter.is_ascii_alphabetic() => is_remote(*letter as char),
        // `\\server`, `\\?\UNC\server`, and the device names nobody writes in a shortcut.
        _ => true,
    }
}

fn is_remote(letter: char) -> bool {
    let mut device = [0; 1024];
    let length = unsafe { QueryDosDeviceW(&HSTRING::from(format!("{letter}:")), Some(&mut device)) };
    // `subst` can give a letter to a server's folder: that one is told by its name alone.
    if length > 0 && text(&device).is_some_and(|d| d.to_ascii_uppercase().starts_with(r"\??\UNC\")) {
        return true;
    }
    unsafe { GetDriveTypeW(&HSTRING::from(format!("{letter}:\\"))) == REMOTE }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;
    use std::time::{Duration, Instant};
    use windows::Win32::Storage::FileSystem::{DefineDosDeviceW, DDD_RAW_TARGET_PATH, DDD_REMOVE_DEFINITION};

    /// A folder of this test's own, removed at its end.
    struct Folder(PathBuf);

    impl Folder {
        fn new(name: &str) -> Folder {
            let path = std::env::temp_dir().join(format!("oort-shortcut-{name}-{}", std::process::id()));
            let _ = std::fs::remove_dir_all(&path);
            std::fs::create_dir_all(&path).unwrap();
            // Its full name: the temporary folder can come under a short one (RUNNER~1), which a shortcut does not keep.
            let whole = path.canonicalize().unwrap().to_string_lossy().trim_start_matches(r"\\?\").to_string();
            Folder(whole.into())
        }

        fn at(&self, name: &str) -> String {
            self.0.join(name).to_string_lossy().into_owned()
        }

        /// A program that would leave a trace: its options, and the folder it started in.
        fn program(&self, name: &str) -> String {
            let path = self.at(name);
            std::fs::create_dir_all(Path::new(&path).parent().unwrap()).unwrap();
            std::fs::write(&path, format!("@echo off\r\n> \"{}\" echo %*\r\n>> \"{}\" cd\r\n", self.at("ran.txt"), self.at("ran.txt"))).unwrap();
            path
        }

        fn ran(&self) -> Option<String> {
            // In the console's own letters.
            std::fs::read(self.at("ran.txt")).ok().map(|b| String::from_utf8_lossy(&b).into_owned())
        }

        /// A shortcut as Windows writes one.
        fn shortcut(&self, name: &str, target: &str, args: &str, directory: &str) -> String {
            let path = self.at(name);
            apart(|| unsafe {
                let link: IShellLinkW = CoCreateInstance(&ShellLink, None, CLSCTX_INPROC_SERVER)?;
                link.SetPath(&HSTRING::from(target))?;
                link.SetArguments(&HSTRING::from(args))?;
                link.SetWorkingDirectory(&HSTRING::from(directory))?;
                link.cast::<IPersistFile>()?.Save(&HSTRING::from(path.as_str()), true)
            })
            .unwrap();
            path
        }

        /// The same file format by hand (MS-SHLLINK), its target only in an EnvironmentVariableDataBlock: Windows itself
        /// would ask the server while it writes a shortcut to one.
        fn written(&self, name: &str, target: &str) -> String {
            let mut bytes = vec![0x4c, 0, 0, 0, 1, 0x14, 2, 0, 0, 0, 0, 0, 0xc0, 0, 0, 0, 0, 0, 0, 0x46];
            bytes.extend(0x280u32.to_le_bytes()); // HasExpString, IsUnicode
            bytes.extend([0; 36]);
            bytes.extend(1u32.to_le_bytes()); // SW_SHOWNORMAL
            bytes.extend([0; 12]);
            bytes.extend(0x314u32.to_le_bytes());
            bytes.extend(0xa000_0001u32.to_le_bytes());
            let mut narrow = target.as_bytes().to_vec();
            narrow.resize(260, 0);
            let mut wide: Vec<u8> = target.encode_utf16().flat_map(u16::to_le_bytes).collect();
            wide.resize(520, 0);
            bytes.extend(narrow);
            bytes.extend(wide);
            bytes.extend([0; 4]);
            let path = self.at(name);
            std::fs::write(&path, bytes).unwrap();
            path
        }
    }

    impl Drop for Folder {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    fn opened(file: &str) -> Option<Shortcut> {
        apart(|| read(file))
    }

    /// What the page is told of one shortcut.
    fn told(file: &str) -> Value {
        let mut page = json!({ "entries": [{ "name": "a", "path": file.replace('\\', "/"), "link": { "kind": "shortcut", "found": false } }] });
        describe(&mut page);
        page["entries"][0]["link"].take()
    }

    // The options and the folder reach the program, and reading the shortcut starts nothing.
    #[test]
    fn a_shortcut_starts_its_program_with_its_options_in_its_folder() {
        let folder = Folder::new("whole");
        let (program, work) = (folder.program("Forêt & jeu\\run.cmd"), folder.at("Dossier d’été"));
        std::fs::create_dir_all(&work).unwrap();
        let file = folder.shortcut("Course.lnk", &program, r#"-w "deux mots" --n=1"#, &work);
        let link = opened(&file).unwrap();
        assert_eq!(link, Shortcut { program: program.clone(), args: vec!["-w".into(), "deux mots".into(), "--n=1".into()], directory: Some(work.clone()), network: false });
        assert_eq!(told(&file), json!({ "kind": "shortcut", "found": true, "opens": program }));
        let params = follow("programs.add", json!({ "program": file.replace('\\', "/"), "name": "" })).unwrap();
        assert_eq!(params["link"], json!({ "program": program, "args": ["-w", "deux mots", "--n=1"], "directory": work }));
        assert_eq!(folder.ran(), None, "read, never run");

        let plan = json!({ "program": program, "args": params["link"]["args"], "env": {}, "directory": work });
        assert!(crate::command(&plan).unwrap().status().unwrap().success());
        let ran = folder.ran().unwrap();
        assert!(ran.contains(r#"-w "deux mots""#) && ran.contains("--n=1"), "{ran}");
        assert!(ran.lines().nth(1).is_some_and(|l| l.contains("Dossier d")), "{ran}");
    }

    #[test]
    fn a_target_that_left_is_said_and_not_looked_for() {
        let folder = Folder::new("gone");
        let program = folder.program("old\\run.cmd");
        let file = folder.shortcut("a.lnk", &program, "", "");
        // Beside it, the same name: Resolve would take it.
        std::fs::create_dir_all(folder.at("new")).unwrap();
        std::fs::rename(&program, folder.at("new\\run.cmd")).unwrap();
        assert_eq!(told(&file), json!({ "kind": "shortcut", "found": false, "opens": program }));
        let link = opened(&file).unwrap();
        assert_eq!((link.program, link.args, link.directory), (program, vec![], None));
    }

    // 192.0.2.1 is kept for documentation: no machine answers there. The time is a guard, not a proof that no server is
    // asked: without a route to it, asking would fail at once too.
    #[test]
    fn a_program_on_the_network_is_refused() {
        let folder = Folder::new("network");
        let from = Instant::now();
        for (name, target) in [("a.lnk", r"\\192.0.2.1\games\run.exe"), ("b.lnk", r"\\?\UNC\192.0.2.1\games\run.exe")] {
            let file = folder.written(name, target);
            assert!(opened(&file).unwrap().network, "{target}");
            assert_eq!(told(&file), json!({ "kind": "shortcut", "found": true, "opens": target }));
            for (method, key) in [("programs.add", "program"), ("programs.relink", "program"), ("programs.about", "path")] {
                assert_eq!(follow(method, json!({ key: file })), Err("shortcut-network".into()), "{method}");
            }
        }
        assert!(from.elapsed() < Duration::from_secs(2), "{:?}", from.elapsed());
    }

    // Add a program reads the Start menu by itself: what is not a program of this computer never reaches the core.
    #[test]
    fn a_part_of_the_start_menu_comes_back_without_the_network_and_what_does_not_read() {
        let folder = Folder::new("menu");
        let program = folder.program("run.cmd");
        let (good, network, damaged) = (folder.shortcut("a.lnk", &program, "-w", ""), folder.written("b.lnk", r"\\192.0.2.1\games\run.exe"), folder.at("c.lnk"));
        std::fs::write(&damaged, "x").unwrap();
        let asked = std::cell::RefCell::new(Vec::new());
        let core = |params: Value| {
            asked.borrow_mut().push(params.clone());
            Ok(if params["links"].is_null() { json!({ "more": true, "read": [good, network, damaged] }) } else { json!({ "programs": [] }) })
        };
        assert_eq!(crate::found(core, &json!({ "more": false, "links": "of the page" })), Ok(json!({ "programs": [] })));
        let link = json!({ "program": program, "args": ["-w"], "directory": null });
        assert_eq!(*asked.borrow(), [json!({ "more": false }), json!({ "links": [{ "path": good, "link": link }] })]);
        assert_eq!(folder.ran(), None);
    }

    #[test]
    fn a_letter_given_to_a_server_is_the_network() {
        let (letter, target) = (HSTRING::from("O:"), HSTRING::from(r"\??\UNC\192.0.2.1\games"));
        assert!(!is_network(r"O:\run.exe"), "a letter nobody uses");
        unsafe { DefineDosDeviceW(DDD_RAW_TARGET_PATH, &letter, &target) }.unwrap();
        let seen = is_network(r"o:/run.exe");
        unsafe { DefineDosDeviceW(DDD_RAW_TARGET_PATH | DDD_REMOVE_DEFINITION, &letter, &target) }.unwrap();
        assert!(seen);
        assert!(!is_network(&std::env::temp_dir().to_string_lossy()));
        assert!(!is_network(r"\\?\C:\Windows"));
    }

    #[test]
    fn a_damaged_file_or_one_that_opens_no_program_gives_nothing() {
        let folder = Folder::new("damaged");
        let program = folder.program("run.cmd");
        let whole = std::fs::read(folder.shortcut("whole.lnk", &program, "", "")).unwrap();
        for length in [0, 4, 40, 75] {
            let file = folder.at("cut.lnk");
            std::fs::write(&file, &whole[..length]).unwrap();
            assert_eq!(opened(&file), None, "{length} bytes");
            assert_eq!(told(&file), json!({ "kind": "shortcut", "found": false }));
            assert_eq!(follow("programs.add", json!({ "program": file })), Err("program-missing".into()));
        }
        // Cut anywhere, or with any byte changed, it never stops the app.
        for at in (76..whole.len()).step_by(7) {
            let file = folder.at("odd.lnk");
            std::fs::write(&file, &whole[..at]).unwrap();
            opened(&file);
            let mut changed = whole.clone();
            changed[at] ^= 0xff;
            std::fs::write(&file, changed).unwrap();
            opened(&file);
        }
        // One of Windows Installer's.
        let mut installer = whole.clone();
        installer[21] |= 0x10;
        std::fs::write(folder.at("installer.lnk"), installer).unwrap();
        std::fs::write(folder.at("large.lnk"), [whole, vec![0; MAX_FILE as usize]].concat()).unwrap();
        std::fs::write(folder.at("read me.txt"), "text").unwrap();
        folder.shortcut("text.lnk", &folder.at("read me.txt"), "", "");
        folder.shortcut("folder.lnk", &folder.at(""), "", "");
        for name in ["installer.lnk", "large.lnk", "text.lnk", "folder.lnk", "missing.lnk"] {
            assert_eq!(opened(&folder.at(name)), None, "{name}");
        }
        assert_eq!(folder.ran(), None);
    }

    #[test]
    fn anything_else_goes_to_the_core_as_it_came() {
        for (method, params) in [("programs.add", json!({ "program": "C:/a/run.exe" })), ("game", json!({ "id": "a.lnk" })), ("programs.about", json!({}))] {
            assert_eq!(follow(method, params.clone()), Ok(params));
        }
    }

    #[test]
    fn options_are_split_and_filled_as_windows_does() {
        assert_eq!(split(r#"  -a "b c" \"d\" "" "#), Some(vec!["-a".into(), "b c".into(), "\"d\"".into(), "".into()]));
        assert_eq!(split("  "), Some(vec![]));
        assert_eq!(expand("100% %OORT_NOWHERE%").as_deref(), Some("100% %OORT_NOWHERE%"), "what has no value stays");
        assert_eq!(expand(r"%SystemRoot%\x"), Some(format!(r"{}\x", std::env::var("SystemRoot").unwrap())));
        assert_eq!(text(&[0xd800, 0]), None, "half a letter");
        assert_eq!(text(&[65]), None, "no end");
    }
}
