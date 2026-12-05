#!/usr/bin/env python3
"""Generate Selene's Swift tokens, the same values in CSS, and the default entry of its palette catalog."""
import argparse
import json
import math
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
SOURCE = Path("design/oort.tokens.json")
SWIFT = Path("core/OortLibrary/Selene/SeleneTokens.swift")
PALETTES = Path("design/Selene/palettes.json")
CSS = Path("design/oort-tokens.css")
PALETTE_ROLES = ("focus", "on-focus", "ink", "scrim", "glass", "glyph", "success", "light")
GROUPS = {
    "text": "Text", "leading": "Leading", "font": "Face", "weight": "Weight", "feature": "Feature", "space": "Space", "radius": "Radius", "status": "Color",
    "alpha": "Alpha", "art": "Art", "effect": "Effect", "motion": "Motion", "distance": "Distance", "color": "Palette",
}
NAME = re.compile(r"[a-z]+(?:-[a-z0-9]+)*")


def unique(items):
    result = {}
    for key, value in items:
        if key in result:
            raise ValueError(f"Duplicate key: {key}")
        result[key] = value
    return result


def tokens(data):
    # shortcut: two-level, same-type aliases and 8-bit opaque sRGB; use a DTCG tool for additional modes.
    raw = {}
    for group, members in data.items():
        if group not in (*GROUPS, "primitive"):
            raise ValueError(f"Unsupported group: {group}")
        for name, leaf in members.items():
            if name.startswith("$"):
                continue
            if not NAME.fullmatch(name) or set(leaf) - {"$type", "$value", "$description"}:
                raise ValueError(f"Unsupported token: {group}.{name}")
            raw[f"{group}.{name}"] = leaf.get("$type", members.get("$type")), leaf["$value"]

    def resolve(key, trail=()):
        if key in trail:
            raise ValueError(f"Alias cycle: {' -> '.join((*trail, key))}")
        kind, value = raw[key]
        if isinstance(value, str) and re.fullmatch(r"\{[^{}]+\}", value):
            target = value[1:-1]
            if raw[target][0] != kind:
                raise ValueError(f"Wrong alias type: {key} -> {target}")
            return resolve(target, (*trail, key))
        if kind == "color":
            rgb = value["components"]
            if (set(value) != {"colorSpace", "components", "hex"} or value["colorSpace"] != "srgb"
                    or len(rgb) != 3 or any(type(c) not in (int, float) or not 0 <= c <= 1 for c in rgb)):
                raise ValueError(f"Expected opaque sRGB: {key}")
            hex_value = "#" + "".join(f"{round(c * 255):02X}" for c in rgb)
            if hex_value != value["hex"].upper() or any(abs(c * 255 - round(c * 255)) > 1e-9 for c in rgb):
                raise ValueError(f"Expected matching 8-bit RGB and hex: {key}")
            return kind, int(hex_value[1:], 16)
        if kind == "fontFamily":
            families = [value] if isinstance(value, str) else value
            if (not isinstance(families, list) or not families
                    or any(not isinstance(f, str) or not re.fullmatch(r"[A-Za-z][A-Za-z0-9 -]*", f) for f in families)):
                raise ValueError(f"Expected a list of font family names: {key}")
            return kind, tuple(families)
        if kind == "fontWeight":
            if type(value) is not int or not 1 <= value <= 1000:
                raise ValueError(f"Expected a font weight from 1 to 1000: {key}")
            return kind, value
        if kind == "string":
            if not isinstance(value, str) or not re.fullmatch(r"[a-z0-9]{4}", value):
                raise ValueError(f"Expected a four-character OpenType feature tag: {key}")
            return kind, value
        units = {"dimension": "px", "duration": "ms"}
        if kind in units:
            if set(value) != {"value", "unit"} or value["unit"] != units[kind]:
                raise ValueError(f"Wrong unit: {key}")
            value = value["value"]
        if (kind not in (*units, "number") or type(value) not in (int, float)
                or not math.isfinite(value) or value < 0):
            raise ValueError(f"Invalid token: {key}")
        return kind, value

    return {key: resolve(key) for key in raw}


# Minimum contrast of each foreground on its surface. Text is `ink`; screen probes hold rendered text to it.
CONTRAST = (("ink", "glass", 4.5), ("ink", "scrim", 4.5), ("on-focus", "focus", 4.5), ("focus", "glass", 3),
            ("glyph", "glass", 3))
TEXT_CONTRAST = CONTRAST[0][2]


def verify_contrast(resolved):
    def palette_color(role):
        kind, color = resolved[f"color.{role}"]
        if kind != "color":
            raise ValueError(f"Expected color: {role}")
        return color

    ratios = []
    for fg, bg, threshold in CONTRAST:
        ratio = contrast(palette_color(fg), palette_color(bg))
        if ratio < threshold:
            raise ValueError(f"Contrast {fg} / {bg}: {ratio:.2f}:1 < {threshold:g}:1")
        ratios.append(ratio)
    return min(ratios)


def swift_name(name):
    if name == "status-ok":
        return "statusOK"  # Preserve the existing Swift API.
    head, *tail = name.split("-")
    return head + "".join(part.title() for part in tail)


def swift(resolved):
    lines = ["// Generated by scripts/generate_oort_tokens.py. Do not edit.",
             "import Foundation", "", "public enum SeleneTokens {"]
    for group, swift_group in GROUPS.items():
        lines.append(f"    public enum {swift_group}" + (": CGFloat {" if group == "text" else " {"))
        for key, (kind, value) in resolved.items():
            prefix, name = key.split(".")
            if group != prefix:
                continue
            member = swift_name(name)
            if group == "text":
                if kind != "dimension":
                    raise ValueError(f"Expected text dimension: {key}")
                lines.append(f"        case {member} = {value}")
                continue
            swift_type = {"dimension": "CGFloat", "duration": "Double", "number": "Double", "color": "UInt32",
                          "fontFamily": "String", "fontWeight": "Int", "string": "String"}[kind]
            if kind == "fontFamily":
                literal = json.dumps(value[0])  # The first name is the face; the rest is a web fallback.
            elif kind == "string":
                literal = json.dumps(value)
            else:
                literal = f"0x{value:06X}" if kind == "color" else str(value / 1000 if kind == "duration" else value)
            lines.append(f"        public static let {member}: {swift_type} = {literal}")
        lines += ["    }", ""]
    lines[-1] = "}"
    return "\n".join(lines) + "\n"


def css_values(resolved):
    """One CSS variable per token, in canvas units (--u) like `canvas.u()`; a blur given in points stays in points."""
    lines = []
    for key, (kind, value) in resolved.items():
        group, name = key.split(".")
        if group in ("primitive", "color", "distance"):
            continue
        if kind == "color":
            text = f"#{value:06X}"
        elif kind == "fontFamily":
            text = ", ".join(f'"{f}"' if " " in f else f for f in value)
        elif kind == "string":
            text = f'"{value}"'
        elif kind == "dimension":
            text = f"{value}px" if name.endswith("-points") else f"calc({value} * var(--u))"
        else:
            text = f"{value}ms" if kind == "duration" else str(value)
        lines.append(f"  --{group}-{name}: {text};")
    return lines


def luminance(color):
    srgb = [((color >> shift) & 255) / 255 for shift in (16, 8, 0)]
    linear = [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in srgb]
    return sum(v * weight for v, weight in zip(linear, (0.2126, 0.7152, 0.0722)))


def contrast(a, b):
    low, high = sorted((luminance(a), luminance(b)))
    return (high + 0.05) / (low + 0.05)


def mix(a, b, t):
    return sum(round(((a >> s) & 255) * (1 - t) + ((b >> s) & 255) * t) << s for s in (16, 8, 0))


def palette_styles(resolved, catalog):
    def color(value):
        return f"#{value:06X}"

    def toward(start, end, good):
        return next(c for c in (mix(start, end, t / 50) for t in range(51)) if good(c))

    def screen_color(start, end, ground, ratio):
        return next((c for c in (mix(start, end, t / 20) for t in range(21)) if contrast(c, ground) >= ratio), end)

    for p in catalog:
        body = [f"--{role}: {color(p.get(swift_name(role), p['glyph']))}" for role in PALETTE_ROLES]
        panel = mix(p["glass"], p["ink"], resolved["effect.surface-raised"][1])
        on_focus = p["onFocus"]
        blend = resolved["effect.surface-line-strong"][1]
        # Match SelenePalette.readable for keys in the shared screen renderer.
        screen_focus = screen_color(p["focus"], p["ink"], p["glass"], 3)
        screen_glyph = screen_color(p["glyph"], p["ink"], p["glass"], 3)
        extreme = 0 if contrast(0, screen_focus) > contrast(0xFFFFFF, screen_focus) else 0xFFFFFF
        screen_ink = screen_color(on_focus, extreme, screen_focus, 4.5)
        body += [
            f"--ring-color: {color(toward(p['focus'], p['ink'], lambda c: contrast(c, panel) >= 3))}",
            f"--mark: {color(toward(p['glyph'], p['ink'], lambda c: contrast(c, panel) >= 3))}",
            f"--key: {color(toward(p['focus'], 0 if luminance(on_focus) > 0.2 else 0xFFFFFF, lambda c: contrast(c, on_focus) >= TEXT_CONTRAST and contrast(mix(c, p['glyph'], blend), on_focus) >= TEXT_CONTRAST))}",
            f"--screen-key: {color(screen_focus)}",
            f"--screen-glyph: {color(screen_glyph)}",
            f"--on-screen-key: {color(screen_ink)}",
        ]
        stops = ", ".join(f"{color(stop['color'])} {stop['location'] * 100:g}%" for stop in p["base"]["stops"])
        shape = ("radial-gradient(ellipse 120% 120% at 50% 20%" if p["base"]["kind"] == "radial"
                 else "linear-gradient(to bottom")
        body += [f"--base: {shape}, {stops})", f"--color-scheme: {p['mode']}", f"--mode-{p['mode']}: 1"]
        yield f'[data-palette="{p["id"]}"] {{ ' + "; ".join(body) + "; }"


def css(resolved, catalog=()):
    # A page without a canvas of its own reads one unit as a sixteenth of the reader's text size; :where lets it say otherwise.
    return "\n".join(["/* Generated by scripts/generate_oort_tokens.py. Do not edit. */", ":where(:root) { --u: calc(1rem / 16); }",
                      ":root {", *css_values(resolved), "  --sun: var(--art-sun);", "}",
                      *palette_styles(resolved, catalog)]) + "\n"


def palettes(resolved, catalog):
    # Replace just Oort's entry; imported palette bytes and order are untouched.
    start = re.match(r"\[\s*", catalog).end()
    old, size = json.JSONDecoder().raw_decode(catalog[start:])
    if old["id"] != "oort":
        raise ValueError("Expected Oort first in the legacy palette catalog")
    palette = {"id": "oort", "name": "Oort", "mode": "dark"}
    for role in PALETTE_ROLES:
        palette[swift_name(role)] = resolved[f"color.{role}"][1]
    palette["moonlight"] = "cloud"
    palette["base"] = {"kind": "radial", "stops": [
        {"color": resolved[f"color.gradient-{stop}"][1],
         "location": float(resolved[f"color.position-{stop}"][1])} for stop in ("start", "end")
    ]}
    entry = json.dumps(palette, indent=2).replace("\n", "\n  ")
    return catalog[:start] + entry + catalog[start + size:]


def generate(root, check):
    resolved = tokens(json.loads((root / SOURCE).read_text(), object_pairs_hook=unique))
    ratio = verify_contrast(resolved)
    catalog = palettes(resolved, (root / PALETTES).read_text())
    outputs = {SWIFT: swift(resolved), CSS: css(resolved, json.loads(catalog)), PALETTES: catalog}
    for relative, expected in outputs.items():
        file = root / relative
        if check:
            if not file.exists() or file.read_bytes() != expected.encode():
                raise ValueError(f"Stale output: {relative}; run python3 scripts/generate_oort_tokens.py")
        else:
            file.write_text(expected)
    print(f"{len(resolved)} Oort tokens; minimum checked palette contrast {ratio:.2f}:1")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    try:
        generate(ROOT, args.check)
    except (OSError, KeyError, AttributeError, ValueError, TypeError) as error:
        parser.exit(1, f"{error}\n")
