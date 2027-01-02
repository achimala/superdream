"""Build a single offline HTML file from the same metadata as the Mac probe."""
import json
import re
from regions import EMERALD, HERE, COUNTS, HEADER


def profiles():
    source = (EMERALD / "Cartridge.swift").read_text()
    profiles = {}
    for code, sha1, groups, species, moves in re.findall(
        r'"(BPE[A-Z])": \("([a-f0-9]{40})", (0x\w+), (0x\w+), (0x\w+)\)', source
    ):
        profiles[code] = [sha1, int(groups, 16), int(species, 16), int(moves, 16)]
    if set(profiles) != {"BPE" + lang for lang in "ESFDIJ"}:
        raise ValueError("Expected all six regional profiles")
    return profiles


def build():
    releases = profiles()
    reference = json.loads((HERE / "region_reference.json").read_text())
    del reference["terrain"]
    data = dict(profiles=releases, header=HEADER, counts=COUNTS, reference=reference)
    template = (HERE / "region_probe.html.in").read_text()
    return template.replace("__METADATA__", json.dumps(data, separators=(",", ":")).replace("<", r"\u003c"))


if __name__ == "__main__":
    print(build())
