#!/usr/bin/env python3
# /// script
# requires-python = ">=3.11"
# dependencies = ["fonttools==4.69.1"]
# ///
"""Make the PC app's own Chinese font: Noto Sans SC, cut down to the characters of Oort NX's Simplified Chinese texts.

  uv run scripts/chinese_font.py               download the pinned source, check it, write the font
  uv run scripts/chinese_font.py SOURCE.ttf    the same, from a copy already here

The same source and the same texts give the same bytes. scripts/generate_pc.py refuses a text the font cannot draw, and
reads the font with the standard library only: that is why it is a .ttf, which Tauri compresses in the packages.
"""
import hashlib
import json
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "core/OortLibrary/Resources/Localizable.xcstrings"
FONT = ROOT / "apps/pc/ui/NotoSansSC-Oort.ttf"
SOURCE = ("https://raw.githubusercontent.com/google/fonts/a85815a42757630ce188fdad368c2dfc444d4773/"
          "ofl/notosanssc/NotoSansSC%5Bwght%5D.ttf")
SHA256 = "a3041811a78c361b1de50f953c805e0244951c21c5bd412f7232ef0d899af0da"
# From the first CJK block on: what comes before is drawn by Inter, in every language.
FIRST = 0x2E80
WEIGHTS = (400, 700)
# Words the web view writes itself, by Intl: a date, a time, the name of a language. And Chinese under its own name.
PLATFORM = "年月日 上午下午 英语法语德语西班牙语意大利语葡萄牙语中文 简体中文"


def wanted(catalog=CATALOG):
    """The characters of every Simplified Chinese text, the core's included: it can send any of them to the page."""
    def values(node):
        if isinstance(node, dict):
            if isinstance(node.get("value"), str):
                yield node["value"]
            for child in node.values():
                yield from values(child)

    strings = json.loads(Path(catalog).read_text(encoding="utf-8"))["strings"]
    texts = [PLATFORM, *(t for entry in strings.values() for t in values(entry.get("localizations", {}).get("zh-Hans", {})))]
    return {c for text in texts for c in text if ord(c) >= FIRST}


def drawn(font):
    """The characters a TrueType font has a glyph for, from its cmap table (formats 4 and 12)."""
    tables = {font[at:at + 4]: struct.unpack(">II", font[at + 8:at + 16])
              for at in range(12, 12 + 16 * struct.unpack(">H", font[4:6])[0], 16)}
    start, length = tables[b"cmap"]
    cmap, found = font[start:start + length], set()
    for i in range(struct.unpack(">H", cmap[2:4])[0]):
        table = cmap[struct.unpack(">I", cmap[8 + 8 * i:12 + 8 * i])[0]:]
        kind = struct.unpack(">H", table[:2])[0]
        if kind == 12:
            for g in range(struct.unpack(">I", table[12:16])[0]):
                first, last, glyph = struct.unpack(">III", table[16 + 12 * g:28 + 12 * g])
                found.update(c for c in range(first, last + 1) if glyph + c - first)
        elif kind == 4:
            count = struct.unpack(">H", table[6:8])[0] // 2
            words = struct.unpack(f">{len(table) // 2}H", table[:len(table) // 2 * 2])
            ends, starts, deltas, offsets = (words[7 + k * count + (k > 0):][:count] for k in range(4))
            for s in range(count):
                for c in range(starts[s], min(ends[s], 0xFFFE) + 1):
                    # The offset counts from its own place in the table.
                    glyph = words[8 + 3 * count + s + offsets[s] // 2 + c - starts[s]] if offsets[s] else c
                    if glyph and (glyph + deltas[s]) % 65536:
                        found.add(c)
    return {chr(c) for c in found}


def missing(font=None, catalog=CATALOG):
    return sorted(wanted(catalog) - drawn(FONT.read_bytes() if font is None else font))


def cut(source, characters):
    import io
    from fontTools import subset
    from fontTools.ttLib import TTFont
    from fontTools.varLib import instancer

    font = TTFont(io.BytesIO(source), recalcTimestamp=False)
    options = subset.Options()
    options.layout_features, options.hinting, options.ignore_missing_unicodes = [], False, False
    subsetter = subset.Subsetter(options)
    subsetter.populate(unicodes=sorted(map(ord, characters)))
    subsetter.subset(font)
    # Not optimized: that step rounds differently on a Mac and on Linux, and the bytes would too.
    font = instancer.instantiateVariableFont(font, {"wght": WEIGHTS}, optimize=False)
    out = io.BytesIO()
    font.save(out)
    return out.getvalue()


def main(argv):
    if len(argv) > 1:
        sys.exit(__doc__)
    if argv:
        source = Path(argv[0]).read_bytes()
    else:
        from urllib.request import urlopen
        with urlopen(SOURCE, timeout=120) as reply:
            source = reply.read()
    if hashlib.sha256(source).hexdigest() != SHA256:
        sys.exit("This is not the pinned Noto Sans SC.")
    characters = wanted()
    made = cut(source, characters)
    if left := missing(made):
        sys.exit("Noto Sans SC has no glyph for: " + " ".join(left))
    FONT.write_bytes(made)
    print(f"{FONT.relative_to(ROOT)}: {len(characters)} characters, {len(made)} bytes, sha256 {hashlib.sha256(made).hexdigest()}")


if __name__ == "__main__":
    main(sys.argv[1:])
