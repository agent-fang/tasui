#!/usr/bin/env python3
"""Drive the offscreen geometry fixture, or check an exported snapshot."""

import argparse
import json
import os
from itertools import combinations
from pathlib import Path
import shutil
import socket
import subprocess
import sys
from threading import Thread


TOLERANCE = 0.6
CONTROL_HEIGHT = 36
BODY_FONT = 14
SETTINGS = ("runtime", "movie", "input", "audio", "video", "debug", "game-specific", "paths")
POPUP_SCENES = {"main-menu": 1, "editor-menu": 1, "fast-forward-submenu": 2, "expanded-dropdown": 2,
                "notices": 1, "run-to-frame": 1}
MAIN_ANCHORS = ("mainMenuBar", "editorMenuBar", "inputHeader", "inputTable", "mainStatusBar",
                "gamePreviewPane", "gamePreviewAnchor", "sessionControls", "sessionToolbar", "sessionForms",
                "gameForm", "movieForm", "generalForm")
FILLS = ("SquareButton", "SquareTextField", "SquareComboBox", "SquareSpinBox")
CONTROLS = (*FILLS, "SquareCheckBox", "SquareRadioButton")
LAYOUT_TYPES = ("QQuickRowLayout", "QQuickGridLayout", "QQuickFlow", "QQuickRow")
SIZES = ("480x480", "779x527", "785x720", "786x720", "800x720", "920x1291", "1280x720",
         "1760x1216", "1920x1080", "2560x1440")


def inherits(item, *types):
    return any(base == name or base.startswith(name + "_")
               for base in item["types"] for name in types)


def box(item):
    return (item["x"], item["y"], item["x"] + item["w"], item["y"] + item["h"])


def contains(outer, inner, axes=(0, 1)):
    return all(inner[axis] >= outer[axis] - TOLERANCE
               and inner[axis + 2] <= outer[axis + 2] + TOLERANCE for axis in axes)


def opaque_fill(item):
    return (inherits(item, "QQuickRectangle") and item["opacity"] > 0
            and item.get("color", "#00000000")[1:3] != "00")

def layout_box(item):
    background = item.get("background")
    return box(background) if inherits(item, "SquareTextField") and background else box(item)


def visible_box(item):
    background = item.get("background")
    visible = background.get("visibleRect") if inherits(item, "SquareTextField") and background else item["visibleRect"]
    return box(visible)



def label(item):
    return (f'{item.get("objectName", item["class"])} {item.get("text", "")!r} '
            f'at ({item["x"]:.1f},{item["y"]:.1f}) {item["w"]:.1f}×{item["h"]:.1f}')


class Window:
    def __init__(self, data):
        self.data = data
        self.items = data["items"]
        self.scale = min(data["width"] / 1920, data["height"] / 1080) if data["main"] else 1
        self.bounds = (0, 0, data["width"], data["height"])
        self.named = {item["objectName"]: item for item in self.items if "objectName" in item}
        self.parents = {}
        self.children = {}
        for item in self.items:
            parent = item["parent"]
            self.parents[item["id"]] = self.items[parent] if parent >= 0 else None
            self.children.setdefault(parent, []).append(item)

    def ancestors(self, item):
        while (item := self.parents[item["id"]]) is not None:
            yield item

    def beneath(self, item, root):
        return item is root or any(ancestor is root for ancestor in self.ancestors(item))

    def controls(self):
        return [item for item in self.items if inherits(item, *CONTROLS, "QQuickMenuBarItem")]


def check_window(window, fail):
    table_views = {id(item) for name, item in window.named.items() if name in ("inputTable", "inputHeader")}
    controls = window.controls()
    for item in controls:
        bounds = layout_box(item)
        if abs(bounds[3] - bounds[1] - CONTROL_HEIGHT * window.scale) > TOLERANCE:
            fail(f"expected {CONTROL_HEIGHT}px control: {label(item)}")
        if item.get("font", {}).get("pixelSize") != BODY_FONT:
            fail(f"expected {BODY_FONT}px control font: {label(item)}")
        if inherits(item, *FILLS):
            background = item.get("background")
            if background and (abs(background.get("radius", 0)) > TOLERANCE
                               or background.get("borderWidth", 0) > TOLERANCE):
                fail(f"square controls cannot use rounded or bordered backgrounds: {label(item)}")
            if not background or not opaque_fill(background) or any(
                    abs(a - b) > TOLERANCE for a, b in zip(box(background), bounds)):
                fail(f"fill does not cover control: {label(item)}")

    control_ids = {item["id"] for item in controls}
    for item in window.items:
        if not inherits(item, *LAYOUT_TYPES):
            continue
        siblings = [child for child in window.children.get(item["id"], []) if child["id"] in control_ids]
        for a, b in combinations(siblings, 2):
            left, top, right, bottom = layout_box(a)
            bl, bt, br, bb = layout_box(b)
            if min(bottom, bb) - max(top, bt) <= 0.5 * min(a["h"], b["h"]):
                continue
            gap = max(left - br, bl - right)
            if -TOLERANCE <= gap <= 16 and max(abs(top - bt), abs(bottom - bb)) > TOLERANCE:
                fail(f"adjacent controls are misaligned: {label(a)} and {label(b)}")

        if (item["w"] <= 0 or item["h"] <= 0
                or not inherits(item, *CONTROLS, "QQuickMenuBarItem", "QQuickMenuItem",
                                "QQuickTabButton", "QQuickLabel", "QQuickAbstractButton",
                                "QQuickTextField", "QQuickComboBox", "QQuickTextArea", "SectionLabel")):
            continue
        ancestors = list(window.ancestors(item))
        if any(id(parent) in table_views for parent in ancestors):
            continue
        item_box = layout_box(item)
        clips = [parent for parent in ancestors if parent["clip"] or inherits(parent, "QQuickPopupItem")]
        for clip in [*clips, None]:
            bounds = window.bounds if clip is None else box(clip)
            if not contains(bounds, item_box, (0,)):
                left = max(0, bounds[0] - item_box[0])
                right = max(0, item_box[2] - bounds[2])
                boundary = "window" if clip is None else label(clip)
                fail(f"horizontally clipped by {boundary} (left {left:.1f}px, right {right:.1f}px): {label(item)}")
                break

        # After checking a scrollable item's content range, its viewport must itself be reachable.
        for clip in [*clips, None]:
            bounds = window.bounds if clip is None else box(clip)
            if (clip and inherits(clip, "QQuickFlickable")
                    and clip.get("contentHeight", 0) > clip["h"] + TOLERANCE):
                extent = clip["contentHeight"]
                top = item_box[1] - clip["y"] + clip["contentY"] - clip.get("originY", 0)
                bottom = top + item_box[3] - item_box[1]
                if top < -TOLERANCE or bottom > extent + TOLERANCE:
                    fail(f"content extends beyond its vertical scroll range: {label(item)}")
                item_box = bounds
            elif not contains(bounds, item_box, (1,)):
                fail(f"vertically clipped content: {label(item)}")
                break


def check_main(window, fail):
    missing = set(MAIN_ANCHORS) - window.named.keys()
    if missing:
        fail(f"missing main-window anchors: {', '.join(sorted(missing))}")
        return
    if not any(item.get("text") == "开始" for item in window.controls()):
        fail("Simplified Chinese Start control is missing")
    preview = window.named["gamePreviewAnchor"]
    pane = window.named["gamePreviewPane"]
    table = window.named["inputTable"]
    if not contains(window.bounds, box(pane)) or not contains(box(pane), box(preview)):
        fail(f"preview exceeds its pane: {label(preview)}")
    if abs(preview["w"] - preview["h"] * 16 / 9) > TOLERANCE:
        fail(f"default preview must be 16:9: {label(preview)}")
    expected_width = min(window.data["width"], window.data["height"] * 16 / 9) * 2 / 3
    if abs(preview["w"] - expected_width) > TOLERANCE:
        fail(f"default preview must reach the smaller of the two limits: {label(preview)}")
    if pane["x"] < table["x"] + table["w"] - TOLERANCE or pane["y"] > TOLERANCE:
        fail("preview must be beside the editor at the top of the window")
    if any("isBoolean" in item for item in window.items if window.beneath(item, table)):
        fail("idle window contains input cell delegates")

    for name in MAIN_ANCHORS:
        item = window.named[name]
        if item["w"] <= 0 or item["h"] <= 0 or not contains(visible_box(item), layout_box(item)):
            fail(f"default master layout clips {name}: {label(item)}")
    forms = [window.named[name] for name in ("gameForm", "movieForm", "generalForm")]
    if (window.named["sessionForms"].get("columns") != 3
            or any(abs(form["y"] - forms[0]["y"]) > TOLERANCE for form in forms[1:])
            or any(box(a)[2] > b["x"] + TOLERANCE for a, b in zip(forms, forms[1:]))):
        fail("default master layout must keep game, movie and general forms in separate columns")
    control_ids = {control["id"] for control in window.controls()}
    for region in [window.named["sessionToolbar"], *forms]:
        children = [item for item in window.items
                    if (item["w"] > 0 and item["h"] > 0 and window.beneath(item, region)
                        and (item["id"] in control_ids
                             or inherits(item, "QQuickLabel", "SectionLabel")))]
        if not children:
            fail(f"{label(region)} has no laid-out controls")
        for child in children:
            if not contains(visible_box(child), layout_box(child)):
                fail(f"default master layout clips {label(child)}")


def check_table(window, scene, fail):
    table = window.named.get("inputTable")
    header = window.named.get("inputHeader")
    if not table or not header or not table["clip"] or not header["clip"]:
        fail("input table and header must both have clipped viewports")
        return None
    if table.get("contentWidth", 0) <= table["w"] + TOLERANCE:
        fail("fixture does not overflow the input table horizontally")
    cells = [item for item in window.items if "isBoolean" in item and "value" in item
             and item["column"] >= 2 and not item["plusColumn"] and window.beneath(item, table)
             and item["visibleRect"]["w"] > 0 and item["visibleRect"]["h"] > 0]
    headers = {item["column"]: item for item in window.items if "column" in item
               and window.beneath(item, header)}
    for item in headers.values():
        if item.get("paintedWidth", 0) > item["w"] + TOLERANCE or item.get("truncated"):
            fail(f"input header text does not fit: {label(item)}")
    if headers.get(1, {}).get("text") != "帧":
        fail("runtime frame header is not translated to Simplified Chinese")
    if headers.get(2, {}).get("text") != "Custom Jump":
        fail("runtime input header did not preserve the user's custom name")
    if scene != "input-table-after" and not any(cell["isBoolean"] and cell["value"] == 1 for cell in cells):
        fail("no active boolean fixture cell is visible")
    if scene != "input-table-after" and not any(not cell["isBoolean"] and cell["value"] < 0 for cell in cells):
        fail("no signed analog fixture cell is visible")
    rendered = set()
    for cell in cells:
        column = cell["column"]
        if (column not in headers
                or abs((cell["x"] + cell["w"] / 2) - (headers[column]["x"] + headers[column]["w"] / 2)) > TOLERANCE):
            fail(f"input cell does not align with header column {column}: {label(cell)}")
        minimum_width = (27.6 if cell["isBoolean"] else 38.4) * window.scale
        if abs(cell["h"] - 26 * window.scale) > TOLERANCE or cell["w"] < minimum_width - TOLERANCE:
            fail(f"unexpected input cell dimensions: {label(cell)}")
        if cell["recorded"] and contains(box(cell["visibleRect"]), box(cell)):
            value = ("●" if cell["value"] else "") if cell["isBoolean"] else str(cell["value"])
            if value:
                text = next((child for child in window.children[cell["id"]]
                             if child.get("text") == value and child["visibleRect"]["w"] > 0), None)
                if text is None or text.get("font", {}).get("pixelSize") != BODY_FONT:
                    fail(f"missing {BODY_FONT}px input cell text {value!r}: {label(cell)}")
                elif not contains(box(cell), box(text)):
                    fail(f"input text {value!r} exceeds its column")
                else:
                    rendered.add("boolean" if cell["isBoolean"] else "analog")
        if cell.get("borderWidth", 0) or any(
                opaque_fill(child) and min(child["w"], child["h"]) <= 1 + TOLERANCE
                for child in window.children.get(cell["id"], [])):
            fail(f"1px grid overlay remains in input cell: {label(cell)}")
    if scene == "input-table-after":
        if not rendered:
            fail("end of the table does not show rendered input data")
    elif rendered != {"boolean", "analog"}:
        fail("fixture Boolean and analog values were not both rendered inside the viewport")
    for row in {item["row"] for item in cells}:
        row_cells = sorted((cell for cell in cells if cell["row"] == row), key=lambda item: item["column"])
        for a, b in zip(row_cells, row_cells[1:]):
            if a["column"] + 1 == b["column"] and abs(box(a)[2] - b["x"]) > TOLERANCE:
                fail(f"gap or overlap between adjacent input columns {a['column']}/{b['column']}")
    ends = scene == "input-table-after"
    if table.get("atXEnd") is not ends:
        fail("horizontal table position disagrees with the scene")
    if ends and not any(item.get("text") == "+" and item["visibleRect"]["w"] > 0 for item in headers.values()):
        fail("end of the table does not show its add-column header")
    return table.get("contentX")


def check(path, size=None):
    data = json.loads(path.read_text(encoding="utf-8"))
    inventory = json.loads(Path(__file__).with_name("native_ui_inventory.json").read_text(encoding="utf-8"))
    surfaces = {item["id"] for item in inventory["surfaces"]}
    extra = {"lower-controls", "input-table-before", "input-table-after", *POPUP_SCENES}
    failures = list(data["errors"])
    scenes = {item["scene"]: item for item in data["scenes"]}
    missing = (surfaces | extra) - scenes.keys()
    if missing:
        failures.append(f"missing scenes: {', '.join(sorted(missing))}")
    if size and tuple(map(int, size.split("x"))) != (data["width"], data["height"]):
        failures.append(f"requested {size}; got {data['width']}x{data['height']}")
    if len(scenes) != len(data["scenes"]):
        failures.append("duplicate scene names")
    table_positions = {}
    titles = {}
    for scene, snapshot in scenes.items():
        def fail(message):
            failures.append(f"{scene}: {message}")

        windows = [Window(window) for window in snapshot["windows"]]
        mains = [window for window in windows if window.data["main"]]
        if len(mains) != 1:
            fail("expected one visible main window")
            continue
        main = mains[0]
        if scene == "main-window":
            check_main(main, fail)
        if scene == "lower-controls" and snapshot["evidence"] != {"checkboxToggled": True, "atBottom": True}:
            fail("lower controls were not reached and toggled by the event driver")
        if scene == "input-editor" and snapshot["evidence"].get("focused") is not True:
            fail("input-editor action did not focus the table")
        if scene == "expanded-dropdown" and snapshot["evidence"].get("options", 0) < 2:
            fail("expanded dropdown did not show its option model")
        if scene.startswith("input-table-"):
            table_positions[scene] = check_table(main, scene, fail)
        page = scene.removeprefix("settings-")
        if scene.startswith("settings-") and snapshot["evidence"].get("settingsTab") != SETTINGS.index(page):
            fail("requested settings tab is not visible and ready")

        expected_dialog = scene in (surfaces - {"main-window", "input-editor"}) | {"run-to-frame"}
        popups = snapshot["popups"]
        if len(popups) != POPUP_SCENES.get(scene, int(expected_dialog)):
            fail("unexpected count of opened popups")
        expected_names = {"main-menu": ["toolsMenu"], "fast-forward-submenu": ["toolsMenu", "fastForwardMenu"]}
        if scene in expected_names and [popup["popupName"] for popup in popups] != expected_names[scene]:
            fail("opened popup does not match the requested menu")
        window_ids = {window.data["id"] for window in windows}
        for index, popup in enumerate(popups):
            if popup["window"] not in window_ids:
                fail(f"popup {index + 1} has no visible owning window")
            if popup["dialog"]:
                margin = 24 * main.scale - TOLERANCE
                if popup["w"] > main.bounds[2] - margin or popup["h"] > main.bounds[3] - margin:
                    fail(f"dialog exceeds its host minus 24px: {label(popup)}")
                if expected_dialog:
                    titles[scene] = popup["title"]
            if not contains(box(popup["visibleRect"]), box(popup)):
                fail(f"popup {index + 1} is clipped: {label(popup)}")
        if expected_dialog and not any(popup["dialog"] and popup["title"] for popup in popups):
            fail("the surface did not open a titled dialog")
        for window in windows:
            check_window(window, fail)
    before, after = (table_positions.get(f"input-table-{stage}") for stage in ("before", "after"))
    if before is not None and after is not None and after <= before + TOLERANCE:
        failures.append("input table did not scroll horizontally")
    dialog_titles = [title for scene, title in titles.items() if not scene.startswith("settings-")]
    if len(set(dialog_titles)) != len(dialog_titles):
        failures.append("different surface actions opened dialogs with the same title")
    length = len(failures)
    print(f"geometry {data['width']}x{data['height']}: {len(scenes)} scenes, {length} failures")
    for failure in dict.fromkeys(failures):
        print("  FAIL", failure)
    return not failures


def fixture_result(request, game, playhead, edits, revision, savestate_frames):
    # Native SingleInput keyboard (X11 keysyms), and four controllers' six axes.
    keys = [dict(type=0, which=ord(key), description=key.upper(), defaultDescription=key.upper())
            for key in "abcdefghijklmnopqrstuvwxyz"]
    keys[0].update(description="Custom Jump", defaultDescription="A")
    axes = [dict(type=16 + 2 * pad, which=index, description=f"Joy{pad + 1} {axis}")
            for pad in range(4) for index, axis in enumerate(("LX", "LY", "RX", "RY", "LT", "RT"))]
    columns = [column for pair in zip(keys, axes) for column in pair] + keys[len(axes):]
    frames = max(48, playhead)
    command = request["cmd"]
    if command == "inputs.range":
        start = request["start"]
        end = min(start + request["count"], frames)
        rows = [[row, -1, *(int((row + index // 2) % 7 != 3) if column["type"] == 0
                             else (-1234 - row * 3 - index // 2 if column["which"] < 4
                                   else 1234 + row * 3 + index // 2)
                             for index, column in enumerate(columns))] for row in range(start, end)]
        for row in rows:
            if row[0] in edits:
                row[2] = edits[row[0]]
        return {"rows": rows}
    if command == "editor.events.get":
        return {"frame": request["frame"], "events": [], "choices": {"0": keys}}
    choices = [dict(label=key["description"], binding=key["description"]) for key in keys]
    thresholds = [-1] * 10
    preferences = dict.fromkeys(("preventSavefiles", "virtualSteam", "warpMouse", "preventMouseWarp",
                                 "audioMute", "audioDisabled", "osd", "osdEncode", "openglSoft",
                                 "uncontrolledTime", "nativeEvents", "mainFirstThread", "nativeFileIO",
                                 "nativeInternet", "sigintUponLaunch", "loggingMainThread", "loggingTODO"), False)
    preferences.update(dict.fromkeys(("locale", "savestateSettings", "waitTimeout", "sleepHandling",
                                     "asyncEvents", "screenWidth", "screenHeight", "openglQuality",
                                     "loggingStatus", "loggingLevel", "gameSpecificTiming", "gameSpecificSync"), 0))
    preferences.update(cpuCores=1, timeTracking=thresholds, mouseSupport=True, controllers=4,
                       audioFrequency=48000, audioBitdepth=16, audioChannels=2, audioGain=1,
                       openalSoft=True, loggingCategories=[1] * 26, straceEvents="")
    return {
        "state": {"status": 2 if playhead >= 0 else 0, "frame": max(0, playhead),
                  "paused": True, "gamePath": game, "movieFrames": frames, "movieLoaded": True,
                  "editorRevision": revision, "savestateFrames": savestate_frames,
                  "forceSoftwareRendering": False, "muteAudio": False},
        "inputs.meta": {"frameCount": frames, "columns": columns},
        "inputs.available": {"inputs": columns},
        "inputs.mapping.get": {"groups": [[{"label": "Save State 1", "binding": "Shift+F1"},
                                          {"label": "Load State 1", "binding": "F1"},
                                          {"label": "Toggle Read/Write", "binding": ""}],
                                         choices, [], [], [], []]},
        "markers.list": {"markers": []},
        "movie.annotations.get": {"text": "Geometry fixture"},
        "movie.settings.get": {"author": "Geometry fixture", "mouseSupport": True, "controllers": 4,
                               "framerateNum": 60, "framerateDen": 1, "autoRestart": False,
                               "elapsedSec": 0, "elapsedNsec": 0, "realSec": 0, "realNsec": 0,
                               "timeTracking": thresholds},
        "editor.changeLog.get": {"actions": [], "index": 0},
        "controller.inputs.getAll": {"controllers": [{"buttons": 0, "axes": [0] * 6, "editable": False}
                                                     for _ in range(4)]},
        "controller.inputs.setVisible": {},
        "executable.options.get": {"workingDirectory": str(Path(game).parent), "libraryPath": "",
                                   "useProton": False, "protonPath": "", "environment": []},
        "settings.runtime.get": preferences,
        "settings.movie.get": {"onMovieEnd": 0, "autosave": False, "autosaveDelaySec": 0,
                               "autosaveFrames": 0, "autosaveCount": 0},
        "settings.paths.get": dict.fromkeys(("data", "movieBackup", "savestate"), ""),
        "encode.config.get": {"videoCodec": 0, "audioCodec": 0, "videoBitrate": 2000,
                              "audioBitrate": 128, "framerateNum": 60, "framerateDen": 1,
                              "width": 1280, "height": 720, "videoFilter": 0},
        "tools.ramWatch.list": {"rows": []},
        "editor.setVisible": {},
    }[command]


def serve_fixture(server, game, editor_controls):
    connection, _ = server.accept()
    playhead = -1
    edits = {}
    revision = 0
    savestate_frames = [-1] * 10
    savestate_frames[4] = savestate_frames[9] = 12344
    with connection, connection.makefile("rb") as stream:
        try:
            for line in stream:
                request = json.loads(line)
                response = {"id": request["id"]}
                event = None
                try:
                    if request["cmd"] == "control.runToFrame":
                        playhead = request["frame"]
                        editor_controls.append((request["cmd"], playhead))
                        response.update(ok=True, result={})
                    elif request["cmd"] in ("control.save", "control.load", "control.loadBranch"):
                        editor_controls.append((request["cmd"], request["slot"]))
                        if request["cmd"] == "control.save":
                            savestate_frames[request["slot"] - 1] = playhead
                        response.update(ok=True, result={})
                    elif request["cmd"] == "inputs.set":
                        assert request["column"] == 0 and request["type"] == 0 and request["which"] == ord("a")
                        alternate = request["alternateFrom"]
                        for row in range(request["frame"], request["last"] + 1):
                            edits[row] = request["value"] if alternate < 0 or (row - alternate) % 2 == 0 else 0
                        revision += 1
                        response.update(ok=True, result={})
                    elif request["cmd"] == "editor.frames" and request["op"] == "copy":
                        ranges = request.get("ranges") or [{"first": request["first"], "count": request["count"]}]
                        rows = [row for span in ranges for row in range(span["first"], span["first"] + span["count"])]
                        response.update(ok=True, result={"clipboard": "".join(f"|K{row + 97:x}|\n" for row in rows)})
                    elif request["cmd"] == "movie.save":
                        event = {"event": "alert", "text":
                                 ("A diagnostic with a long token " + "a" * 150 + "\n") * 40
                                 + "End of diagnostic"}
                        response.update(ok=True, result={})
                    elif request["cmd"] == "editor.frames" and request["op"] == "truncate":
                        response.update(ok=False, error="Fixture received an unexpected truncate")
                    else:
                        response.update(ok=True, result=fixture_result(request, game, playhead, edits, revision,
                                                                       savestate_frames))
                except KeyError:
                    response.update(ok=False, error=f"geometry fixture does not implement {request['cmd']}")
                if event:
                    connection.sendall(json.dumps(event).encode() + b"\n")
                connection.sendall(json.dumps(response).encode() + b"\n")
        except (BrokenPipeError, ConnectionResetError):
            return


def run(binary, directory):
    directory = directory.resolve()
    directory.mkdir(parents=True, exist_ok=True)
    game = str(Path(shutil.which("true")).resolve())
    okay = True
    selected_sizes = os.environ.get("TASUI_GEOMETRY_TEST_SIZES")
    for size in selected_sizes.split(",") if selected_sizes else SIZES:
        width, height = size.split("x")
        snapshot = directory / f"geometry-{size}.json"
        peer = directory / f"{size}.sock"
        config = directory / f"xdg-{size}"
        config.mkdir(exist_ok=True)
        snapshot.unlink(missing_ok=True)
        peer.unlink(missing_ok=True)
        environment = {key: value for key, value in os.environ.items() if not key.startswith("TASUI_")}
        environment.update(QT_QPA_PLATFORM="offscreen", QT_QPA_PLATFORMTHEME="",
                           QT_QUICK_BACKEND="software", XDG_CONFIG_HOME=str(config), XDG_DATA_HOME=str(config))
        editor_controls = []
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
            server.bind(str(peer))
            server.listen()
            thread = Thread(target=serve_fixture, args=(server, game, editor_controls), daemon=True)
            thread.start()
            try:
                result = subprocess.run([binary, width, height, str(snapshot), str(peer), game],
                                        env=environment, timeout=180, check=False)
            except subprocess.TimeoutExpired:
                print(f"geometry {size}: window did not finish its scenes in 180 seconds", file=sys.stderr)
                okay = False
                continue
            thread.join(timeout=1)
        if snapshot.is_file():
            okay = check(snapshot, size) and okay
        else:
            print(f"geometry {size}: no snapshot produced", file=sys.stderr)
            okay = False
        okay = result.returncode == 0 and okay
        expected_controls = [("control.runToFrame", frame) for frame in (47, 48, 122, 12345)]
        expected_controls += [("control.save", 5), ("control.load", 5), ("control.loadBranch", 10),
                              ("control.runToFrame", 12500)]
        if editor_controls != expected_controls:
            print(f"geometry {size}: expected editor controls {expected_controls}, got {editor_controls}", file=sys.stderr)
            okay = False
    return okay


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("snapshot", type=Path, nargs="?")
    parser.add_argument("--run", nargs=2, metavar=("BINARY", "ARTIFACT_DIR"))
    args = parser.parse_args()
    if args.run and not args.snapshot:
        sys.exit(not run(args.run[0], Path(args.run[1])))
    if args.snapshot and not args.run:
        sys.exit(not check(args.snapshot))
    parser.error("provide either a snapshot or --run BINARY ARTIFACT_DIR")
