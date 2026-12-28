// What the proofs ask Windows itself: which window is in front, a picture of the screen, a real key. Never shipped.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

static class Desk {
    [StructLayout(LayoutKind.Sequential)] struct Rect { public int l, t, r, b; }
    [StructLayout(LayoutKind.Sequential)] struct NativePoint { public int x, y; }
    delegate bool Each(IntPtr w, IntPtr p);
    [DllImport("user32.dll")] static extern bool EnumWindows(Each e, IntPtr p);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr w, out int pid);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr w);
    [DllImport("user32.dll")] static extern bool PostMessageW(IntPtr w, uint msg, IntPtr wp, IntPtr lp);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr w);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr w, uint c);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr w);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr w, out Rect r);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr w, out Rect r);
    [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr w, ref NativePoint point);
    [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(NativePoint point);
    [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr w, uint flags);
    [DllImport("user32.dll")] static extern bool GetCursorPos(out NativePoint point);
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern void mouse_event(uint flags, uint x, uint y, uint data, UIntPtr extra);
    [DllImport("user32.dll", ExactSpelling = true)] static extern IntPtr SendMessageTimeoutW(IntPtr w, uint msg, IntPtr wp, IntPtr lp, uint flags, uint ms, out IntPtr result);
    [DllImport("user32.dll")] static extern bool MoveWindow(IntPtr w, int x, int y, int wd, int h, bool paint);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr w, int how);
    [DllImport("user32.dll")] static extern int GetWindowLongW(IntPtr w, int index);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowTextW(IntPtr w, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern void keybd_event(byte k, byte scan, uint flags, UIntPtr x);
    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
    [DllImport("user32.dll", CharSet = CharSet.Ansi)] static extern int EnumDisplaySettingsA(string d, int n, ref Mode m);
    [DllImport("user32.dll", CharSet = CharSet.Ansi)] static extern int ChangeDisplaySettingsA(ref Mode m, int flags);
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    struct Mode {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string device;
        public short spec, driver, size, extra; public int fields, x, y, orientation, output;
        public short color, duplex, yres, tt, collate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string form;
        public short log; public int bits, w, h, flags, hz, icm, icmi, media, dither, r1, r2, pw, ph;
    }

    static IntPtr Main_(int pid) {
        IntPtr best = IntPtr.Zero; int area = -1;
        EnumWindows((w, p) => {
            int owner; GetWindowThreadProcessId(w, out owner);
            if (owner == pid && IsWindowVisible(w) && GetWindow(w, 4) == IntPtr.Zero) {
                Rect r; GetWindowRect(w, out r);
                int a = (r.r - r.l) * (r.b - r.t);
                if (a > area) { area = a; best = w; }
            }
            return true;
        }, IntPtr.Zero);
        return best;
    }
    static string Title(IntPtr w) { var s = new StringBuilder(200); GetWindowTextW(w, s, 200); return s.ToString(); }
    static int Pid(IntPtr w) { int p; GetWindowThreadProcessId(w, out p); return p; }

    // A real click on Oort's caption activates it when Start keeps the foreground despite Escape.
    static void ClickCaption(IntPtr w) {
        Rect frame; NativePoint client = new NativePoint(), cursor, placed;
        if (!GetWindowRect(w, out frame) || !ClientToScreen(w, ref client) || client.y <= frame.t) return;
        var caption = new NativePoint { x = (frame.l + frame.r) / 2, y = (frame.t + client.y) / 2 };
        if (GetAncestor(WindowFromPoint(caption), 2) != w) return; // GA_ROOT: the point must not hit Start.
        IntPtr hit;
        var packed = new IntPtr((caption.x & 0xffff) | (caption.y << 16));
        if (SendMessageTimeoutW(w, 0x84, IntPtr.Zero, packed, 2, 250, out hit) == IntPtr.Zero || hit.ToInt32() != 2) return; // WM_NCHITTEST / HTCAPTION
        if (!GetCursorPos(out cursor) || !SetCursorPos(caption.x, caption.y)) return;
        if (GetCursorPos(out placed) && placed.x == caption.x && placed.y == caption.y && GetAncestor(WindowFromPoint(placed), 2) == w) {
            mouse_event(2, 0, 0, 0, UIntPtr.Zero); mouse_event(4, 0, 0, 0, UIntPtr.Zero);
            Thread.Sleep(60);
            Console.WriteLine("Clicked the visible Oort caption; foreground pid {0}", Pid(GetForegroundWindow()));
        }
        SetCursorPos(cursor.x, cursor.y);
    }

    // The runner's own prompt: wsl.exe in this session, titled by its own path, as the hosted image leaves it. Closing it
    // takes nothing from what the proof checks; it is no window of the app and of no game.
    static bool RunnerWslPrompt(Process p, IntPtr w) {
        try {
            string wsl = System.IO.Path.Combine(Environment.GetEnvironmentVariable("SystemRoot") ?? @"C:\Windows", @"System32\wsl.exe");
            return Environment.GetEnvironmentVariable("RUNNER_ENVIRONMENT") == "github-hosted"
                && string.Equals(p.ProcessName, "wsl", StringComparison.OrdinalIgnoreCase)
                && p.SessionId == Process.GetCurrentProcess().SessionId
                && string.Equals(p.MainModule.FileName, wsl, StringComparison.OrdinalIgnoreCase)
                && string.Equals(Title(w), wsl, StringComparison.OrdinalIgnoreCase);
        } catch { return false; }
    }

    static bool Front(int pid) {
        IntPtr w = Main_(pid);
        // Restore from outside the app, without clearing its cached state via WM_SYSCOMMAND.
        if (IsIconic(w)) ShowWindow(w, 9);
        // Windows lets a program take the front after a key of its own (F24: nothing listens to it). What a runner
        // leaves on its screen steps aside.
        for (int i = 0; i < 6 && Pid(GetForegroundWindow()) != pid; i++) {
            if (i > 0) {
                IntPtr f = GetForegroundWindow();
                bool startMenu = false;
                try {
                    var blocker = Process.GetProcessById(Pid(f));
                    Console.WriteLine(blocker.ProcessName + " keeps the front");
                    startMenu = blocker.ProcessName == "StartMenuExperienceHost";
                    if (RunnerWslPrompt(blocker, f)) {
                        // Ask it to close, as the player would; end it only if it stays.
                        PostMessageW(f, 0x10, IntPtr.Zero, IntPtr.Zero); Thread.Sleep(500);
                        if (GetForegroundWindow() == f) { blocker.Kill(); Thread.Sleep(600); }
                        if (GetForegroundWindow() != f) Console.WriteLine("Closed the runner's WSL prompt (pid {0}), it had taken the front", blocker.Id);
                    } else if (startMenu || blocker.ProcessName == "SearchHost" || Title(f) == "Microsoft account") {
                        keybd_event(0x1B, 0, 0, UIntPtr.Zero); keybd_event(0x1B, 0, 2, UIntPtr.Zero); Thread.Sleep(200);
                        if (startMenu && GetForegroundWindow() == f && Environment.GetEnvironmentVariable("RUNNER_ENVIRONMENT") == "github-hosted")
                            ClickCaption(w);
                        if (!startMenu && GetForegroundWindow() == f) { blocker.Kill(); Thread.Sleep(600); }
                    }
                } catch { }
                // Retry activating Oort even if Escape did not dismiss Start. Do not minimize Start itself.
                if (!startMenu && GetForegroundWindow() == f) ShowWindow(f, 6);
            }
            keybd_event(0x87, 0, 0, UIntPtr.Zero); keybd_event(0x87, 0, 2, UIntPtr.Zero);
            SetForegroundWindow(w); Thread.Sleep(300);
        }
        return Pid(GetForegroundWindow()) == pid;
    }

    static int Main(string[] a) {
        SetProcessDPIAware();
        switch (a[0]) {
            case "screen": {
                var m = new Mode(); m.size = (short)Marshal.SizeOf(m);
                EnumDisplaySettingsA(null, -1, ref m);
                m.w = int.Parse(a[1]); m.h = int.Parse(a[2]); m.fields = 0x80000 | 0x100000;
                int result = ChangeDisplaySettingsA(ref m, 0);
                Console.WriteLine("screen " + Screen.PrimaryScreen.Bounds + " result " + result);
                return 0;
            }
            case "shot": {
                var b = Screen.PrimaryScreen.Bounds;
                using (var image = new Bitmap(b.Width, b.Height))
                using (var g = Graphics.FromImage(image)) {
                    g.CopyFromScreen(b.Location, Point.Empty, b.Size);
                    image.Save(a[1], ImageFormat.Png);
                }
                return 0;
            }
            case "state": {
                int pid = int.Parse(a[1]);
                IntPtr w = Main_(pid), f = GetForegroundWindow();
                Rect r = new Rect(), c = new Rect();
                if (w != IntPtr.Zero) { GetWindowRect(w, out r); GetClientRect(w, out c); }
                bool decorated = (GetWindowLongW(w, -16) & 0x00C00000) == 0x00C00000; // GWL_STYLE, WS_CAPTION
                Console.WriteLine("{\"window\":" + (w != IntPtr.Zero ? "true" : "false") + ",\"minimized\":" + (IsIconic(w) ? "true" : "false") + ",\"front\":" + (Pid(f) == pid ? "true" : "false") + ",\"decorated\":" + (decorated ? "true" : "false")
                    + ",\"frontTitle\":\"" + Title(f).Replace("\\", "").Replace("\"", "") + "\",\"title\":\"" + Title(w) + "\",\"width\":" + c.r + ",\"height\":" + c.b + "}");
                return 0;
            }
            case "size": {
                // The page's size: the window's own frame comes on top.
                IntPtr w = Main_(int.Parse(a[1]));
                Rect r, c; GetWindowRect(w, out r); GetClientRect(w, out c);
                MoveWindow(w, 0, 0, int.Parse(a[2]) + (r.r - r.l) - c.r, int.Parse(a[3]) + (r.b - r.t) - c.b, true);
                return 0;
            }
            case "front": return Front(int.Parse(a[1])) ? 0 : 1;
            case "key": {
                byte k = byte.Parse(a[1]);
                uint extended = k >= 0x21 && k <= 0x2E ? 1u : 0u;
                int before = Pid(GetForegroundWindow());
                DateTime pressed = DateTime.UtcNow;
                if (before != int.Parse(a[2])) {
                    // Something took the front since the last check: a failure, named. It is won back, verified, before pressing.
                    Console.WriteLine("FAIL front lost before native key 0x{0:X2}: app={1} foreground={2} {3}", k, a[2], before, Title(GetForegroundWindow()));
                    Front(int.Parse(a[2]));
                    before = Pid(GetForegroundWindow());
                }
                if (before != int.Parse(a[2])) {
                    Console.WriteLine("FAIL skipped native key 0x{0:X2}: app={1} foreground={2}", k, a[2], before);
                    return 0;
                }
                keybd_event(k, 0, extended, UIntPtr.Zero); Thread.Sleep(60); keybd_event(k, 0, extended | 2, UIntPtr.Zero);
                int after = Pid(GetForegroundWindow());
                Console.WriteLine("native key 0x{0:X2} at={1:O} app={2} foregroundBefore={3} foregroundAfter={4}", k, pressed, a[2], before, after);
                return 0;
            }
            case "watch-exit": {
                for (int i = 0; i < 300; i++) {
                    foreach (var p in Process.GetProcessesByName("run")) using (p) {
                        try {
                            if (!string.Equals(p.MainModule.FileName, a[1], StringComparison.OrdinalIgnoreCase)) continue;
                            // Keep the kernel process object alive so its exit time is still available after the wait.
                            if (p.Handle == IntPtr.Zero) continue;
                            var started = p.StartTime.ToUniversalTime();
                            if (!p.WaitForExit(30000)) break;
                            Console.WriteLine("native lunar pid={0} started={1:O} exited={2:O} code={3}", p.Id, started, p.ExitTime.ToUniversalTime(), p.ExitCode);
                            return 0;
                        } catch (System.ComponentModel.Win32Exception) { }
                        catch (InvalidOperationException) { }
                        // A process only just created has no module yet: looked at again.
                        catch (NullReferenceException) { }
                    }
                    Thread.Sleep(200);
                }
                Console.WriteLine("could not observe native lunar exit");
                return 1;
            }
            case "watch-wsl": {
                // The hosted image opens its WSL prompt at any time during the job, behind Oort; it takes the front when
                // Oort leaves full screen or a game exits. Closed whenever it appears, until the proof (a[1]) ends.
                Process proof = Process.GetProcessById(int.Parse(a[1]));
                while (!proof.WaitForExit(500)) {
                    var prompts = new List<IntPtr>();
                    EnumWindows((w, unused) => { if (IsWindowVisible(w)) prompts.Add(w); return true; }, IntPtr.Zero);
                    foreach (IntPtr w in prompts) {
                        try {
                            using (var p = Process.GetProcessById(Pid(w))) {
                                if (!RunnerWslPrompt(p, w)) continue;
                                bool front = GetForegroundWindow() == w;
                                // Ask it to close, as the player would; end it only if it stays.
                                PostMessageW(w, 0x10, IntPtr.Zero, IntPtr.Zero);
                                if (!p.WaitForExit(2000)) { p.Kill(); p.WaitForExit(2000); }
                                Console.WriteLine("Closed the runner's WSL prompt (pid {0}) at {1:O}{2}", p.Id, DateTime.UtcNow, front ? ", it had the front" : "");
                            }
                        } catch (ArgumentException) { } catch (InvalidOperationException) { } catch (System.ComponentModel.Win32Exception) { }
                    }
                }
                return 0;
            }
            case "count": {
                // Programs run from a folder.
                int n = 0;
                foreach (var p in Process.GetProcesses()) try { if (p.MainModule.FileName.StartsWith(a[1], StringComparison.OrdinalIgnoreCase)) n++; } catch { }
                Console.WriteLine(n);
                return 0;
            }
        }
        return 2;
    }
}
