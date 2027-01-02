"""Stage one isolated, simulator-only Emerald experiment. Never edits the checkout."""
import argparse
from bisect import bisect_left
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import uuid
import zlib

from build_region_check import profiles
from region_symbols import TOKENS, sources, references
from regions import EMERALD, HERE, inspect

ROOT = HERE.parents[1]
CODES = ("BPED", "BPEF", "BPES", "BPEI")


def load(code):
    return {int(k, 16): int(v, 16) for k, v in
            json.loads((HERE / "region_symbols.json").read_text())[code].items()}


def supplement(table, candidates, used):
    """Add unique local matches and closely bracketed Thumb callbacks."""
    points = {}
    for src, dst in candidates.items():
        a, b = int(src, 16), int(dst, 16)
        if not (0x08000204 < a < 0x081db000 and a & b & 1 and abs(a - b) < 0x4000):
            continue
        if a in table and table[a] != b:
            raise ValueError(f"Callback disagrees with public symbols at {src}")
        points[a] = b
    table.update(points)
    # Do not cascade estimates or cross a change of relocation.
    keys = sorted(points)
    for addr in used - table.keys():
        if not addr & 1:
            continue
        i = bisect_left(keys, addr)
        if 0 < i < len(keys):
            lo, hi = keys[i - 1:i + 1]
            if hi - lo <= 2048 and points[hi] - points[lo] == hi - lo:
                table[addr] = points[lo] + addr - lo


def mapping(code, data):
    if code not in CODES:
        raise ValueError("No preview for this edition")
    sha, groups, species, moves = profiles()[code]
    if (len(data) != 1 << 24 or data[0xac:0xb0] != code.encode() or
            hashlib.sha1(data).hexdigest() != sha):
        raise ValueError(f"Expected an unmodified {code} cartridge")
    report = inspect(data, json.loads((HERE / "region_reference.json").read_text()))
    if (report["code"] != code or not report["sameMapLayoutIDs"] or
            report["changedGrids"] or set(report["terrain"].values()) != {"same"}):
        raise ValueError("Review map and terrain differences before previewing this edition")
    table = load(code)
    for addr, offset in [(0x08486578, groups), (0x083185c8, species), (0x0831977c, moves)]:
        if table[addr] != 0x08000000 + offset:
            raise ValueError("Regional symbols disagree with cartridge profile")
    # Resolve tables from this exact cartridge. The checker report on disk is
    # never used as input. Supplement sparse editions only in the sandbox.
    for name, original in {"layouts": 0x08481dd4, "items": 0x085839a0,
                           "abilityNames": 0x0831b6db}.items():
        target = int(report["tables"][name], 16)
        if table.get(original, target) != target:
            raise ValueError(f"Inconsistent {name} address")
        table[original] = target
    if code in ("BPES", "BPEI"):
        before = len(table)
        supplement(table, report["callbackCandidates"], references(EMERALD))
        print(f"{len(table) - before} experimental callback addresses", file=sys.stderr)
    table[0x1f1c08fb] = zlib.crc32(data)
    table[0x45455042] = int.from_bytes(code.encode(), "little")
    return table


def rewrite(text, table):
    def replace(match):
        if match.lastgroup == "number":
            value = int(match[0], 16)
            if value in table and value != table[value]:
                literal = f"0x{table[value]:08x}"
                # C treats a trailing E followed by a sign as an exponent.
                if literal.endswith("e") and text[match.end():match.end()+1] in ("+", "-"):
                    return "(" + literal + ")"
                return literal
        return match[0]
    return TOKENS.sub(replace, text)


def change(path, old, new):
    text = path.read_text()
    if text.count(old) != 1:
        raise ValueError(f"Update preview for changed source in {path.name}")
    path.write_text(text.replace(old, new))


def stage(dest, code, table):
    dest.mkdir(parents=True, exist_ok=False)
    ios = dest / "ios"
    shutil.copytree(ROOT / "ios", ios, ignore=shutil.ignore_patterns(
        "*.xcodeproj", "Generated", "__pycache__", ".DS_Store"))
    package = ios / "Packages/Emerald"
    for path in sources(package):
        source = path.read_text()
        result = rewrite(source, table)
        if source != result:
            path.write_text(result)
    editions = profiles()
    change(package / "Sources/Session.swift", editions["BPEE"][0], editions[code][0])
    change(package / "Sources/Session.swift", "static let previewCode: String? = nil",
           f'static let previewCode: String? = "{code}"')
    # Only the staged simulator gets a direct launch entry point. The real
    # registry, downloaded pack identities and save slots stay untouched.
    change(ios / "Console/Library/Library.swift", "  static func importROM(",
           "  public static func importROM(")
    shutil.copyfile(HERE / "RegionPreview.swift.in", ios / "Console/Main.swift")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("code", choices=CODES)
    parser.add_argument("cartridge", type=Path)
    parser.add_argument("pack", type=Path)
    parser.add_argument("destination", type=Path, help="new empty workspace path")
    parser.add_argument("--device", required=True, help="booted simulator UDID")
    args = parser.parse_args()
    dest = args.destination.resolve()
    if dest.is_relative_to(ROOT / "ios"):
        parser.error("Choose a destination outside ios")
    if dest.is_relative_to(args.pack.resolve()):
        parser.error("Choose a destination outside the pack")
    if not (args.pack / "scene.json").is_file():
        parser.error("Expected a local unpacked Emerald pack")
    with args.cartridge.open("rb") as f:
        data = f.read((1 << 24) + 1)
    table = mapping(args.code, data)
    stage(dest, args.code, table)
    local = dest / ".local"
    local.mkdir()
    for name in ("iphonesimulator", "mgba-0.10.5"):
        (local / name).symlink_to((ROOT / ".local" / name).resolve(strict=True))
    bundle = "org.local.emeraldpreview." + args.code.lower()
    def run(*command):
        subprocess.run(command, cwd=dest, check=True)
    run(sys.executable, "-B", "ios/Console/build.py", "--independent",
        "--name", "Preview " + args.code, "--bundle-id", bundle)
    run("xcodebuild", "-quiet", "-jobs", "6", "-project", "ios/superdream.xcodeproj", "-scheme",
        "superdream", "-configuration", "Debug", "-destination",
        "generic/platform=iOS Simulator", "-derivedDataPath", dest / "dd",
        "COMPILER_INDEX_STORE_ENABLE=NO", "CODE_SIGNING_ALLOWED=NO", "build")
    sim = ("xcrun", "simctl")
    run(*sim, "install", args.device, dest / "dd/Build/Products/Debug-iphonesimulator/superdream.app")
    container = subprocess.check_output(
        [*sim, "get_app_container", args.device, bundle, "data"], text=True).strip()
    docs = Path(container) / "Documents"
    docs.mkdir(exist_ok=True)
    # Each install has a unique pack path. Never overwrite a running session.
    name = str(uuid.uuid4())
    run("cp", "-Rc", args.pack.resolve(), docs / name)
    (docs / "cart.gba").write_bytes(data)
    (docs / "preview.txt").write_text(name)
    run(*sim, "launch", "--terminate-running-process", args.device, bundle)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Preview failed: {error}")
