#!/usr/bin/env python3
# Copyright (c) 2026 Ilia Bulychov
# SPDX-License-Identifier: GPL-3.0-only
"""Fails if any String Catalog lacks a translated value for one of the 7 languages (REQ-UI-12)."""
import glob
import json
import re
import sys

LANGUAGES = ["uk", "pt-PT", "es", "fr", "de", "it"]  # en is the source language
SPEC = re.compile(r"%(?:\d+\$)?(?:lld|ld|d|@|f|s)")


def specifiers(text):
    """Format specifiers with positions stripped, sorted: '%1$@ / %2$lld' -> ['%@', '%lld']."""
    return sorted(re.sub(r"\d+\$", "", s) for s in SPEC.findall(text))


def main():
    problems = []
    catalogs = glob.glob("macos/Sources/**/*.xcstrings", recursive=True)
    for path in catalogs:
        with open(path, encoding="utf-8") as handle:
            strings = json.load(handle)["strings"]
        for key, entry in strings.items():
            locs = entry.get("localizations", {})
            for lang in LANGUAGES:
                unit = locs.get(lang, {}).get("stringUnit")
                if not unit or unit.get("state") != "translated" or not unit.get("value"):
                    problems.append(f"{path}: '{key}' missing {lang}")
                elif specifiers(unit["value"]) != specifiers(key):
                    problems.append(f"{path}: '{key}' [{lang}] format specifiers differ")
    for problem in problems:
        print(f"::error::{problem}")
    if problems:
        sys.exit(1)
    print(f"Localization: OK ({len(catalogs)} catalog(s), {len(LANGUAGES) + 1} languages)")


if __name__ == "__main__":
    main()
