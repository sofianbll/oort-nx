#!/bin/bash
set -euo pipefail

if [[ ${GITHUB_ACTIONS:-} != true || ${RUNNER_ENVIRONMENT:-} != github-hosted ||
      ${GITHUB_REPOSITORY:-} != sofianbll/oort-nx || ${GITHUB_REF:-} != refs/heads/ci/essai-pont-0.6.1 ]]; then
    echo "This probe only runs on its GitHub-hosted CI branch." >&2
    exit 2
fi

work="$(mktemp -d "$RUNNER_TEMP/oort-bridge.XXXXXX")"
evidence="$RUNNER_TEMP/oort-bridge-evidence"
mkdir "$evidence"
exec > >(tee "$evidence/probe.log") 2>&1
started="$(date '+%Y-%m-%d %H:%M:%S')"
stage="runner"
mounted=
app="/Applications/Oort NX.app"
plist="$app/Contents/Info.plist"
bundle_id=io.github.sofianbll.oortnx
support="$HOME/Library/Application Support/Oort NX"
dmg="$work/Oort-NX-0.6.1.dmg"

fail() { echo "ERROR: $*" >&2; exit 1; }
step() { stage="$*"; printf '\n== %s ==\n' "$stage"; }
bounded() {
    python3 -c '
import subprocess
import sys

try:
    sys.exit(subprocess.run(sys.argv[2:], timeout=int(sys.argv[1])).returncode)
except subprocess.TimeoutExpired:
    print(f"Timed out after {sys.argv[1]} s: {sys.argv[2]}", file=sys.stderr)
    sys.exit(124)
' "$@"
}
capture() { bounded 15 /usr/sbin/screencapture -x -t png "$evidence/$1.png" && [[ -s "$evidence/$1.png" ]]; }
plist_value() { /usr/libexec/PlistBuddy -c "Print :$1" "$plist"; }
app_version() { plist_value CFBundleShortVersionString; }
language() { jq -er '.appLanguage' "$support/settings.json"; }

finish() {
    local status=$?
    trap - EXIT
    set +e
    if (( status == 0 )); then
        result="PASS: Published 0.6.1 updated itself, reopened as 0.6.2, and retained the app language."
    else
        result="FAIL at $stage (exit $status). See probe.log and the captures that were available."
    fi
    printf '%s\n' "$result" | tee "$evidence/verdict.txt" | tee -a "$GITHUB_STEP_SUMMARY"
    if [[ -n $mounted ]]; then bounded 15 /usr/bin/hdiutil detach "$mounted"; fi
    if (( status != 0 )); then
        capture 99-failure
        if [[ $(app_version 2>/dev/null) == 0.6.2 ]]; then
            echo "0.6.2 is on disk at failure; read-only bundle evidence:"
            printf 'Version: %s\nBundle ID: %s\n' "$(app_version)" "$(plist_value CFBundleIdentifier)"
            /usr/bin/xattr -l "$app"
            /usr/bin/codesign --verify --deep --strict --verbose=2 "$app"
        fi
    fi
    bounded 25 /usr/bin/log show --start "$started" --style compact --info --predicate \
        'process == "Oort NX" OR ((process == "syspolicyd" OR process == "tccd" OR process == "lsd") AND eventMessage CONTAINS[c] "oort")' \
        > "$evidence/macos.log" 2>&1
    exit "$status"
}
trap finish EXIT

sw_vers
uname -m
[[ $(uname -m) == arm64 ]] || fail "An Apple Silicon runner is required."
echo "Console user: $(stat -f %Su /dev/console) (job user: $(id -un))"
/usr/sbin/spctl --status || true
[[ ! -e $app && ! -L $app && ! -e $support ]] || fail "The runner does not have a clean Oort installation and profile."

step "0.6.1 DMG download and digest"
download_root=https://github.com/sofianbll/oort-nx/releases/download
# Published asset digest: https://api.github.com/repos/sofianbll/oort-nx/releases/tags/v0.6.1
expected_dmg=57be36e9f003a5807dac774b7872fd842bce207e5a4dfffd808695a3f3a04b46
curl -fsSL --proto '=https' --proto-redir '=https' --max-time 120 \
    "$download_root/v0.6.1/Oort-NX-0.6.1.dmg" -o "$dmg"
actual_dmg="$(shasum -a 256 "$dmg" | cut -d ' ' -f 1)"
printf 'Release DMG SHA-256: %s\nObserved DMG SHA-256: %s\n' "$expected_dmg" "$actual_dmg"
[[ $actual_dmg == "$expected_dmg" ]] || fail "Release DMG digest did not match."

step "0.6.1 copy and signature before launch"
quarantine="$(printf '0081;%x;Safari;%s' "$(date +%s)" "$(uuidgen)")"
/usr/bin/xattr -w com.apple.quarantine "$quarantine" "$dmg"
printf 'DMG quarantine: '; /usr/bin/xattr -p com.apple.quarantine "$dmg"
/usr/bin/hdiutil attach -nobrowse -readonly -mountpoint "$work/volume" "$dmg"
mounted="$work/volume"
/usr/bin/ditto "$mounted/Oort NX.app" "$app"
/usr/bin/hdiutil detach "$mounted"
mounted=
if ! /usr/bin/xattr -p com.apple.quarantine "$app"; then
    echo "ditto did not propagate the DMG quarantine; applying the simulated browser marker to the app."
    /usr/bin/xattr -w com.apple.quarantine "$quarantine" "$app"
fi
printf 'Installed app quarantine: '; /usr/bin/xattr -p com.apple.quarantine "$app"
printf 'Version: %s\nBundle ID: %s\n' "$(app_version)" "$(plist_value CFBundleIdentifier)"
[[ $(app_version) == 0.6.1 && $(plist_value CFBundleIdentifier) == "$bundle_id" ]]
/usr/bin/codesign -dv --verbose=4 "$app"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$app"
step "desktop screenshot before launch"
capture 01-installed || echo "Screen capture unavailable before launch."

step "0.6.1 first-open approval substitute on the disposable runner"
# The first-open rejection is captured in Actions run 48993141546.
# Record this runner's assessment without opening a blocking system dialog.
if assessment="$(bounded 15 /usr/sbin/spctl --assess --type execute --verbose=4 "$app" 2>&1)"; then
    fail "This runner did not reject the quarantined 0.6.1; the approval substitute was not applied."
fi
echo "$assessment"
[[ $assessment == *"$app: rejected"* && $(app_version) == 0.6.1 &&
    $(plist_value CFBundleIdentifier) == "$bundle_id" ]] || fail "No confirmed rejection for the verified 0.6.1."
# Stand in for the player's initial Open Anyway: one attribute, one verified bundle, before any update.
/usr/bin/xattr -d com.apple.quarantine "$app"
[[ $(/usr/bin/xattr "$app") != *com.apple.quarantine* ]]
echo "Removed only the quarantine marker from the verified 0.6.1 bundle to stand in for initial approval."

step "0.6.1 LaunchServices opening after the approval substitute"
bounded 30 /usr/bin/open "$app" || fail "LaunchServices still did not open 0.6.1 after the initial approval substitute."
echo "LaunchServices returned success; checking that the installed app actually started."
running_path="$app/Contents/MacOS/Oort NX"
for (( attempt=0; attempt<30; attempt++ )); do
    if ps -axo comm= | grep -Fx "$running_path"; then break; fi
    sleep 1
done
(( attempt < 30 )) || fail "The installed 0.6.1 executable did not start after open."

step "UI helper build and running app identity"
bounded 90 xcrun swiftc scripts/ci/essai-pont-061-ui.swift -o "$work/ui"
old_pid="$(bounded 10 "$work/ui" pid)"
printf 'Running 0.6.1 PID: %s\n' "$old_pid"
capture 02-running-061 || echo "Screen capture unavailable at first launch."

step "native accessibility authorization"
bounded 10 "$work/ui" preflight
[[ -s $evidence/01-installed.png && -s $evidence/02-running-061.png ]] || fail "Initial screenshots are missing."

step "0.6.1 settings through the UI"
ui() { "$work/ui" "$@"; }
if ui has window 'Skip setup'; then
    capture 03-welcome
    ui press window 'Skip setup'
fi
ui press menu 'Settings…'
ui wait window 'Automatic (Mac)'
capture 04-setting-automatic
ui press window 'Automatic (Mac)'
ui press window 'English'
ui press window 'Y, Save'
ui wait window 'Unsaved settings'
capture 04b-confirm-save
ui press window 'Save'
for (( attempt=0; attempt<15; attempt++ )); do
    if [[ $(language 2>/dev/null || true) == en ]]; then break; fi
    sleep 1
done
[[ $(language) == en ]] || fail "The app did not save the selected explicit language."
echo "App wrote appLanguage=en (was Automatic) before update."
capture 05-setting-saved

step "0.6.1 built-in update check"
# Published v0.6.2 ZIP digest (release asset 856087121). Only the app queries the live feed.
expected_zip=6a737e5f6558789ff245699acf95ae2f3c5a03940ccd85398fe73bd47374772c
printf 'Published 0.6.2 ZIP SHA-256: %s\n' "$expected_zip"
ui press menu 'Check for Updates…'
capture 06a-checking || echo "Screen capture unavailable at check start."
ui wait window 'Arcane 0.6.2' 'Oort NX 0.6.2' 'Update unavailable' 'You’re up to date'
if ! ui has window 'Arcane 0.6.2' 'Oort NX 0.6.2'; then
    ui snapshot
    capture 06b-no-062-offer
    fail "The built-in check did not offer 0.6.2; see the dialog and app log. No retry."
fi
ui wait window 'Update'
capture 06-update-offered

step "app download, verification, and automatic relaunch"
ui press window 'Update'
zip="$support/Temp/Update/Oort-NX-0.6.2.zip"
new_pid=
for (( attempt=0; attempt<180; attempt++ )); do
    if [[ ! -s $evidence/07-download-or-install.png ]]; then capture 07-download-or-install; fi
    if [[ -f $zip && ! -s $evidence/update-digest.txt ]]; then
        # Open the staged file read-only; the running app owns its cleanup.
        if hash="$(shasum -a 256 "$zip")"; then
            actual_zip="${hash%% *}"
            printf 'Published ZIP SHA-256: %s\nObserved app-downloaded ZIP SHA-256: %s\n' "$expected_zip" "$actual_zip" \
                | tee "$evidence/update-digest.txt"
            [[ $actual_zip == "$expected_zip" ]] || fail "The app's fetched ZIP did not match the recorded release digest."
        fi
    fi
    if [[ $(app_version 2>/dev/null || true) == 0.6.2 ]]; then
        candidate="$("$work/ui" pid || true)"
        if [[ -n $candidate && $candidate != "$old_pid" ]] && ! kill -0 "$old_pid" 2>/dev/null; then
            new_pid="$candidate"
            break
        fi
    elif ui has window 'Update unavailable'; then
        ui snapshot
        fail "The app reports the update failed."
    fi
    sleep 1
done
[[ -n $new_pid ]] || fail "No replacement process at the installed path (original PID $old_pid)."
printf 'Reopened without open/retry: old PID %s → new PID %s; version %s; bundle ID %s\n' \
    "$old_pid" "$new_pid" "$(app_version)" "$(plist_value CFBundleIdentifier)"
[[ $(plist_value CFBundleIdentifier) == "$bundle_id" ]]
step "0.6.2 main window without blocking dialog"
for (( attempt=0; attempt<15; attempt++ )); do
    if ui ready; then break; fi
    sleep 1
done
(( attempt < 15 )) || fail "No usable frontmost Oort window after relaunch."
capture 08-reopened-062

step "0.6.2 setting, signature, and quarantine"
[[ $(language) == en ]] || fail "Saved language was lost."
ui press menu 'Settings…'
ui wait window 'English'
echo "Reopened app displays English and the store still reads appLanguage=en."
capture 09-setting-retained
/usr/bin/codesign -dv --verbose=4 "$app"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$app"
[[ $(/usr/bin/xattr "$app") != *com.apple.quarantine* ]] || fail "The replacement app is still quarantined."
echo "Replacement app root has no quarantine attribute."
if [[ ! -s $evidence/update-digest.txt ]]; then
    echo "Staged ZIP not caught independently: only the app's mandatory digest check is established by the successful install."
fi
