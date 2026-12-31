#!/usr/bin/env python3
"""Checks that every Norwegian interface string in the sources has an English translation.

Collects the keys passed to tr(...) / trf(...) and the string literals given to SwiftUI views
(Text, Button, Toggle, .help ...) and compares them with Resources/en.lproj/Localizable.strings.
Exits with status 1 when a key is missing, a translation is empty, the format specifiers differ,
or an interpolated literal is used where SwiftUI would localize it (use trf(...) instead).

Usage: check_localization.py [--list-missing]
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCES = ROOT / "Sources" / "LabelWorkshop"
TABLE = ROOT / "Resources" / "en.lproj" / "Localizable.strings"

LITERAL = r'"((?:[^"\\]|\\.)*)"'
EXPLICIT = re.compile(r"\btrf?\(\s*" + LITERAL)
VIEWS = re.compile(
    r"(?:\b(?:Text|Button|Toggle|Picker|Label|Menu|TextField|LabeledContent|Stepper|Section|Window|insertButton)\(\s*"
    r"|\.(?:help|navigationTitle|navigationSubtitle)\(\s*)" + LITERAL
)
ENTRY = re.compile(r"^\s*" + LITERAL + r"\s*=\s*" + LITERAL + r"\s*;\s*$")
SPECIFIER = re.compile(r"%(?:\d+\$)?(?:\.\d+)?(?:lld|ld|d|f|@)")
INTERPOLATION = re.compile(r"\\\((?:[^()]|\([^()]*\))*\)")


def unescape(text):
    return text.replace('\\"', '"').replace("\\n", "\n").replace("\\\\", "\\")


def load_table():
    table = {}
    for number, line in enumerate(TABLE.read_text(encoding="utf-8").splitlines(), 1):
        stripped = line.strip()
        if not stripped or stripped.startswith("/*") or stripped.startswith("//"):
            continue
        match = ENTRY.match(line)
        if not match:
            sys.exit(f"{TABLE.name}:{number}: cannot parse: {line}")
        key = unescape(match.group(1))
        if key in table:
            sys.exit(f"{TABLE.name}:{number}: duplicate key: {key}")
        table[key] = unescape(match.group(2))
    return table


def source_keys():
    keys = {}
    problems = []
    for path in sorted(SOURCES.glob("*.swift")):
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if line.lstrip().startswith("//"):
                continue
            where = f"{path.name}:{number}"
            for match in EXPLICIT.finditer(line):
                keys.setdefault(unescape(match.group(1)), where)
            for match in VIEWS.finditer(line):
                literal = match.group(1)
                if not re.search(r"[A-Za-zÆØÅæøå]", INTERPOLATION.sub("", literal)):
                    continue  # empty labels, numbers, pure interpolation
                if "\\(" in literal:
                    problems.append(f"{where}: interpolated literal, use trf(...): \"{literal}\"")
                    continue
                keys.setdefault(unescape(literal), where)
    return keys, problems


def main():
    table = load_table()
    keys, problems = source_keys()
    missing = [(key, where) for key, where in keys.items() if key not in table]
    if "--list-missing" in sys.argv:
        for key, _ in missing:
            escaped = key.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")
            print(f'"{escaped}" = "";')
        return 0
    problems += [f"{where}: no English translation for \"{key}\"" for key, where in missing]
    for key, value in table.items():
        if not value.strip():
            problems.append(f"{TABLE.name}: empty translation for \"{key}\"")
        if sorted(SPECIFIER.findall(key)) != sorted(SPECIFIER.findall(value)):
            problems.append(f"{TABLE.name}: format specifiers differ for \"{key}\"")
    for problem in problems:
        print("localization: " + problem, file=sys.stderr)
    if problems:
        return 1
    print(f"Localization OK: {len(keys)} source strings, {len(table)} English entries.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
