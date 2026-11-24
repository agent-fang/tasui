#!/usr/bin/env python3
"""Check that every statically extractable QML qsTr source has a zh_CN entry."""

import json
import re
import sys
import xml.etree.ElementTree as ET
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "translations/tasui_zh_CN.ts"
QS_TR = re.compile(r'\bqsTr\s*\(\s*("(?:\\.|[^"\\])*")')
PLACEHOLDER = re.compile(r"%\d+|%n")


def main():
    sources = set()
    for path in (ROOT / "src").rglob("*.qml"):
        text = path.read_text(encoding="utf-8")
        for match in QS_TR.finditer(text):
            sources.add(json.loads(match.group(1)))

    root = ET.parse(CATALOG).getroot()
    translations = {}
    for message in root.findall(".//message"):
        source = message.findtext("source", default="")
        translation_node = message.find("translation")
        if translation_node is None or translation_node.get("type") == "unfinished":
            continue
        translation = "".join(translation_node.itertext()).strip()
        if source and translation:
            translations[source] = translation

    missing = sorted(sources - translations.keys())
    placeholder_errors = []
    for source in sorted(sources & translations.keys()):
        expected = Counter(PLACEHOLDER.findall(source))
        actual = Counter(PLACEHOLDER.findall(translations[source]))
        if expected != actual:
            placeholder_errors.append((source, translations[source]))

    if missing:
        print(f"Missing zh_CN translations ({len(missing)}):")
        for source in missing:
            print(f"  - {source}")
    if placeholder_errors:
        print(f"Placeholder mismatches ({len(placeholder_errors)}):")
        for source, translation in placeholder_errors:
            print(f"  - {source!r} -> {translation!r}")
    if missing or placeholder_errors:
        return 1
    print(f"Translation catalog covers {len(sources)} QML source strings; placeholders preserved.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
