#!/usr/bin/env python3
"""Which WoW API that KART uses changed between two sets of Blizzard's own API docs.

    python3 tests/api_sweep.py LIVE OLD [ADDON]

LIVE and OLD are two Blizzard_APIDocumentationGenerated folders: the one of the live
client's FrameXML, and the one KART was written against (ketho.wow-api brings one).
ADDON is the addon folder, by default the one this file lies in.

It lists what KART uses and LIVE does not document, and every function, event and structure
whose description differs. A name match is a hint to read the code, not a finding.
Run by hand after a client patch. Not part of the suite or of CI.
"""
import collections
import pathlib
import re
import sys

SECTIONS = ("Functions", "Events", "Tables")


def read(path):
    return path.read_text(encoding="utf-8", errors="replace")


def parse(folder):
    """Section -> name -> description, whitespace and comments levelled."""
    docs = {section: {} for section in SECTIONS}
    files = sorted(pathlib.Path(folder).glob("*.lua"))
    if not files:
        sys.exit(f"no API docs in {folder}")
    for path in files:
        text = read(path)
        match = re.search(r'\n\tNamespace = "([^"]+)"', text)
        namespace = match.group(1) + "." if match else ""
        for section in SECTIONS:
            match = re.search(r"\n\t" + section + r" =\s*\n\t\{(.*?)\n\t\},", text, re.S)
            for block in re.findall(r"\n\t\t\{(.*?)\n\t\t\},", match.group(1), re.S) if match else ():
                key = "LiteralName" if section == "Events" else "Name"
                name = re.search(key + r' = "([^"]+)"', block).group(1)
                if section == "Functions":
                    name = namespace + name
                block = re.sub(r"Documentation = \{.*?\},", "", block, flags=re.S)
                docs[section][name] = re.sub(r"\s+", " ", block).strip()
    return docs


def used(addon, documented):
    """Function and event names in KART's own files -> the files they are in."""
    functions, events = collections.defaultdict(set), collections.defaultdict(set)
    for path in sorted([*addon.glob("*.lua"), *addon.glob("Libs/KA*/*.lua")]):
        name = str(path.relative_to(addon))
        text = re.sub(r"--[^\n]*", "", read(path))
        for call in re.findall(r"\b(C_[A-Za-z]+\.[A-Za-z]\w+)", text):
            functions[call].add(name)
        for call in re.findall(r"\b([A-Z][A-Za-z0-9]+)\s*\(", text):
            if call in documented:
                functions[call].add(name)
        for event in re.findall(r'"([A-Z][A-Z0-9]+(?:_[A-Z0-9]+)+)"', text):
            events[event].add(name)
    return functions, events


def report(title, names, old, live, where=None):
    print(f"\n== {title}")
    for name in sorted(names):
        print(f"  {name}  {', '.join(sorted(where[name])) if where else ''}".rstrip())
        print(f"    old {old.get(name, '-')[:500]}\n    new {live.get(name, '-')[:500]}")


def main(argv):
    if len(argv) not in (2, 3) or argv[0].startswith("-"):
        sys.exit(__doc__)
    live, old = parse(argv[0]), parse(argv[1])
    addon = pathlib.Path(argv[2]) if len(argv) == 3 else pathlib.Path(__file__).resolve().parent.parent
    functions, events = used(addon, {*live["Functions"], *old["Functions"]})

    def differs(names, section):
        return [n for n in names if old[section].get(n) != live[section].get(n)]

    report("functions not in LIVE", [n for n in functions if n not in live["Functions"]],
           old["Functions"], live["Functions"], functions)
    report("events not in LIVE", [n for n in events if n in old["Events"] and n not in live["Events"]],
           old["Events"], live["Events"], events)
    report("changed functions", [n for n in differs(functions, "Functions")
                                 if n in live["Functions"] and n in old["Functions"]],
           old["Functions"], live["Functions"], functions)
    report("changed events", [n for n in differs(events, "Events")
                              if n in live["Events"] and n in old["Events"]],
           old["Events"], live["Events"], events)
    types = set()
    for name in functions:
        both = live["Functions"].get(name, "") + old["Functions"].get(name, "")
        types.update(re.findall(r'(?:Type|InnerType) = "(\w+)"', both))
    report("changed structures of used functions", differs(types, "Tables"), old["Tables"], live["Tables"])


if __name__ == "__main__":
    main(sys.argv[1:])
