#!/usr/bin/env python3
"""Check the source-keyed zh_CN catalog for QML, C++, and native display labels."""

import ast
import json
import re
import sys
import xml.etree.ElementTree as ET
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "translations/tasui_zh_CN.ts"
NATIVE_SOURCES = ROOT / "tests/translation_dynamic_sources.json"
INVENTORY = ROOT / "tests/native_ui_inventory.json"
DOUBLE_STRING = r'"(?:\\.|[^"\\])*"'
STRING = DOUBLE_STRING + r"|'(?:\\.|[^'\\])*'"
COMMENT_OR_STRING = re.compile(rf"{STRING}|//[^\n]*|/\*[\s\S]*?\*/")
QML_LITERAL = re.compile(
    rf"\b(?:qsTr\s*\(\s*|qsTranslate\s*\(\s*(?:{STRING})\s*,\s*)({STRING})"
)
CPP_LITERAL = re.compile(
    rf"\b(?:(?:tr|QT_TR_NOOP)\s*\(\s*|"
    rf"(?:(?:QCoreApplication|QGuiApplication|QApplication)::translate|QT_TRANSLATE_NOOP3?)"
    rf"\s*\(\s*{DOUBLE_STRING}\s*,\s*)({DOUBLE_STRING}(?:\s*{DOUBLE_STRING})*)"
)
PLACEHOLDER = re.compile(r"%L?(?:[1-9][0-9]?|n)")


def literal_sources(path, pattern):
    source = path.read_text(encoding="utf-8")
    # Ignore calls in comments without treating // or /* inside strings as comments.
    source = COMMENT_OR_STRING.sub(
        lambda match: " " if match.group().startswith("/") else match.group(), source
    )
    return {value for match in pattern.finditer(source)
            if (value := ast.literal_eval(f"({match.group(1)})"))}


def native_sources():
    vocabulary = json.loads(NATIVE_SOURCES.read_text(encoding="utf-8"))
    baseline = json.loads(INVENTORY.read_text(encoding="utf-8"))["baseline"]["revision"]
    if vocabulary["revision"] != baseline:
        raise ValueError("Refresh translation_dynamic_sources.json for the pinned libTAS revision")
    return (
        {source for group in vocabulary["required"].values() for source in group},
        {source for group in vocabulary["unchanged"].values() for source in group},
    )


def main():
    literals = set()
    for path in (ROOT / "src").rglob("*"):
        if path.suffix == ".qml":
            literals.update(literal_sources(path, QML_LITERAL))
        elif path.suffix in {".cpp", ".h"}:
            literals.update(literal_sources(path, CPP_LITERAL))

    dynamic, unchanged = native_sources()
    root = ET.parse(CATALOG).getroot()
    translations = {}
    for context in root.findall("context"):
        name = context.findtext("name", default="")
        for message in context.findall("message"):
            source = message.findtext("source", default="")
            node = message.find("translation")
            if not source or node is None or node.get("type") == "unfinished":
                continue
            text = "".join(node.itertext())
            if text:
                translations.setdefault(source, {}).setdefault(text, set()).add(name)

    missing = sorted(
        source for source in literals | dynamic
        if not any(text.strip() for text in translations.get(source, {}))
    )
    placeholder_errors = [
        (source, text)
        for source, variants in sorted(translations.items())
        for text in sorted(variants)
        if Counter(PLACEHOLDER.findall(source)) != Counter(PLACEHOLDER.findall(text))
    ]
    conflicts = [
        (source, variants) for source, variants in sorted(translations.items()) if len(variants) > 1
    ]
    changed_keys = [
        (source, text) for source in sorted(unchanged) for text in translations.get(source, {})
        if source != text
    ]

    if missing:
        print(f"Missing zh_CN translations ({len(missing)}):")
        for source in missing:
            print(f"  - {source}")
    if placeholder_errors:
        print(f"Placeholder mismatches ({len(placeholder_errors)}):")
        for source, translation in placeholder_errors:
            print(f"  - {source!r} -> {translation!r}")
    if conflicts:
        print(f"Conflicting source-keyed translations ({len(conflicts)}):")
        for source, variants in conflicts:
            for text, contexts in sorted(variants.items()):
                print(f"  - {source!r} -> {text!r} in {', '.join(sorted(contexts))}")
    if changed_keys:
        print(f"Key names to preserve ({len(changed_keys)}):")
        for source, translation in changed_keys:
            print(f"  - {source!r} -> {translation!r}")
    if missing or placeholder_errors or conflicts or changed_keys:
        return 1
    print(f"Translation catalog covers {len(literals)} literal and {len(dynamic)} dynamic "
          f"sources; placeholders and {len(unchanged)} key names preserved.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
