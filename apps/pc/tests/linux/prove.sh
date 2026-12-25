#!/bin/bash
# Proves the Linux packages on a machine without Swift: the .deb installed and the AppImage as it is, each opened on a
# virtual screen, driven by real keys, with invented games. usage: prove.sh <deb> <AppImage> <out> [previous.deb ...]
set -uo pipefail
deb=$(realpath "$1"); image=$(realpath "$2"); mkdir -p "$3"; out=$(realpath "$3")
candidate=$(dpkg-deb -f "$deb" Version) || exit 1
here=$(cd "$(dirname "$0")" && pwd); run=$(mktemp -d); failures=0
check() { if [ "$1" = 0 ]; then echo "ok $2"; else echo "FAIL $2"; failures=$((failures + 1)); fi; }

command -v swift cargo rustc | grep -v "$HOME/.cargo" || true
python3 "$here/../../scripts/fixtures.py" "$run" --steam || exit 1
for previous in "${@:4}"; do
  upgrade=$(mktemp -d "$run/upgrade-XXXXXX") || exit 1
  python3 "$here/../../scripts/fixtures.py" "$upgrade" --steam || exit 1
  sudo apt-get install --allow-downgrades -y "$(realpath "$previous")" || exit 1
  version=$(dpkg-query -W -f='${Version}' oort-nx) || exit 1
  python3 "$here/../upgrade.py" before /usr/bin/oort-core "$upgrade" "$version" || exit 1
  sudo apt-get install --reinstall -y "$deb" || exit 1
  python3 "$here/../upgrade.py" after /usr/bin/oort-core "$upgrade" "$candidate"
  check $? "$version folders, game IDs, favorite, play time and theme kept"
done
sudo apt-get install -y "$deb"; check $? "the .deb installs with its dependencies"
dpkg -L oort-nx | grep -v '/hicolor/'
core=/usr/bin/oort-core; app=/usr/bin/oort-desktop
ldd $core; ! ldd $core | grep -qi 'swift\|not found'; check $? "the core needs no Swift library"
! ldd $app | grep -q 'not found'; check $? "the window finds its libraries"
for file in NOTICE LICENSE.txt licenses/Swift-LICENSE.txt licenses/ICU-LICENSE.txt licenses/NotoSansSC-OFL.txt licenses/THIRD-PARTY-RUST.txt; do test -f "/usr/lib/Oort NX/$file"; check $? "$file is there"; done
test -s /usr/bin/OortNX_OortLibrary.resources/Localizable.xcstrings; check $? 'the sidecar has the SwiftPM catalogue'
env -i PATH=/usr/bin:/bin HOME="$run" $core --data "$run/core" --system linux <<< '{"id":1,"method":"hello"}' |
  python3 -c 'import json, sys; result = json.load(sys.stdin)["result"]; assert result["system"] == "linux" and result["version"] == sys.argv[1], result' "$candidate"
check $? "the installed core answers with package version $candidate"

# A library, as the app itself writes it.
setup() { printf '%s\n' "{\"id\":1,\"method\":\"folders.add\",\"params\":{\"path\":\"$run/games\"}}" '{"id":2,"method":"settings.set","params":{"id":"librarySort","value":"name"}}' '{"id":3,"method":"settings.set","params":{"id":"interfaceSounds","value":false}}' '{"id":4,"method":"settings.save"}' '{"id":5,"method":"guide","params":{"seen":true}}' | $core --data "$1" --system linux > /dev/null; }
export DISPLAY=:77
Xvfb :77 -screen 0 1440x900x24 > /dev/null 2>&1 & xvfb=$!
sleep 2; openbox > /dev/null 2>&1 & sleep 1
shot() { import -window root "$out/$1.png"; colors=$(identify -format %k "$out/$1.png"); [ "$colors" -gt 200 ]; check $? "$1: $colors colours on screen"; }
keys() { for k in "$@"; do xdotool key "$k"; sleep 0.4; done; sleep 0.8; }
read_shot() {
  local image=$1; shift
  local text seen phrase missing=
  # One thread: the app draws in software and already holds every core.
  local -x OMP_THREAD_LIMIT=1
  text=$(convert "$image" -resize 160% png:- | tesseract stdin stdout -l fra --psm 11) || return
  # A sentence the page wraps is read on two lines: it is looked for with the line breaks taken as spaces.
  seen=$(tr -s '[:space:]' ' ' <<<"$text")
  for phrase do grep -Fqi "$phrase" <<<"$seen" || missing=1; done
  if [ -n "$missing" ]; then
    # Tesseract loses the word on a selected button, dark on a dotted light fill. This pass cuts to black and white, then
    # turns white the black that reaches the edge, so the dark text enclosed by a light button stands out.
    text+=$'\n'$(convert "$image" -colorspace Gray -resize 160% -threshold 55% -bordercolor black -border 1 \
      -fill white -floodfill +0+0 black -shave 1x1 png:- | tesseract stdin stdout -l fra --psm 11) || return
    seen=$(tr -s '[:space:]' ' ' <<<"$text")
  fi
  printf '%s\n' "$text" >"${image%.png}.ocr.txt"
  for phrase do
    grep -Fqi "$phrase" <<<"$seen" || return 1
  done
}

# On a busy machine one read takes as long as the whole wait, so reading never paces the captures: one a second for ten
# seconds, read afterwards. The newest, the middle and an early one are read: a card that stays eight seconds is in one.
wait_shot() {
  local image="$out/$1.png" frames="$run/$1-frame" deadline=$((SECONDS + 10)) n=0 i; shift
  while [ "$SECONDS" -lt "$deadline" ]; do
    sleep 1; n=$((n + 1))
    import -window root "$frames-$n.png" || return 1
  done
  for i in "$n" $(((n + 1) / 2)) $(((n + 3) / 4)); do
    read_shot "$frames-$i.png" "$@" && cp "$frames-$i.png" "$image" && cp "$frames-$i.ocr.txt" "${image%.png}.ocr.txt" && return 0
  done
  cp "$frames-$n.png" "$image"; cp "$frames-$n.ocr.txt" "${image%.png}.ocr.txt"
  echo "$image: did not show $*"
  return 1
}

# The shelf by name starts with Add game.
choose_game() {
  local at
  at=$(python3 - "$1" "$2" <<'PY'
import json, subprocess, sys
r = subprocess.run(["/usr/bin/oort-core", "--data", sys.argv[1], "--system", "linux"],
                   input='{"id":1,"method":"library","params":{"tab":"All games","sort":"name"}}\n',
                   capture_output=True, text=True, check=True)
print([g["name"] for g in json.loads(r.stdout)["result"]["games"]].index(sys.argv[2]) + 1)
PY
  ) || return
  keys Home
  for _ in $(seq "$at"); do xdotool key Right; sleep 0.1; done
  sleep 0.8
}

# The lightest point at the top, in percent, where the home has its tabs. The clock and the controller are outside.
top() { import -window root png:- | convert png:- -gravity North -crop 700x70+0+25 +repage -format '%[fx:round(100*maxima)]' info:-; }
# The first hint, where the page draws it (app.css): in from the left, up from the bottom, by the canvas unit.
back() { local WIDTH HEIGHT; eval "$(xdotool getwindowgeometry --shell "$1" | grep -E '^(WIDTH|HEIGHT)=')"; xdotool mousemove --window "$1" $(python3 -c "u=min($WIDTH/1920,$HEIGHT/1080); print(round(82*u+60), round($HEIGHT-28*u-11))") click 1; sleep 1.2; }

# A player with play time must get the new data folder too, without changing the previous library.
moved() {
  local name=$1 binary=$2
  env -i PATH=/usr/bin:/bin HOME="$run" DISPLAY="$DISPLAY" OORT_LANGUAGE=fr APPIMAGE_EXTRACT_AND_RUN=1 dbus-run-session -- \
    python3 - "$run" "$out/moved-$name.txt" "$name" "$binary" <<'PY'
from contextlib import contextmanager
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
from tempfile import TemporaryDirectory

run, log, name, binary = sys.argv[1:]
with TemporaryDirectory(dir=run) as temporary:
    home = Path(temporary)
    env = dict(os.environ, HOME=temporary, TMPDIR=temporary)
    previous = home / ".local/share/io.github.sofianbll.oort-nx.desktop"
    current = home / ".local/share/app.oortnx.desktop"

    def ask(folder, *requests):
        lines = [json.dumps({"id": i, "method": method, "params": params})
                 for i, (method, params) in enumerate(requests)]
        out = subprocess.run(["/usr/bin/oort-core", "--data", str(folder), "--system", "linux", "--home", temporary],
                             input="\n".join(lines) + "\n", capture_output=True, text=True, check=True, env=env, timeout=30)
        replies = [json.loads(line) for line in out.stdout.splitlines()]
        assert [reply["id"] for reply in replies] == list(range(len(lines))), replies
        return [reply["result"] for reply in replies]

    _, library = ask(previous, ("folders.add", {"path": run + "/games"}), ("library", {"tab": "All games"}))
    game = next(game for game in library["games"] if game["name"] == "Coast Runner")
    _, profiles, *_ = ask(previous, ("game.favorite", {"id": game["id"], "on": True}), ("profiles", {}),
                          ("settings.set", {"id": "colorThemeID", "value": "nord"}),
                          ("settings.set", {"id": "interfaceSounds", "value": False}),
                          ("settings.save", {}), ("guide", {"seen": True}))
    (previous / "sessions.json").write_text(json.dumps([{
        "id": "B245C9C1-F826-4FB3-9A2E-D14640EFF978", "gameID": game["id"], "titleID": "fixture",
        "profileID": profiles["active"], "startedAt": "2025-01-01T12:00:00Z",
        "endedAt": "2025-01-01T12:02:00Z", "lastHeartbeatAt": "2025-01-01T12:02:00Z",
    }]), encoding="utf-8")

    def snapshot(folder):
        folders, library, hello = ask(folder, ("folders", {}), ("library", {"tab": "All games"}), ("hello", {}))
        games = sorted((g["id"], g["favorite"], g["seconds"]) for g in library["games"])
        return folders["folders"], games, hello["view"]["palette"], hello["guide"]

    old = snapshot(previous)
    assert (game["id"], True, 120) in old[1] and old[2] == "nord", old
    old_files = {p: p.read_bytes() for p in previous.rglob("*") if p.is_file()}

    @contextmanager
    def open_host(output, where, data=None):
        variables = dict(env, HOME=str(where))
        if data is not None:
            variables["OORT_DATA"] = str(data)
        with subprocess.Popen([binary], env=variables, stdout=output, stderr=subprocess.STDOUT, start_new_session=True) as host:
            try:
                command = ["xdotool", "search", "--sync", "--onlyvisible", "--limit", "1"]
                if name == "deb":
                    command.extend(["--all", "--pid", str(host.pid)])
                window = subprocess.check_output(command + ["--name", "^Oort NX$"], text=True, timeout=45).strip()
                try:
                    yield host
                finally:
                    subprocess.run(["xdotool", "windowunmap", "--sync", window], check=True, timeout=10)
            finally:
                try:
                    os.killpg(host.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass

    def cores(host):
        children = subprocess.run(["ps", "-o", "comm=", "--ppid", str(host.pid)], capture_output=True, text=True)
        return children.stdout.split().count("oort-core")

    # A second Oort must not start another catalog writer while the player's first window has it open.
    def second_instance_refuses_same_library(output, first):
        assert cores(first) == 1, "the first host owns a companion"
        other = home / "second"
        other.mkdir()
        held = {p: p.read_bytes() for p in current.glob("*.json")}
        with open_host(output, other, current) as second:
            assert cores(second) == 0, "the second host started another companion"
        assert {p: p.read_bytes() for p in current.glob("*.json")} == held

    with open(log, "w", encoding="utf-8") as output:
        with open_host(output, home) as host:
            assert current.is_dir(), "the host did not move to app.oortnx.desktop"
            if name == "deb":
                second_instance_refuses_same_library(output, host)
        if name == "deb":
            with open_host(output, home / "second", current) as retry:
                assert cores(retry) == 1, "the next start can open the same library"
            print("ok a competing host never starts a companion and can open after the lock is free")

    new = snapshot(current)
    assert new == old, (old, new)
    assert {p: p.read_bytes() for p in previous.rglob("*") if p.is_file()} == old_files
PY
  check $? "$name moved: the games, favorite, play time, theme and first steps survive the identifier change"
}
moved deb "$app"
chmod +x "$image"
moved appimage "$image"

prove_refusal() {
  local name=$1 data=$2
  if ! choose_game "$data" 'Zero Launch'; then
    check 1 "$name: the launch-refusal fixture is on the shelf"
    return
  fi
  cp "$data/sessions.json" "$run/$name-before-refusal.json"
  xdotool key Return
  if wait_shot "$name-refusal-open" 'Zero Launch' 'Vérifie ses autorisations' Fermer; then
    check 0 "$name: the launch refusal appears before testing shelf shortcuts"
    keys Home x
    shot "$name-refused"
    read_shot "$out/$name-refused.png" 'Zero Launch' 'Vérifie ses autorisations' Fermer
    check $? "$name: the alert stays open after shelf shortcuts"
    keys Return x
    wait_shot "$name-refused-back" 'Zero Launch' 'Installé dans'
    check $? "$name: closing the alert lets Details open for the same game"
    keys Escape
  else
    check 1 "$name: the launch refusal appears before testing shelf shortcuts"
  fi
  cmp -s "$run/$name-before-refusal.json" "$data/sessions.json"
  check $? "$name: the refusal leaves session history byte for byte unchanged"
}

prove_preparation() {
  local name=$1 data=$2 built="$run/games/TidalWorks/recompdata/built.pak"
  local deadline frame=0 image found=1
  if ! choose_game "$data" 'Tidal Works' || [ -e "$built" ]; then
    check 1 "$name: the preparation fixture is on the shelf and not built yet"
    return
  fi
  # Details opens at the top; Ctrl+Return invokes its primary action directly.
  xdotool key x
  if ! wait_shot "$name-setup" 'Tidal Works' 'Installé dans' 'Préparer'; then
    check 1 "$name: the Tidal Works detail offers preparation"
    return
  fi
  check 0 "$name: the Tidal Works detail offers preparation"
  xdotool key ctrl+Return
  deadline=$((SECONDS + 10))
  # Save frames while the fixture is building. Read them only after capturing the completion card.
  while [ ! -s "$built" ] && [ "$SECONDS" -lt "$deadline" ]; do
    frame=$((frame + 1))
    import -window root "$run/$name-preparing-$frame.png" || break
    sleep 0.1
  done
  if [ ! -s "$built" ]; then
    check 1 "$name: the preparation action builds its output"
    return
  fi
  check 0 "$name: the preparation action builds its output"
  wait_shot "$name-prepared" 'Tidal Works' 'Prêt à jouer'
  check $? "$name: the preparation completion card is visible"
  # Newest first, where the progress is drawn; a minute at most, so that a failure cannot hold the job.
  deadline=$((SECONDS + 60))
  while [ "$frame" -gt 0 ] && [ "$SECONDS" -lt "$deadline" ]; do
    image="$run/$name-preparing-$frame.png"; frame=$((frame - 1))
    [ -s "$image" ] || continue
    if read_shot "$image" 'Unpacking part'; then
      cp "$image" "$out/$name-preparing.png" &&
        cp "${image%.png}.ocr.txt" "$out/$name-preparing.ocr.txt"
      found=$?
      break
    fi
  done
  check "$found" "$name: a preparation stage is visible"
}

# The library while a game runs, then the game's own window, under X11: minimized, covered, gone; never another program's.
resume() {
  local data="$run/data-resume" pid window="" game="" other active
  setup "$data"
  # xev gives a plain window; as games do, it says which process it belongs to. The game outlives its window.
  cat > "$run/games/Stubborn/run" <<'SH'
#!/bin/sh
xev -name 'Invented game' -geometry 700x420+80+80 > /dev/null 2>&1 & window=$!
id=; while [ -z "$id" ]; do sleep 0.2; id=$(xdotool search --name '^Invented game$' | head -1); done
xprop -id "$id" -f _NET_WM_PID 32c -set _NET_WM_PID "$window"
wait "$window"; sleep 600
SH
  env -i PATH=/usr/bin:/bin HOME="$run/home-resume" DISPLAY=$DISPLAY OORT_DATA="$data" OORT_LANGUAGE=fr dbus-run-session -- "$app" > "$out/resume.txt" 2>&1 & pid=$!
  for _ in $(seq 60); do window=$(xdotool search --onlyvisible --name '^Oort NX$' 2>/dev/null | head -1); [ -n "$window" ] && break; sleep 0.5; done
  [ -n "$window" ]; check $? "resume: the window opens"; [ -z "$window" ] && return
  xdotool windowsize "$window" 1440 900 windowfocus "$window"; sleep 5
  # A larger window of another program: Resume must leave it alone.
  xev -name 'Another program' -geometry 1300x800+20+20 > /dev/null 2>&1 & other=$!
  sleep 1; xdotool windowactivate --sync "$window"
  in_front() { for _ in $(seq 20); do active=$(xdotool getactivewindow getwindowname 2>/dev/null); [ "$active" = "$1" ] && return 0; sleep 0.3; done; echo "in front: $active"; return 1; }
  state() { xprop -id "$1" WM_STATE | grep -q "$2"; }
  if ! choose_game "$data" 'Endless Garden'; then check 1 "resume: the game is on the shelf"; return; fi
  xdotool key Return
  for _ in $(seq 40); do game=$(xdotool search --name '^Invented game$' 2>/dev/null | head -1); [ -n "$game" ] && break; sleep 0.3; done
  [ -n "$game" ]; check $? "resume: the game opens its window"
  sleep 3; state "$window" Iconic; check $? "resume: Oort steps aside"
  xdotool windowactivate --sync "$window"; in_front 'Oort NX'; check $? "resume: the player goes back to Oort"
  keys Escape
  wait_shot resume-library 'Endless Garden' 'Reprendre' 'Fermer le jeu'; check $? "resume: the library offers Resume and Close Game"
  xdotool windowminimize "$game"; sleep 1; state "$game" Iconic; check $? "resume: the game is minimized"
  xdotool windowfocus "$window"; keys Return
  in_front 'Invented game'; check $? "resume: the minimized game comes in front"
  state "$game" Normal; check $? "resume: it is no longer minimized"
  shot resume-game
  xdotool windowactivate --sync "$window"; keys Return
  in_front 'Invented game'; check $? "resume: the game Oort covered comes in front"
  state "$window" Normal; check $? "resume: Oort stays open behind it"
  # Its window closes, the program goes on: Oort steps aside.
  xdotool windowactivate --sync "$window"; pkill -f "xev -name Invented game"; sleep 1; xdotool windowfocus "$window"; keys Return
  sleep 1; state "$window" Iconic; check $? "resume: a game without a window, Oort steps aside"
  xdotool windowactivate --sync "$window"; sleep 1; keys Right Return; shot resume-question; keys Right Return; sleep 3
  ! pgrep -f "$run/games/Stubborn/run" > /dev/null; check $? "resume: Close Game ends it"
  in_front 'Oort NX'; check $? "resume: Oort is in front"; shot resume-back
  kill "$other"; xdotool windowclose "$window" 2>/dev/null; sleep 3; kill $pid 2>/dev/null; wait $pid 2>/dev/null; pkill -x oort-desktop 2>/dev/null; sleep 1
}
try() { # name, program
  local name=$1; shift
  local data="$run/data-$name"; setup "$data"
  env -i PATH=/usr/bin:/bin HOME="$run/home-$name" DISPLAY=$DISPLAY OORT_DATA="$data" OORT_LANGUAGE=fr APPIMAGE_EXTRACT_AND_RUN=1 dbus-run-session -- "$@" > "$out/$name.txt" 2>&1 & local pid=$!
  local window=""
  for _ in $(seq 60); do window=$(xdotool search --onlyvisible --name '^Oort NX$' 2>/dev/null | head -1); [ -n "$window" ] && break; sleep 0.5; done
  [ -n "$window" ]; check $? "$name: the window opens"
  [ -z "$window" ] && { cat "$out/$name.txt"; return; }
  xdotool windowsize "$window" 1440 900 windowfocus "$window"; sleep 5
  shot "$name-home"
  keys Home Return
  shot "$name-add"
  check "$([ "$(top)" -lt 40 ]; echo $?)" "$name: Add game is open"
  keys Escape
  check "$([ "$(top)" -gt 80 ]; echo $?)" "$name: Back from Add game returns to the library"
  keys ctrl+comma; shot "$name-settings"; keys Escape
  keys h; shot "$name-menu"; keys Escape
  # Back with the mouse: from a row to the list, then out. The tabs of the home are white at the top, Settings' page is dark.
  keys ctrl+comma Right; check "$([ "$(top)" -lt 40 ]; echo $?)" "$name: Settings are open"
  back "$window"; check "$([ "$(top)" -lt 40 ]; echo $?)" "$name: Back, with the mouse, goes to the list"
  back "$window"; shot "$name-mouse-back"; check "$([ "$(top)" -gt 80 ]; echo $?)" "$name: Back again leaves Settings"
  if choose_game "$data" 'Coast Runner'; then
    shot "$name-game"
    keys x; shot "$name-page"; keys Escape
    xdotool key Return; sleep 1; shot "$name-launch"; sleep 8
    xdotool search --onlyvisible --name '^Oort NX$' > /dev/null; check $? "$name: the window is back after the game"
    xprop -id "$(xdotool search --name '^Oort NX$' | head -1)" WM_STATE | grep -q Normal; check $? "$name: it is not minimized"
    echo "in front: $(xdotool getactivewindow getwindowname 2>/dev/null)"
    shot "$name-back"
    python3 - "$data" <<'PY'
import datetime, json, sys
s = json.load(open(sys.argv[1] + "/sessions.json"))
at = lambda k: datetime.datetime.fromisoformat(s[-1][k].replace("Z", "+00:00"))
length = (at("endedAt") - at("startedAt")).total_seconds()
print("session", length, "s")
assert 3 <= length <= 8, "the session lasts as long as the game its launcher started"
PY
    check $? "$name: a game is followed and its time kept"
  else
    check 1 "$name: the play fixture is on the shelf"
  fi
  prove_refusal "$name" "$data"
  # One preparation only: both packages share the fixture's generated game files.
  if [ "$name" = deb ]; then
    prove_preparation "$name" "$data"
  fi
  xdotool windowclose "$window" 2>/dev/null; sleep 3
  kill $pid 2>/dev/null; wait $pid 2>/dev/null; pkill -x oort-desktop 2>/dev/null; sleep 1
  ! pgrep -x oort-core > /dev/null; check $? "$name: nothing is left running"
  ! grep -q 'GStreamer element .* not found' "$out/$name.txt"; check $? "$name: what plays the sounds is there"
  grep -v '^$' "$out/$name.txt" | tail -15
}
# The first steps, with an invented Steam where a Linux one is, its link opened by the desktop as any other.
first() {
  local data="$run/data-first" home="$run/home-first" pid window="" at
  mkdir -p "$home/.local/share/applications" "$home/.config"; ln -sfn "$run/Steam" "$home/.local/share/Steam"
  printf '[Desktop Entry]\nType=Application\nName=Invented Steam\nExec=%s %%u\nMimeType=x-scheme-handler/steam;\n' "$run/steam.sh" > "$home/.local/share/applications/invented-steam.desktop"
  printf '[Default Applications]\nx-scheme-handler/steam=invented-steam.desktop\n' > "$home/.config/mimeapps.list"
  env -i PATH=/usr/bin:/bin HOME="$home" DISPLAY=$DISPLAY OORT_DATA="$data" OORT_LANGUAGE=fr dbus-run-session -- $app > "$out/first.txt" 2>&1 & pid=$!
  for _ in $(seq 60); do window=$(xdotool search --onlyvisible --name '^Oort NX$' 2>/dev/null | head -1); [ -n "$window" ] && break; sleep 0.5; done
  [ -n "$window" ]; check $? "first: the window opens"; [ -z "$window" ] && return
  xdotool windowsize "$window" 1440 900 windowfocus "$window"; sleep 5; shot first-1-welcome
  keys Return; shot first-2-controller; keys Return; sleep 2; shot first-3-games; keys Return; shot first-4-online; keys Return; shot first-5-done; keys Return; sleep 1; shot first-6-library
  python3 -c "import json,sys; c=json.load(open(sys.argv[1]+'/choices.json')); print(c); assert c['steam'] is True and c['online'] is False and c['guideDone'] is True" "$data"; check $? "first: the steps are kept: Steam on, nothing online"
  at=$(python3 - "$data" "$home" <<'PY'
import json, subprocess, sys
r = subprocess.run(["/usr/bin/oort-core", "--data", sys.argv[1], "--system", "linux", "--home", sys.argv[2]], input='{"id":1,"method":"library","params":{"tab":"All games"}}\n', capture_output=True, text=True)
names = [g["name"] for g in json.loads(r.stdout)["result"]["games"]]
print(names, file=sys.stderr); print(names.index("Quiet Harbour") + 1)
PY
)
  keys Home; for _ in $(seq "$at"); do xdotool key Right; sleep 0.1; done; sleep 0.8; shot first-7-steam-game
  xdotool key Return; sleep 1.2; shot first-8-waiting
  # A game this short may be one that Steam starts again: Oort waits 25 seconds before it calls it over.
  sleep 38
  python3 - "$data" <<'PY'
import datetime, json, sys
s = json.load(open(sys.argv[1] + "/sessions.json"))
at = lambda k: datetime.datetime.fromisoformat(s[-1][k].replace("Z", "+00:00"))
length = (at("endedAt") - at("startedAt")).total_seconds()
print("session", length, "s")
assert len(s) == 1 and 3 <= length <= 9, "the session lasts as long as the game Steam started"
PY
  check $? "first: a game started through Steam is followed"
  xdotool search --onlyvisible --name '^Oort NX$' > /dev/null; check $? "first: the window is back"; shot first-9-back
  xdotool windowclose "$window" 2>/dev/null; sleep 3; kill $pid 2>/dev/null; wait $pid 2>/dev/null; pkill -x oort-desktop 2>/dev/null; sleep 1
}
first

# The same French screen sequence, in the installed WebKitGTK rather than in Chromium.
sudo apt-get install -y --no-install-recommends tesseract-ocr tesseract-ocr-fra || exit 1
tesseract --list-langs | grep -Fxq fra || exit 1
integrations() (
  set -e
  palette=$1; prefix="integrations-$palette-"; fixture="$run/$prefix"; pid=""
  trap 'if [ -n "$pid" ]; then kill -- "-$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi' EXIT
  capture() {
    local label=$1; shift
    local image="$out/$prefix$label.png" text mode=11
    local args=(-resize 160%)
    import -window "$window" "$image"
    [ "$(identify -format %k "$image")" -gt 200 ]
    # The sparse-page pass can omit text in a focused button; isolate the Settings label and invert the dialog.
    case "$label" in
      settings) mode=7; args=(-crop 250x30+392+162 +repage -colorspace Gray -resize 300% -threshold 55% -negate) ;;
      question) args+=(-negate) ;;
    esac
    text=$(convert "$image" "${args[@]}" png:- | tesseract stdin stdout -l fra --psm "$mode")
    printf '%s\n' "$text" >"$out/$prefix$label.ocr.txt"
    for phrase do
      if ! grep -Fqi "$phrase" <<<"$text"; then echo "$label: missing '$phrase'"; return 1; fi
    done
  }
  start() {
    local kind=$1
    env -i PATH=/usr/bin:/bin HOME="$fixture-$kind-home" DISPLAY=$DISPLAY OORT_DATA="$fixture-$kind-data" \
      OORT_LANGUAGE=fr OORT_ONLINE=http://127.0.0.1:9 setsid dbus-run-session -- "$app" >"$out/$prefix$kind.txt" 2>&1 &
    pid=$!; window=""
    for _ in $(seq 60); do
      window=$(xdotool search --onlyvisible --name '^Oort NX$' 2>/dev/null | head -1) || true
      [ -z "$window" ] || break
      sleep 0.5
    done
    [ -n "$window" ]; xdotool windowfocus "$window"; sleep 3
    keys F11 ctrl+comma Down Down Down Down Down Down Down Right
    xdotool mousemove --window "$window" 1 1
  }
  stop() {
    xdotool windowclose "$window" 2>/dev/null || true
    for _ in $(seq 30); do if ! kill -0 "$pid" 2>/dev/null; then break; fi; sleep 0.2; done
    ! kill -0 "$pid" 2>/dev/null
    wait "$pid"; pid=""
  }
  tool="$here/../integration_screens_fixture.py"
  python3 "$tool" "$fixture-present-data" --palette "$palette" --steam "$fixture-present-home/.local/share/Steam"
  start present
  capture settings 'Toutes les intégrations'; keys Return; capture list Sources Services
  keys Return; capture steam '3 jeux' 'Ouvrir les jeux Steam'
  keys Escape x Return; capture steam-off 'Vérifier' 'Désactivé'
  keys Escape x Down Return; capture programs 'Ouvrir les programmes' Continuer
  keys Escape Down Return; capture online-off 'Informations en ligne' 'ne quitte'
  keys Return; capture online-on '2 jeux connus' 'Supprimer ce qui'
  keys Down Return; capture question Annuler 'Tes images restent'
  keys Escape Escape x Escape Escape Escape
  keys ctrl+k Right Return Return; capture activity Sources Services
  stop
  mkdir -p "$fixture-absent-home"
  python3 "$tool" "$fixture-absent-data" --palette "$palette"
  start absent; keys Return Return; capture steam-missing Introuvable; stop
  python3 "$tool" "$out" --stamp 'Linux / installed WebKitGTK / prove.sh' --prefix "$prefix"
)
for palette in oort catppuccin-latte; do
  integrations "$palette"; check $? "$palette Integrations screenshots in the installed .deb"
done
try deb $app
resume
try appimage "$image"

# Chinese. own: no font of the machine has a Chinese character, so what is read on the screen is drawn by the font Oort
# carries. system: a Chinese font is there, the window opens its file, and Chrome never reads Oort's.
sudo apt-get install -y --no-install-recommends fontconfig fonts-wqy-microhei tesseract-ocr-chi-sim || exit 1
dpkg-deb -f "$deb" Recommends | grep -q 'fonts-wqy-microhei'; check $? "the .deb recommends a whole Chinese font"
(cd "$run" && "$image" --appimage-extract 'usr/lib/Oort NX/*' > /dev/null)
cmp "$run/squashfs-root/usr/lib/Oort NX/licenses/NotoSansSC-OFL.txt" "$here/../../ui/NotoSansSC-OFL.txt"; check $? "the AppImage has the licence of the Chinese font"
for notice in "/usr/lib/Oort NX/NOTICE" "$run/squashfs-root/usr/lib/Oort NX/NOTICE"; do grep -q 'Noto Sans SC' "$notice"; check $? "$notice names it"; done
cat > "$run/no-chinese.conf" <<'XML'
<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig><include>/etc/fonts/fonts.conf</include>
<selectfont><rejectfont><pattern><patelt name="charset"><charset><int>0x8BBE</int></charset></patelt></pattern></rejectfont></selectfont></fontconfig>
XML
chinese() {
  local kind=$1 data="$run/data-chinese-$1" window="" pid text word fonts=/etc/fonts/fonts.conf browser
  [ "$kind" = own ] && fonts="$run/no-chinese.conf"
  text=$(FONTCONFIG_FILE=$fonts fc-list ':charset=8bbe' file)
  if [ "$kind" = own ]; then [ -z "$text" ]; else [ -n "$text" ]; fi; check $? "chinese $kind: fonts of the machine with 设: ${text:-none}"
  setup "$data"
  env -i PATH=/usr/bin:/bin HOME="$run/home-chinese-$kind" DISPLAY=$DISPLAY FONTCONFIG_FILE=$fonts OORT_DATA="$data" OORT_LANGUAGE=zh-Hans dbus-run-session -- $app > "$out/chinese-$kind.txt" 2>&1 & pid=$!
  for _ in $(seq 60); do window=$(xdotool search --onlyvisible --name '^Oort NX$' 2>/dev/null | head -1); [ -n "$window" ] && break; sleep 0.5; done
  [ -n "$window" ]; check $? "chinese $kind: the window opens"; [ -z "$window" ] && { kill $pid; return; }
  xdotool windowsize "$window" 1440 900 windowfocus "$window"; sleep 5; keys ctrl+comma; shot "chinese-$kind-settings"
  text=$(convert "$out/chinese-$kind-settings.png" -resize 200% png:- | OMP_THREAD_LIMIT=1 tesseract stdin stdout -l chi_sim --psm 11 | tr -d ' ')
  for word in 启动时显示 以全屏启动 个人资料; do grep -Fq "$word" <<<"$text"; check $? "chinese $kind: $word is read on the screen"; done
  if [ "$kind" = system ]; then
    text=$(for web in $(pgrep -f WebKitWebProcess); do grep -ohE '/usr/[^ ]*wqy-microhei[^ ]*' "/proc/$web/maps"; done | sort -u)
    [ -n "$text" ]; check $? "chinese $kind: the window opened ${text:-no font of the system}"
  fi
  xdotool windowclose "$window" 2>/dev/null; sleep 3; kill $pid 2>/dev/null; wait $pid 2>/dev/null; pkill -x oort-desktop 2>/dev/null; sleep 1
  # The browser's own word on the font of each text: WebKitGTK has none to give.
  browser=$(command -v google-chrome || command -v chromium)
  FONTCONFIG_FILE=$fonts node "$here/../headless.mjs" $core "$browser" "$here/../chinese.js" "$out" "run=$run" "data=$run/data-chinese-page-$kind" language=fr "font=$kind" "logs=$out/chinese-$kind-page" > "$out/chinese-$kind-page.txt" 2>&1
  check $? "chinese $kind: $(grep 'drawn by' "$out/chinese-$kind-page.txt")"; grep -E '^(FAIL|ERROR|REJECTED|THROWN)' "$out/chinese-$kind-page.txt"
}
chinese own
chinese system
sudo apt-get remove -y oort-nx > /dev/null; test ! -e $app; check $? "the .deb is removed"
test -f "$run/data-deb/library.json"; check $? "the player's library is left"
kill $xvfb
echo "$failures failures"; [ $failures = 0 ]
