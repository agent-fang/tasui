#!/usr/bin/env python3
"""Verify the UI geometry exported by TASUI_GEOMETRY.

Rules:
1. Every interactive control is exactly one control height (36 px).
2. Controls that sit next to each other in a row share the same top and bottom.
3. No large rectangle keeps a border line or rounded corners.
4. No QQuickFrame containers remain.
5. The game preview is exactly 1280x720 (1:1 for a 720p game).
6. Every control lies inside the window bounds.

Exit status 0 when all rules pass.
"""

import json
import sys

CONTROL_PREFIXES = (
    "SquareButton",
    "SquareTextField",
    "SquareComboBox",
    "SquareSpinBox",
    "SquareCheckBox",
    "SquareRadioButton",
    "MenuBarItem",
)

FILLED_CONTROLS = (
    "SquareButton",
    "SquareTextField",
    "SquareComboBox",
    "SquareSpinBox",
)

CONTROL_HEIGHT = 36.0
TOLERANCE = 0.6
ADJACENT_GAP = 12.0


def norm_class(name):
    for control in CONTROL_PREFIXES:
        if name.startswith(control):
            return control
    return name


def is_control(name):
    return any(name.startswith(control) for control in CONTROL_PREFIXES)


def main(path):
    with open(path, encoding="utf-8") as handle:
        data = json.load(handle)

    failures = []
    items = [entry for entry in data["items"] if entry.get("visible", True)]
    controls = [entry for entry in items if is_control(entry["class"])]

    for entry in controls:
        if abs(entry["h"] - CONTROL_HEIGHT) > TOLERANCE:
            failures.append(
                f"height {entry['h']:.1f} != {CONTROL_HEIGHT:.0f}: "
                f"{norm_class(entry['class'])} at ({entry['x']:.1f},{entry['y']:.1f})"
            )

    for index, first in enumerate(controls):
        for second in controls[index + 1:]:
            vertical_overlap = min(first["y"] + first["h"], second["y"] + second["h"]) - max(first["y"], second["y"])
            if vertical_overlap <= 0.5 * min(first["h"], second["h"]):
                continue
            gap = max(first["x"] - (second["x"] + second["w"]),
                      second["x"] - (first["x"] + first["w"]))
            if gap < -0.5 or gap > ADJACENT_GAP:
                continue
            if abs(first["y"] - second["y"]) > TOLERANCE or abs(
                (first["y"] + first["h"]) - (second["y"] + second["h"])
            ) > TOLERANCE:
                failures.append(
                    "adjacent row misaligned: "
                    f"{norm_class(first['class'])} ({first['x']:.1f},{first['y']:.1f},"
                    f"{first['w']:.1f}x{first['h']:.1f}) vs "
                    f"{norm_class(second['class'])} ({second['x']:.1f},{second['y']:.1f},"
                    f"{second['w']:.1f}x{second['h']:.1f})"
                )

    window_width = data["width"]
    window_height = data["height"]

    previews = [
        entry for entry in items
        if entry["class"] == "QQuickImage"
        and abs(entry["w"] - 1280.0) <= TOLERANCE
        and abs(entry["h"] - 720.0) <= TOLERANCE
    ]
    if not previews:
        failures.append("game preview is not 1280x720")

    for entry in controls:
        if (
            entry["x"] < -TOLERANCE
            or entry["y"] < -TOLERANCE
            or entry["x"] + entry["w"] > window_width + TOLERANCE
            or entry["y"] + entry["h"] > window_height + TOLERANCE
        ):
            failures.append(
                f"control outside window: {norm_class(entry['class'])} at "
                f"({entry['x']:.1f},{entry['y']:.1f},{entry['w']:.1f}x{entry['h']:.1f})"
            )

    rectangles = [entry for entry in items if entry["class"] == "QQuickRectangle"]

    def alpha(color):
        try:
            return int(str(color)[1:3], 16)
        except (ValueError, TypeError):
            return 255

    for control in controls:
        kind = norm_class(control["class"])
        if kind not in FILLED_CONTROLS:
            continue
        fills = [
            rect for rect in rectangles
            if alpha(rect.get("color")) > 0
            and abs(rect["x"] - control["x"]) <= TOLERANCE
            and abs(rect["y"] - control["y"]) <= TOLERANCE
        ]
        if not fills:
            failures.append(
                f"no fill block for {kind} at ({control['x']:.1f},{control['y']:.1f})"
            )
            continue
        if not any(
            abs(rect["w"] - control["w"]) <= TOLERANCE
            and abs(rect["h"] - control["h"]) <= TOLERANCE
            for rect in fills
        ):
            sizes = ", ".join(f"{rect['w']:.0f}x{rect['h']:.0f}" for rect in fills)
            failures.append(
                f"fill block {sizes} does not cover {kind} "
                f"{control['w']:.0f}x{control['h']:.0f} at "
                f"({control['x']:.1f},{control['y']:.1f})"
            )

    for entry in items:
        if entry["class"] == "QQuickFrame":
            failures.append(f"frame container remains at ({entry['x']:.1f},{entry['y']:.1f})")
        border = entry.get("borderWidth", 0)
        radius = entry.get("radius", 0)
        thin = min(entry["w"], entry["h"]) <= 20
        large = max(entry["w"], entry["h"]) > 40 and not thin
        if border > 0 and large:
            failures.append(
                f"border line {border:.1f}px on {entry['class']} "
                f"({entry['w']:.0f}x{entry['h']:.0f}) at ({entry['x']:.1f},{entry['y']:.1f})"
            )
        if radius > 4 and large:
            failures.append(
                f"rounded corner r={radius:.1f} on {entry['class']} "
                f"({entry['w']:.0f}x{entry['h']:.0f}) at ({entry['x']:.1f},{entry['y']:.1f})"
            )

    print(f"geometry: {len(items)} items, {len(controls)} controls, {len(failures)} failures")
    for failure in failures[:40]:
        print("  FAIL", failure)
    if len(failures) > 40:
        print(f"  ... {len(failures) - 40} more")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
