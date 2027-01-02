#!/usr/bin/env python3
"""SettingsIndex.js against the QML: each entry has its page and row, each fixed row its entry."""

import os
import re
import sys

here = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "config", "quickshell", "skein")
ROWS = {"ActionRow", "ButtonRow", "CheckRow", "ComboRow", "EditableRow", "InfoRow", "SettingsRow",
        "SliderRow", "SwitchRow", "TextInputRow"}
# Rows that only say how things are
STATUS = {"Empty", "Limits", "No agent is installed", "No devices found", "Nothing kept in the dock yet",
          "Usage", "Usage is not available"}
# The names in Skein.tools, which can hide a row
NEEDS = {"", "ai", "dock", "fd", "ffmpeg", "flatpak", "localsend", "recorder", "tesseract", "tmux"}
# Rows made from a list in the page: (page, section) -> the property and how a label looks in it
DATA = {("advanced", "Your own files"): ("files", r'\blabel: "([^"]+)"'),
        ("system", "Help"): ("help", r'\["([^"]+)", "http')}
TOKEN = re.compile(r'"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'|`(?:\\.|[^`\\])*`|//[^\n]*|[{}]')


def read(name):
    with open(os.path.join(here, name), encoding="utf-8") as file:
        return file.read()


def rows(text):
    """(section title, the row's own label expression) for every row of a page."""
    stack, found = [], []
    last = 0
    for token in TOKEN.finditer(text):
        if token[0] not in "{}":
            continue
        if stack:
            stack[-1]["own"] += text[last:token.start()]
        last = token.end()
        if token[0] == "{":
            name = re.search(r"(\w+)\s*$", text[max(0, token.start() - 60):token.start()])
            stack.append({"type": name[1] if name else "", "own": ""})
        elif stack:
            block = stack.pop()
            label = re.search(r"^\s*label: (.+)$", block["own"], re.M)
            if block["type"] in ROWS and label:
                section = next((b for b in reversed(stack) if b["type"] == "SettingsSection"), None)
                title = re.search(r'^\s*title: "([^"]*)"', section["own"], re.M) if section else None
                found.append((title[1] if title else "", label[1].strip()))
    return found


entry = re.compile(r'\{page: "(\w*)", section: "([^"]*)", label: "([^"]*)", words: "([^"]*)", needs: "([^"]*)"\}')
index = read("SettingsIndex.js")
entries = entry.findall(index)
head, body = index.split("var entries", 1)
problems = []
if len(entries) != body.count("page:"):
    problems.append("an entry is not in the agreed shape")
pages = re.findall(r'^\s*key: "(\w+)"', read("Settings.qml"), re.M)
settings = read("Settings.qml")
listed = settings.split("readonly property var pages:", 1)[1].split("readonly property var oldNames", 1)[0]
sidebar = [key for key, rest in re.findall(r'\{\s*key: "(\w+)",([^{}]*)\}', listed) if "parent:" not in rest or key == "dock"]
named = re.findall(r'\{page: "(\w+)", label: "[^"]+", words: "[^"]*"\}', head)
if sorted(named) != sorted(sidebar):
    problems.append(f"the pages differ from Settings.qml: {sorted(set(named) ^ set(sidebar))}")
found = {}
for page in pages:
    text = read(f"{page.capitalize()}Page.qml")
    found[page] = rows(text)
    for (key, section), (name, pattern) in DATA.items():
        if key == page:
            block = re.search(rf"property var {name}\b.*?(?:\n  \]|\]\.filter[^\n]*)", text, re.S)
            found[page] += [(section, f'"{label}"') for label in re.findall(pattern, block[0] if block else "")]

advanced = [page == "advanced" for page, *_ in entries]
if advanced != sorted(advanced):
    problems.append("the entries of the advanced page come last")
seen = set()
for page, section, label, words, needs in entries:
    name = f"{page} / {section} / {label}"
    if (page, section, label) in seen:
        problems.append(f"{name}: listed twice")
    seen.add((page, section, label))
    if page not in found:
        problems.append(f"{name}: no such page")
    elif not any(f'"{label}"' in expr and section in ("", title) for title, expr in found[page]):
        problems.append(f"{name}: no such row")
    if words != words.lower():
        problems.append(f"{name}: words are written in lower case")
    if needs not in NEEDS:
        problems.append(f"{name}: needs {needs!r} would hide it")
    if page == "dock" and needs != ("" if label == "Show dock" else "dock"):
        problems.append(f"{name}: only Show dock is offered while the Dock is off")

for page, list_ in found.items():
    for title, expr in list_:
        literal = re.fullmatch(r'"([^"]*)"', expr)
        if not literal or literal[1] in STATUS:
            continue
        if not any(p == page and l == literal[1] and s in ("", title) for p, s, l, _, _ in entries):
            problems.append(f"{page} / {title} / {literal[1]}: not in SettingsIndex.js")

for problem in problems:
    print(f"  {problem}", file=sys.stderr)
print(f"  {len(entries)} settings rows")
sys.exit(1 if problems else 0)
