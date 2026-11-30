#!/usr/bin/env bash
# Compare the same headless Mac screen bank on one GitHub Actions runner.
set -euo pipefail
test "${GITHUB_ACTIONS:-}" = true
test "$(uname -s)" = Darwin
reference=$1
candidate=$2
out=$3
test "$(git -C "$reference" rev-parse HEAD)" = c3eb6367b162a8259aeea4a4542fccd75d92eb64
test "$(git -C "$candidate" rev-parse HEAD)" = "${GITHUB_SHA:?}"
mkdir -p "$out"
out=$(cd "$out" && pwd)
{
  printf 'reference=%s\ncandidate=%s\n' "$(git -C "$reference" rev-parse HEAD)" "$(git -C "$candidate" rev-parse HEAD)"
  xcodebuild -version
  sw_vers
} >"$out/identity.txt"

trash_count() {
  python3 - "$HOME/.Trash" <<'PY'
from pathlib import Path
import sys

try:
    print(sum(1 for _ in Path(sys.argv[1]).iterdir()))
except FileNotFoundError:
    print(0)
PY
}

before=$(trash_count)
printf 'before=%s\n' "$before" | tee "$out/trash.txt"
trap 'rc=$?; after=$(trash_count) || exit 1; printf "after=%s\n" "$after" | tee -a "$out/trash.txt"; test "$after" = 0 || exit 1; exit "$rc"' EXIT
test "$before" = 0

for side in reference candidate; do
  tree=${!side}
  mkdir "$out/$side"
  (
    cd "$tree"
    python3 scripts/check app-build
    OORT_SCREENS_OUTPUT="$out/$side" python3 scripts/trash_guard.py -- \
      python3 apps/mac/Tests/CatalogAppChecks/run_integration_screens.py
  ) 2>&1 | tee "$out/$side.log"
done

python3 - "$reference" "$candidate" "$out" <<'PY' | tee "$out/comparison.txt"
from hashlib import sha256
import json
from pathlib import Path
import sys

reference, candidate, out = map(Path, sys.argv[1:])

def expected(tree):
    bank = json.loads((tree / "core/Tests/OortLibraryTests/Screens/integrations.screens.json").read_text(encoding="utf-8"))
    names = [f"{scenario}-{screen['id']}.png" for scenario, screens in bank.items() for screen in screens]
    if len(names) != 50 or len(set(names)) != 50:
        raise SystemExit("Expected a bank of 50 distinct Mac screens")
    return set(names)

names = expected(reference)
if expected(candidate) != names:
    raise SystemExit("The screen inventory changed")

def pictures(side):
    paths = {p.name: p for p in (out / side).glob("*.png")}
    if paths.keys() != names:
        raise SystemExit(f"{side}: missing or unexpected captures {sorted(paths.keys() ^ names)}")
    return {name: sha256(path.read_bytes()).hexdigest() for name, path in paths.items()}

left, right = pictures("reference"), pictures("candidate")
changed = sorted(name for name in names if left[name] != right[name])
print(f"{len(names) - len(changed)}/{len(names)} Mac PNG files identical")
for name in changed:
    print(f"Different: {name}")
raise SystemExit(bool(changed))
PY
