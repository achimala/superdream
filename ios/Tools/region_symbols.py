"""Build regional lookup tables from public symbol lists. No cartridge input."""
import argparse
from bisect import bisect_left
from collections import defaultdict
import json
from pathlib import Path
import re

from regions import EMERALD

# Match whole hexadecimal literals, including Swift digit separators. Never
# change comments, quoted strings, unrelated integer constants or RAM.
TOKENS = re.compile(r'//[^\n]*|/\*[\s\S]*?\*/|"(?:[^"\\]|\\.)*"|(?P<number>\b0[xX][0-9a-fA-F_]+)')


def sources(package):
    yield package / "LiveTerrain.swift"
    for path in sorted((package / "Sources").glob("*")):
        if path.name not in ("Edition.c", "EditionData.h") and path.suffix in (".swift", ".c", ".h"):
            yield path


def references(package):
    return {int(m[0], 16) for path in sources(package)
            for m in TOKENS.finditer(path.read_text()) if m.lastgroup == "number"
            and 0x08000204 <= int(m[0], 16) < 0x09000000}


def symbols(path, nm=False):
    values = defaultdict(set)
    for line in path.read_text().splitlines():
        p = line.split()
        if nm:
            if len(p) not in (3, 4) or p[-2] not in ("T", "t", "R", "r", "B", "b", "D", "d"):
                continue
        elif len(p) != 4 or p[1] not in ("l", "g"):
            continue
        if re.fullmatch("[0-9a-fA-F]{8}", p[0]) and re.fullmatch(r"[a-zA-Z_]\w*", p[-1]):
            values[p[-1]].add(int(p[0], 16))
    return {name: next(iter(v)) for name, v in values.items() if len(v) == 1}


def anchors(path, lang, english):
    # The language patch uses mixed-case symbol names. Reject case collisions.
    names = defaultdict(set)
    for name, addr in english.items():
        names[name.lower()].add(addr)
    result = {}
    for block in re.split(r"\n(?=\w)", path.read_text()):
        row = re.search(r"\n  " + lang + r": (0x\w+)", block)
        # One edition mislabels this storage task. Leave it to local matching.
        if block.startswith("ItemStorageMenuProcessInput:"):
            continue
        addresses = names[block.split(":")[0].lower()]
        if row and len(addresses) == 1:
            result[next(iter(addresses))] = int(row[1], 16)
    return result


def translate(used, pairs):
    result = {}
    for ptr in used:
        # Thumb function pointers have bit zero set. Event scripts and
        # strings can be at odd addresses and must match exactly.
        base = ptr & ~1 if ptr < 0x081db000 else ptr
        if base in pairs and 0x08000000 <= pairs[base] < 0x09000000:
            result[ptr] = pairs[base] + ptr - base
    return result


def build(english, patch, lang, target, used):
    known = anchors(patch, lang, english)
    pairs = {}
    if target:
        regional = symbols(target, True)
        # Earlier source trees used different labels for the same symbols.
        if lang == "F":
            regional.update(gSpeciesInfo=regional["gBaseStats"],
                            SpriteCB_WildMonAnimate=regional["SpriteCb_WildMonAnimate"],
                            ScriptContext_Enable=regional["EnableBothScriptContexts"],
                            CB2_InitInGameTrade=regional["CB2_InGameTrade"],
                            CB2_InGameTrade=regional["CB2_UpdateInGameTrade"])
        # Several modules define SpriteCB_Player. The credits rider
        # immediately precedes its rival in all three symbol listings.
        rider = regional["SpriteCB_Rival"] - 0xa8
        if not any(row.split() == [f"{rider:08x}", "000000a6", "t", "SpriteCB_Player"]
                   for row in target.read_text().splitlines()):
            raise ValueError(f"{lang}: missing credits rider")
        # Both menus use a file-local MainCB2. Disambiguate by the
        # adjacent named initializer and verify the function size.
        local = {(int(v[0], 16), int(v[1], 16)) for row in target.read_text().splitlines()
                 if len(v := row.split()) == 4 and v[-1] == "MainCB2"}
        for suffix, size in (("OptionMenu", 0x16), ("SummaryScreen", 0x1a)):
            name, init = "MainCB2_" + suffix, "CB2_Init" + suffix
            addr = regional[init] - (english[init] - english[name])
            if (addr, size) not in local:
                raise ValueError(f"{lang}: ambiguous {name}")
            regional[name] = addr
        for name in ("gMain", "gObjectEvents", "gMapHeader", "gPlayerAvatar",
                     "gSaveBlock1Ptr", "gBattleMons", "gTasks"):
            if english[name] != regional[name]:
                raise ValueError(f"Different RAM layout for {name}")
        choices = defaultdict(set)
        for name in english.keys() & regional.keys():
            choices[english[name]].add(regional[name])
        pairs = {a: next(iter(v)) for a, v in choices.items() if len(v) == 1}
        for name in ("CB2_Overworld", "Task_DrawFieldMessage", "Task_ShowStartMenu",
                     "gMapGroups", "gSpeciesNames", "gMoveNames"):
            addr = english[name]
            if pairs.get(addr) != known[addr]:
                raise ValueError(f"{lang}: {name} differs from independent reference")
        pairs[0x08176ee8] = rider
        # Some readers test a PC inside a script, or the last word of
        # a lookup table. Require adjacent labels to agree on the shift.
        labels = sorted(a for a in pairs if 0x08000204 <= a < 0x08900000)
        bases = {a & ~1 if a < 0x081db000 else a for a in used}
        for addr in bases - pairs.keys():
            i = bisect_left(labels, addr)
            if 0 < i < len(labels):
                lo, hi = labels[i - 1:i + 1]
                if (hi - lo <= (1024 if hi < 0x081db000 else 512) and hi - lo == pairs[hi] - pairs[lo]
                        and (hi < 0x082e8000 or lo >= 0x082f0000 and hi - lo <= 32)):
                    pairs[addr] = pairs[lo] + addr - lo
        # These English upper bounds fall in translated strings. Stop
        # berry script recognition at the first text and contest text at
        # the start of the next message.
        pairs[0x082745a0] = regional["BerryTree_Text_ItsSoftLoamySoil"]
        pairs[0x0827e3c2] = regional["gText_MonManagedToAvertGaze"]
        # Text lengths vary. Derive the wait marker from the localized
        # symbol size (one control prefix, one code and one terminator).
        prompt = "gText_WhichMoveToForget"
        for line in target.read_text().splitlines():
            words = line.split()
            if len(words) == 4 and words[-1] == prompt:
                pairs[english[prompt] + 31] = regional[prompt] + int(words[1], 16) - 3
    else:
        # Skip ambiguous and inconsistent community offsets. The full
        # source maps, when available, always take precedence.
        pairs = {a: b for a, b in known.items()
                 if a < 0x081db000 and abs(a - b) < 0x4000 or
                 a in (english["gMapGroups"], english["gSpeciesNames"], english["gMoveNames"])}
    return translate(used, pairs)


def header(profiles, fingerprints):
    print("// Generated by ios/Tools/region_symbols.py. Cartridge addresses only.")
    for code, table in profiles.items():
        print("static const Address " + code + "[] = {")
        for addr, dest in sorted(table.items()):
            print("    {0x" + addr + ", 0x" + dest + "},")
        print("};")
    print("static const Signature signatures[] = {")
    for digest, ptr in sorted(fingerprints.items()):
        data = ", ".join("0x" + digest[i:i+2] for i in range(0, 32, 2))
        print("    {{" + data + "}, " + ptr + "},")
    print("};")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("english", type=Path)
    parser.add_argument("patch", type=Path)
    parser.add_argument("--french", type=Path, required=True)
    parser.add_argument("--german", type=Path, required=True)
    args = parser.parse_args()
    used = references(EMERALD)
    en = symbols(args.english)
    profiles = {}
    for lang, nm in (("D", args.german), ("F", args.french), ("I", None), ("S", None)):
        table = build(en, args.patch, lang, nm, used)
        profiles["BPE" + lang] = {f"{a:08x}": f"{b:08x}" for a, b in sorted(table.items())}
    header(profiles, json.loads(Path(__file__).with_name("region_reference.json").read_text())["fingerprints"])
