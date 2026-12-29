#!/usr/bin/env python3
# Copyright (c) 2026 Ilia Bulychov
# SPDX-License-Identifier: GPL-3.0-only
"""Fails if any String Catalog lacks a translated value for one of the 7 languages (REQ-UI-12),
or if a string that counts something has no plural forms."""
import glob
import json
import re
import sys

LANGUAGES = ["uk", "pt-PT", "es", "fr", "de", "it"]  # en is the source language
SPEC = re.compile(r"%(?:\d+\$)?(?:lld|ld|d|@|f|s)")
# A number followed by a word ("%lld files", "%lld of its files") changes that word with the number.
COUNTS = re.compile(r"%(?:\d+\$)?lld (?!of %)[^\W\d_]")
NO_PLURAL = {
    "%@ · %lld copies of %@",  # a group of duplicates always has two or more
    "%lld of %lld start at login",  # the translations put both numbers after a colon
}
# Words that must not come back: macOS calls these things differently.
WRONG_WORDS = {"uk": re.compile(r"[Кк]ошик")}  # the Trash is «Смітник»
FORMS = {"uk": {"one", "few", "many", "other"}}  # every other language: one and other


def specifiers(text):
    """Format specifiers with positions stripped, sorted: '%1$@ / %2$lld' -> ['%@', '%lld']."""
    return sorted(re.sub(r"\d+\$", "", s) for s in SPEC.findall(text))


def values(localization, lang):
    """The localization's translated texts, or None if a text or a plural form is missing."""
    plural = localization.get("variations", {}).get("plural")
    if plural is not None:
        if not FORMS.get(lang, {"one", "other"}) <= plural.keys():
            return None
        units = [form.get("stringUnit") for form in plural.values()]
    else:
        units = [localization.get("stringUnit")]
    if not all(unit and unit.get("state") == "translated" and unit.get("value") for unit in units):
        return None
    return [unit["value"] for unit in units]


def problems_of(key, locs):
    counts = COUNTS.search(key) and key not in NO_PLURAL
    for lang in LANGUAGES + (["en"] if counts else []):
        localization = locs.get(lang, {})
        texts = values(localization, lang)
        if texts is None:
            yield f"'{key}' missing {lang}"
            continue
        if counts and "variations" not in localization:
            yield f"'{key}' [{lang}] has no plural forms"
        if any(specifiers(text) != specifiers(key) for text in texts):
            yield f"'{key}' [{lang}] format specifiers differ"
        if lang in WRONG_WORDS and any(WRONG_WORDS[lang].search(text) for text in texts):
            yield f"'{key}' [{lang}] uses a word macOS does not: {WRONG_WORDS[lang].pattern}"


def main():
    problems = []
    catalogs = glob.glob("macos/Sources/**/*.xcstrings", recursive=True)
    for path in catalogs:
        with open(path, encoding="utf-8") as handle:
            strings = json.load(handle)["strings"]
        for key, entry in strings.items():
            problems += [f"{path}: {problem}" for problem in problems_of(key, entry.get("localizations", {}))]
    for problem in problems:
        print(f"::error::{problem}")
    if problems:
        sys.exit(1)
    print(f"Localization: OK ({len(catalogs)} catalog(s), {len(LANGUAGES) + 1} languages)")


if __name__ == "__main__":
    main()
