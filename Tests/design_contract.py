#!/usr/bin/env python3
"""Offline checks for shared view styling. Native geometry is tested in both UI suites."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "App"


def luminance(value):
    def linear(n):
        n = int(n, 16) / 255
        return n / 12.92 if n <= 0.04045 else ((n + 0.055) / 1.055) ** 2.4
    return sum(k * linear(value[i:i+2]) for k, i in zip((0.2126, 0.7152, 0.0722), (0, 2, 4)))


def contrast(a, b):
    low, high = sorted(map(luminance, (a, b)))
    return (high + 0.05) / (low + 0.05)


def main():
    failures = []
    palette = (APP / "GardenDesign.swift").read_text()
    art = (APP / "StudioArt.swift").read_text()
    base = dict(re.findall(r"static let (\w+) = Color\(hex: 0x([A-F0-9]{6})\)", art))
    base["white"] = "FFFFFF"

    def resolve(expr):
        if expr.startswith("."):
            return base[expr[1:]]
        return re.fullmatch(r"Color\(hex: 0x([A-F0-9]{6})\)", expr)[1]

    spec = (ROOT / "docs/design-system.md").read_text()
    for surface, height in (("menu", 36), ("studio", 40), ("phone", 44)):
        if f"case .{surface}: return {height}" not in palette:
            failures.append(f"{surface}: review the declared minimum size")
    colors = re.findall(r"var (\w+): Color \{ dark \? (.+?) : (.+?) \}", palette)
    for mode, column in (("light", 2), ("dark", 1)):
        values = {x[0]: resolve(x[column]) for x in colors}
        for role, color in values.items():
            if "#" + color not in spec:
                failures.append(f"{mode} {role}: missing #{color} in the design guide")
        for fg, bg, minimum in [
            ("ink", "paper", 4.5), ("muted", "paper", 4.5), ("accent", "paper", 4.5),
            ("warning", "paper", 4.5), ("onAccent", "accent", 4.5),
            ("muted", "field", 4.5), ("ink", "secondary", 4.5), ("ink", "field", 4.5),
            ("disabledText", "disabledFill", 4.5),
            ("fieldEdge", "paper", 3), ("fieldEdge", "field", 3)
        ]:
            ratio = contrast(values[fg], values[bg])
            print(f"{mode:5} {fg:10} / {bg:10} {ratio:.2f}:1")
            if ratio < minimum:
                failures.append(f"{mode} {fg}/{bg} below {minimum}")
    for file in sorted(APP.rglob("*.swift")):
        if file.name == "GardenDesign.swift":
            continue
        for n, line in enumerate(file.read_text().splitlines(), 1):
            for pattern, note in [
                (r"\bTextField\(", "use GardenTextField to share placeholder styling"),
                (r"\.textFieldStyle\(\.roundedBorder\)", "use gardenField for a text editor"),
                (r"RoundedRectangle\(cornerRadius:\s*\d", "use GardenRadius for component geometry"),
                (r"\.buttonStyle\(\.(borderedProminent|bordered)\)", "use ActionStyle for filled buttons"),
                (r"\.font\(\.(caption2?|callout|body|headline|subheadline|footnote)\b", "choose a Garden type role"),
                (r"0x(B2DEC0|EEF2E7|202E29|FFBD98|BDCCBF)\b", "use the semantic palette")
            ]:
                if re.search(pattern, line):
                    failures.append(f"{file.name}:{n} {note}")
    if failures:
        raise SystemExit("\n".join(failures))
    print("PASS shared component rules and 22 foreground/background contrast pairs")


if __name__ == "__main__":
    main()
