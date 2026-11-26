#!/usr/bin/env python3
"""Fail with an actionable list when pinned native UI inventory lacks QML coverage."""

import argparse
import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
INVENTORY = ROOT / "tests/native_ui_inventory.json"


def split_catalog(value):
    return [entry.strip() for entry in value.split(";") if entry.strip()]


def component_paths(value):
    return [ROOT / path.strip() for path in value.split(";") if path.strip()]


def report_missing(label, missing):
    if not missing:
        return
    print(f"Missing {label} ({len(missing)}):")
    for item in missing:
        print(f"  - {item}")


def patched_ipc_source(source, expected_revision):
    revision = subprocess.check_output(
        ["git", "-C", source, "rev-parse", "HEAD"], text=True, stderr=subprocess.PIPE
    ).strip()
    if revision != expected_revision:
        raise ValueError(f"expected libTAS revision {expected_revision}, found {revision}")
    with tempfile.TemporaryDirectory(prefix="tasui-inventory-") as work:
        archive = Path(work) / "source.tar"
        subprocess.run(["git", "-C", source, "archive", "--output", archive, revision], check=True)
        subprocess.run(["tar", "-xf", archive, "-C", work], check=True)
        with (ROOT / "patches/libTAS-typed-ui-ipc.patch").open("rb") as patch:
            subprocess.run(["patch", "--batch", "--forward", "--fuzz=0", "-p1", "-d", work],
                           stdin=patch, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           text=True, check=True)
        program = Path(work) / "src/program"
        return "\n".join((program / name).read_text(encoding="utf-8")
                         for name in ("IpcServer.cpp", "IpcEditor.cpp"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--libtas-source", type=Path, required=True)
    args = parser.parse_args()
    inventory = json.loads(INVENTORY.read_text(encoding="utf-8"))
    missing_surfaces = []
    missing_strings = []
    missing_actions = []

    source_text = "\n".join(
        path.read_text(encoding="utf-8")
        for suffix in ("*.qml", "*.cpp", "*.h")
        for path in (ROOT / "src").rglob(suffix)
    )
    try:
        source_text += "\n" + patched_ipc_source(args.libtas_source, inventory["baseline"]["revision"])
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        detail = getattr(error, "stderr", None) or getattr(error, "output", None) or str(error)
        print(f"Cannot inspect pinned libTAS IPC source at {args.libtas_source}: {detail.strip()}",
              file=sys.stderr)
        return 1
    qml_text = "\n".join(
        path.read_text(encoding="utf-8")
        for path in (ROOT / "src").rglob("*.qml")
    )
    forbidden_routes = [
        route
        for route in ("native.show", "showNative", "editor.editEvents")
        if route in source_text
    ]
    progress_errors = []
    surface_ids = {surface["id"] for surface in inventory["surfaces"]}
    progress = inventory.get("progress", {})
    if set(progress) != surface_ids:
        missing = sorted(surface_ids - set(progress))
        unknown = sorted(set(progress) - surface_ids)
        if missing:
            progress_errors.append("missing progress entries: " + ", ".join(missing))
        if unknown:
            progress_errors.append("unknown progress entries: " + ", ".join(unknown))

    behavior_states = {"complete", "partial", "visual-only"}
    verification_states = {"not-run", "smoke", "e2e"}
    for identifier in sorted(surface_ids & set(progress)):
        entry = progress[identifier]
        behavior = entry.get("behavior")
        verification = entry.get("verification")
        remaining = entry.get("remaining")
        if behavior not in behavior_states:
            progress_errors.append(f"{identifier}: invalid behavior state {behavior!r}")
        if verification not in verification_states:
            progress_errors.append(f"{identifier}: invalid verification state {verification!r}")
        if not isinstance(remaining, list) or any(
            not isinstance(item, str) or not item.strip() for item in remaining
        ):
            progress_errors.append(f"{identifier}: remaining must be a list of concrete non-empty items")
        elif behavior == "complete" and remaining:
            progress_errors.append(f"{identifier}: complete surface still has remaining work")
        elif behavior != "complete" and not remaining:
            progress_errors.append(f"{identifier}: unfinished surface must list remaining work")

    completed_count = sum(
        1 for entry in progress.values() if entry.get("behavior") == "complete"
    )
    incomplete_count = sum(
        1 for entry in progress.values() if entry.get("behavior") in {"partial", "visual-only"}
    )
    unverified_count = sum(
        1 for entry in progress.values() if entry.get("verification") != "e2e"
    )


    for surface in inventory["surfaces"]:
        identifier = surface["id"]
        paths = component_paths(surface["component"])
        if not paths or any(not path.is_file() for path in paths):
            missing_surfaces.append(f"{identifier}: {surface['component']}")
            continue
        text = "\n".join(path.read_text(encoding="utf-8") for path in paths)
        for literal in surface.get("visible_strings", []):
            if literal not in text:
                missing_strings.append(f"{identifier}: {literal}")

    for surface, values in inventory["source_catalog"]["remaining_surface_strings"].items():
        paths = []
        for entry in inventory["surfaces"]:
            if entry["id"] == surface:
                paths.extend(component_paths(entry["component"]))
        text = source_text if surface == "models" else "\n".join(
            path.read_text(encoding="utf-8") for path in paths if path.is_file()
        )
        for literal in split_catalog(values):
            if surface == "models":
                if "runtime-provided" in literal:
                    continue
                literal = literal.split(":", 1)[-1]
                candidates = [part.strip() for part in literal.split(",")]
            else:
                candidates = [literal]
            for candidate in candidates:
                if surface == "encode" and candidate in {"OK", "Cancel"}:
                    continue
                if candidate and candidate not in text:
                    missing_strings.append(f"{surface}: {candidate}")

    for action in inventory.get("actions", []):
        label = action["label"]
        candidates = []
        for segment in split_catalog(label.replace(" / ", ";")):
            if ": " in segment:
                heading, items = segment.split(": ", 1)
                candidates.append(heading)
                candidates.extend(part.strip() for part in items.split(";"))
            else:
                candidates.append(segment)
        candidates = [candidate.replace("%1", "").strip() for candidate in candidates]
        if any(candidate and candidate not in qml_text for candidate in candidates):
            missing_actions.append(f"{action['id']}: {label}")

    report_missing("surface components", missing_surfaces)
    report_missing("original strings", sorted(set(missing_strings)))
    report_missing("actions", missing_actions)
    if progress_errors:
        print(f"Invalid progress contract ({len(progress_errors)}):")
        for error in progress_errors:
            print(f"  - {error}")
    if forbidden_routes:
        print("Forbidden legacy UI routes remain: " + ", ".join(forbidden_routes))

    print(
        "Surface progress: "
        f"{completed_count} complete, {incomplete_count} incomplete, "
        f"{unverified_count} not e2e-verified"
    )
    if (
        missing_surfaces or missing_strings or missing_actions
        or progress_errors or forbidden_routes
    ):
        return 1
    print("UI inventory coverage passed: all surfaces, listed strings, actions, and progress states are accounted for.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
