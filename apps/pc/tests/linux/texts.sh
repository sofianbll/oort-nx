#!/bin/bash
# Every screen in the seven languages and in a longer one, with the core of the .deb, in Chrome without a window: no text
# is cut at two sizes, nor in the library at a third (texts.js). The .deb is only unpacked; the page is this checkout's,
# after scripts/generate. For each size, <out>/texts keeps the script's report, the page's console and the core's
# exchanges. usage: texts.sh <deb> <out>
set -uo pipefail
deb=$(realpath "$1"); mkdir -p "$2/texts"; out=$(realpath "$2/texts")
tests=$(cd "$(dirname "$0")/.." && pwd); run=$(mktemp -d); failures=0
browser=$(command -v google-chrome || command -v chromium) || { echo 'FAIL no Chrome here'; exit 1; }
dpkg-deb -x "$deb" "$run/package" || exit 1

declare -A jobs
for size in 1440x900 800x600 760x480; do
  mkdir "$run/$size"; python3 "$tests/../scripts/fixtures.py" "$run/$size" --steam > /dev/null || exit 1
  node "$tests/headless.mjs" "$run/package/usr/bin/oort-core" "$browser" "$tests/texts.js" "$out" \
    "run=$run/$size" "data=$run/data-$size" language=fr "size=$size" system=linux limit=600 "logs=$out/$size" > "$out/$size.txt" 2>&1 & jobs[$size]=$!
done
for size in "${!jobs[@]}"; do
  wait "${jobs[$size]}"; code=$?
  echo "--- $size"; grep -E 'screens in|every language|^(FAIL|ERROR|REJECTED|THROWN|END)' "$out/$size.txt"
  if [ $code = 0 ]; then echo "ok $size: no text is cut"; else echo "FAIL $size"; failures=$((failures + 1)); fi
done
pictures=$(find "$out" -name '*.png' | wc -l)
if [ "$pictures" = 84 ]; then echo 'ok twelve pictures in each of seven languages'; else echo "FAIL $pictures pictures instead of 84"; failures=$((failures + 1)); fi
echo "$failures failures"; [ $failures = 0 ]
