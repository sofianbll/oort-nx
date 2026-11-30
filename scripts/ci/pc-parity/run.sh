#!/usr/bin/env bash
# CI only: run the unchanged historical page probe with the same harness on both trees.
set -euo pipefail
reference=$1
candidate=$2
proof=$3
tools=$4
root=$(mktemp -d "${RUNNER_TEMP:?}/oort-pc-parity.XXXXXXXX")
trap 'rm -rf -- "$root"' EXIT
mkdir -p "$proof/reference" "$proof/candidate"

# One harness, including its helpers; only the UI directory and core differ.
for file in lib.js hands.mjs; do
  cmp "$reference/desktop/tests/$file" "$candidate/apps/pc/tests/$file" || {
    echo "Harness differs: $file; inspect before using one common harness" >&2
    exit 1
  }
done
sha256sum "$reference/desktop/tests/headless.mjs" "$candidate/apps/pc/tests/headless.mjs" >"$proof/harness-original.sha256"
cp "$reference/desktop/tests/headless.mjs" "$candidate/apps/pc/tests/headless.mjs"
for tree in "$reference/desktop" "$candidate/apps/pc"; do
  python3 - "$tree/tests/headless.mjs" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text()
old = "['--remote-debugging-port=0',"
assert s.count(old) == 1
p.write_text(s.replace(old, "['--headless=new', '--no-sandbox', '--remote-debugging-port=0',"))
PY
done
sha256sum "$reference/desktop/tests/"{headless.mjs,lib.js,hands.mjs} "$tools/"{steam-parite.js,compare.py,run.sh} >"$proof/banc.sha256"
find "$reference/desktop/ui" "$candidate/apps/pc/ui" -type f -print0 | sort -z | xargs -0 sha256sum >"$proof/ui.sha256"

for variant in steam sans-steam; do
  for side in reference candidate; do
    fixture="$root/fixture"
    rm -rf -- "$fixture"
    mkdir -p "$fixture/home" "$proof/$side/$variant"
    python3 - "$fixture" "$variant" <<'PY'
import sys
from pathlib import Path
root, variant = Path(sys.argv[1]), sys.argv[2]
if variant == "steam":
    apps = root / "Steam/steamapps"
    for i, (name, flags) in enumerate([("Glass Orchard", 4), ("Quiet Harbour", 4), ("Slow Tide", 1026)]):
        (apps / "common" / name).mkdir(parents=True, exist_ok=True)
        (apps / f"appmanifest_99000{i}.acf").write_text(f'"AppState" {{ "appid" "99000{i}" "name" "{name}" "StateFlags" "{flags}" "installdir" "{name}" }}')
for i in range(2):
    folder = root / "data/online" / f"00000000-0000-4000-8000-{i:012d}"
    folder.mkdir(parents=True)
    (folder / "info.json").write_text('{"found":true,"query":"game %d","language":"en","fetchedAt":"2027-01-01T00:00:00Z"}' % i)
PY
    if [[ $side == reference ]]; then
      tree="$reference/desktop"
      core="$reference/.build/debug/oort-core"
    else
      tree="$candidate/apps/pc"
      core="$candidate/.build/debug/oort-core"
      if [[ $variant == steam && -f "$tree/tests/integrations.js" ]]; then
        cp -a "$fixture" "$root/integrations"
      fi
    fi
    args=()
    if [[ $variant == steam ]]; then args+=("steam=$fixture/Steam"); fi
    start=$(date +%s)
    (cd "$tree" && node tests/headless.mjs "$core" "$(command -v chromium)" \
      "$tools/steam-parite.js" "$proof/$side/$variant" \
      "run=$fixture" "data=$fixture/data" "${args[@]}" language=en system=linux \
      size=1440x900 zoom=1 limit=240) >"$proof/$side/$variant.log" 2>&1
    printf '%s %s %s seconds\n' "$side" "$variant" "$(( $(date +%s) - start ))" | tee -a "$proof/timings.txt"
  done
done
find "$proof/reference" "$proof/candidate" -name '*.png' -type f -print0 | sort -z | xargs -0 sha256sum >"$proof/png.sha256"
status=0
python3 "$tools/compare.py" "$proof/reference" "$proof/candidate" | tee "$proof/comparison.txt" || status=$?
if [[ -d "$root/integrations" ]]; then
  tree="$candidate/apps/pc"
  fixture="$root/integrations"
  (cd "$tree" && node tests/headless.mjs "$candidate/.build/debug/oort-core" "$(command -v chromium)" \
    "$tree/tests/integrations.js" "$proof/integrations" "run=$fixture" "data=$fixture/data" \
    "steam=$fixture/Steam" language=en system=linux size=1440x900 zoom=1 limit=240) \
    2>&1 | tee "$proof/integrations.log" || status=$?
fi
exit "$status"
