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
for file in NOTICE LICENSE.txt licenses/Swift-LICENSE.txt licenses/ICU-LICENSE.txt licenses/THIRD-PARTY-RUST.txt; do test -f "/usr/lib/Oort NX/$file"; check $? "$file is there"; done
test -s /usr/bin/OortNX_OortLibrary.resources/Localizable.xcstrings; check $? 'the sidecar has the SwiftPM catalogue'
env -i PATH=/usr/bin:/bin HOME="$run" $core --data "$run/core" --system linux <<< '{"id":1,"method":"hello"}' |
  python3 -c 'import json, sys; result = json.load(sys.stdin)["result"]; assert result["system"] == "linux" and result["version"] == sys.argv[1], result' "$candidate"
check $? "the installed core answers with package version $candidate"

# A library, as the app itself writes it.
setup() { printf '%s\n' "{\"id\":1,\"method\":\"folders.add\",\"params\":{\"path\":\"$run/games\"}}" '{"id":2,"method":"settings.set","params":{"id":"librarySort","value":"name"}}' '{"id":3,"method":"settings.save"}' '{"id":4,"method":"guide","params":{"seen":true}}' | $core --data "$1" --system linux > /dev/null; }
export DISPLAY=:77
Xvfb :77 -screen 0 1440x900x24 > /dev/null 2>&1 & xvfb=$!
sleep 2; openbox > /dev/null 2>&1 & sleep 1
shot() { import -window root "$out/$1.png"; colors=$(identify -format %k "$out/$1.png"); [ "$colors" -gt 200 ]; check $? "$1: $colors colours on screen"; }
keys() { for k in "$@"; do xdotool key "$k"; sleep 0.4; done; sleep 0.8; }

# The lightest point at the top, in percent, where the home has its tabs. The clock and the controller are outside.
top() { import -window root png:- | convert png:- -gravity North -crop 700x70+0+25 +repage -format '%[fx:round(100*maxima)]' info:-; }
# The first hint, where the page draws it (app.css): in from the left, up from the bottom, by the canvas unit.
back() { local WIDTH HEIGHT; eval "$(xdotool getwindowgeometry --shell "$1" | grep -E '^(WIDTH|HEIGHT)=')"; xdotool mousemove --window "$1" $(python3 -c "u=min($WIDTH/1920,$HEIGHT/1080); print(round(82*u+60), round($HEIGHT-28*u-11))") click 1; sleep 1.2; }

# Up to 0.6.2 the app's folder was named after the previous identifier: the first start of this version copies it
# into ~/.local/share/app.oortnx.desktop and leaves it as it was.
moved() {
  local home="$run/home-moved" window=""
  local before="$home/.local/share/io.github.sofianbll.oort-nx.desktop" after="$home/.local/share/app.oortnx.desktop"
  setup "$before"
  local digests; digests=$(cd "$before" && find . -type f ! -name oort.lock -print0 | sort -z | xargs -0 sha256sum)
  env -i PATH=/usr/bin:/bin HOME="$home" DISPLAY=$DISPLAY OORT_LANGUAGE=fr dbus-run-session -- $app > "$out/moved.txt" 2>&1 & local pid=$!
  for _ in $(seq 60); do window=$(xdotool search --onlyvisible --name '^Oort NX$' 2>/dev/null | head -1); [ -n "$window" ] && break; sleep 0.5; done
  [ -n "$window" ]; check $? "moved: the window opens"
  sleep 3; xdotool windowclose "$window" 2>/dev/null; sleep 3
  kill $pid 2>/dev/null; wait $pid 2>/dev/null; pkill -x oort-desktop 2>/dev/null; sleep 1
  (cd "$before" && printf '%s\n' "$digests" | sha256sum -c --quiet); check $? "moved: the previous folder is left as it was"
  python3 - "$before" "$after" "$home" <<'PY'
import json, subprocess, sys
def read(folder):
    asks = ['{"id":1,"method":"folders"}', '{"id":2,"method":"library","params":{"tab":"All games"}}', '{"id":3,"method":"hello"}']
    out = subprocess.run(["/usr/bin/oort-core", "--data", folder, "--system", "linux", "--home", sys.argv[3]],
                         input="\n".join(asks) + "\n", capture_output=True, text=True, check=True).stdout.splitlines()
    folders, library, hello = (json.loads(line)["result"] for line in out[:3])
    return folders["folders"], sorted(g["id"] for g in library["games"]), hello["guide"]
before, after = read(sys.argv[1]), read(sys.argv[2])
assert before == after and before[1], (before, after)
PY
  check $? "moved: the folders, games and first steps are read from app.oortnx.desktop"
}
moved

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
  # The shelf by name starts with Add game.
  local at; at=$(python3 - "$data" "$run" <<'PY'
import json, subprocess, sys
r = subprocess.run(["/usr/bin/oort-core", "--data", sys.argv[1], "--system", "linux"], input='{"id":1,"method":"library","params":{"tab":"All games","sort":"name"}}\n', capture_output=True, text=True)
print([g["name"] for g in json.loads(r.stdout)["result"]["games"]].index("Coast Runner") + 1)
PY
)
  keys Home; for _ in $(seq "$at"); do xdotool key Right; sleep 0.1; done; sleep 0.8; shot "$name-game"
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
chmod +x "$image"; try appimage "$image"
sudo apt-get remove -y oort-nx > /dev/null; test ! -e $app; check $? "the .deb is removed"
test -f "$run/data-deb/library.json"; check $? "the player's library is left"
kill $xvfb
echo "$failures failures"; [ $failures = 0 ]
