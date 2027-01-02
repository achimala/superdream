"""Offline Emerald compatibility probe. Writes only a JSON report to stdout."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import struct
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
EMERALD = HERE.parent / "Packages/Emerald"
BASE = 0x08000000
COUNTS = (57, 5, 5, 6, 7, 8, 9, 7, 7, 14, 8, 17, 10, 23, 13, 15, 15,
          2, 2, 2, 3, 1, 1, 1, 108, 61, 89, 2, 1, 13, 1, 1, 3, 1)
HEADER = {
    0x128: "frontPics", 0x12c: "backPics", 0x130: "palettes", 0x134: "shinyPalettes",
    0x138: "icons", 0x13c: "iconPaletteIDs", 0x140: "iconPalettes", 0x144: "speciesNames",
    0x148: "moveNames", 0x14c: "decorations", 0x1bc: "speciesInfo", 0x1c0: "abilityNames",
    0x1c4: "abilityDescriptions", 0x1c8: "items", 0x1cc: "moves",
    0x1d0: "ballGraphics", 0x1d4: "ballPalettes",
}


def address(offset):
    return f"0x{BASE + offset:08x}"


def terrain(data):
    with tempfile.TemporaryDirectory() as tmp:
        probe = Path(tmp) / "probe"
        subprocess.run(["swiftc", "-module-cache-path", tmp + "/cache", "-D", "EMERALD_PACKAGE",
                        *(EMERALD / (name + ".swift") for name in ("Cartridge", "Rules", "Terrain")),
                        HERE / "RegionProbe.swift", "-o", probe], check=True)
        return json.loads(subprocess.check_output([probe], input=data))


def world(data, groups, layouts):
    def word(i):
        return struct.unpack_from("<I", data, i)[0]

    def pointer(i):
        target = word(i) - BASE
        if not 0 <= target < len(data):
            raise ValueError(f"Invalid pointer at {address(i)}")
        return target

    tables = {name: address(pointer(i)) for i, name in HEADER.items()}
    tables.update(groups=address(groups), layouts=address(layouts))
    grids = []
    for i in range(441):
        layout = pointer(layouts + i * 4)
        width, height = word(layout), word(layout + 4)
        start = pointer(layout + 12)
        end = start + 2 * width * height
        if not width or not height or end > len(data):
            raise ValueError(f"Invalid grid for layout {i + 1}")
        grids.append(hashlib.sha256(data[layout:layout+8] + data[start:end]).hexdigest()[:32])

    topology = hashlib.sha256()
    for g, count in enumerate(COUNTS):
        group = pointer(groups + g * 4)
        for n in range(count):
            header = pointer(group + n * 4)
            index = struct.unpack_from("<H", data, header + 18)[0]
            if not 1 <= index <= 441 or pointer(header) != pointer(layouts + (index - 1) * 4):
                raise ValueError(f"Layout mismatch for map {g}.{n}")
            topology.update(struct.pack("<BBH", g, n, index))
    return tables, grids, topology.hexdigest()


def fingerprints(data):
    # Candidate Thumb entry points must occur as aligned function pointers.
    # Require a push including LR (0xb5xx). This deliberately misses leaf functions.
    # Mask offsets in BL pairs and relocated pointers in literal pools.
    # Keep unique windows only. Nothing here authorizes runtime dispatch.
    offsets = {w - BASE - 1 for (w,) in struct.iter_unpack("<I", data)
               if BASE + 0x204 < w < BASE + 0x300000 and w & 1 and data[w - BASE] == 0xb5}
    unique = {}
    for start in offsets:
        ins = list(struct.unpack_from("<16H", data, start))
        for i in range(15):
            if ins[i] & 0xf800 == 0xf000 and ins[i+1] & 0xf800 == 0xf800:
                ins[i:i+2] = [0xf000, 0xf800]
            elif (start + 2*i) % 4 == 0 and 0x800 <= ins[i+1] < 0x900:
                ins[i:i+2] = [0, 0x800]
        key = hashlib.sha256(struct.pack("<16H", *ins)).hexdigest()[:32]
        unique[key] = None if key in unique else address(start + 1)
    return {k: v for k, v in unique.items() if v}


def referenced():
    return {a.lower() for p in (EMERALD / "Sources").glob("*.[ch]")
            if p.name not in ("Edition.c", "EditionData.h")
            for a in re.findall(r"\b0x08[012][a-f0-9]{4}[13579bdf]\b", p.read_text(), re.I)}


def inspect(data, baseline):
    result = terrain(data)
    tables, grids, topology = world(data, result["groups"], result["layouts"])
    candidates = fingerprints(data)
    if baseline is None:
        if result["code"] != "BPEE" or "failed" in result["terrain"].values():
            raise ValueError("A complete English reference is required")
        used = referenced()
        return dict(grids=grids, topology=topology, terrain=result["terrain"],
                    fingerprints={k: v for k, v in candidates.items() if v in used})
    matches = {v: candidates[k] for k, v in baseline["fingerprints"].items() if k in candidates}
    return dict(
        schema=1, code=result["code"], tables=tables,
        tilesets={k: address(v) for k, v in result["banks"].items()},
        mapsChecked=sum(COUNTS), sameMapLayoutIDs=topology == baseline["topology"],
        gridsChecked=len(grids),
        changedGrids=[i+1 for i, v in enumerate(grids) if v != baseline["grids"][i]],
        terrain={k: "failed" if v == "failed" else "same" if v == baseline["terrain"][k]
                 else "changed" for k, v in result["terrain"].items()},
        callbackReferenceCount=len(baseline["fingerprints"]),
        callbackCandidateCount=len(matches), callbackCandidates=matches,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cartridge", type=Path)
    parser.add_argument("--reference", action="store_true", help="generate English comparison metadata")
    args = parser.parse_args()
    try:
        with args.cartridge.open("rb") as source:
            data = source.read((1 << 24) + 1)
        if len(data) != 1 << 24:
            raise ValueError("Expected an unzipped 16 MiB Emerald cartridge")
        baseline = None if args.reference else json.loads((HERE / "region_reference.json").read_text())
        print(json.dumps(inspect(data, baseline), indent=2, sort_keys=True))
    except (OSError, ValueError, subprocess.CalledProcessError, struct.error) as error:
        parser.exit(1, f"Region check failed: {error}\n")


if __name__ == "__main__":
    main()
