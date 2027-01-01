"""Fetch the pinned dependencies, build the emulator core and the desktop console."""

import argparse
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import tarfile
import tempfile
import urllib.request
from pathlib import Path

# Keep the path as it was typed. A short junction or drive letter to a deep
# checkout must stay short, since Windows limits a path to 260 characters.
ROOT = Path(os.path.abspath(__file__)).parents[1]
LOCAL = ROOT / ".local"
WORK = LOCAL / "desktop"
DEPS = WORK / "deps"
WINDOWS = platform.system() == "Windows"

# The emulator archive and digest match ios/Tools/mgba.sh, so both hosts
# build the same core from the same download.
SOURCE = WORK / "mgba-0.10.5"
MGBA = (
    "https://codeload.github.com/mgba-emu/mgba/tar.gz/refs/tags/0.10.5",
    "91d6fbd32abcbdf030d58d3f562de25ebbc9d56040d513ff8e5c19bee9dacf14",
)
IMGUI = (
    "https://codeload.github.com/ocornut/imgui/tar.gz/refs/tags/v1.93.1",
    "ab054563b427b32d3096a1bd975813d355aaabecfeb537f13cfda9d1dedfe2af",
)
JSON = (
    "https://github.com/nlohmann/json/releases/download/v3.12.0/json.hpp",
    "aaf127c04cb31c406e5b04a63f1ae89369fccde6d8fa7cdda1ed4f32dfc5de63",
)
STB_IMAGE = (
    "https://raw.githubusercontent.com/nothings/stb/"
    "21866938dc8288aec83f31bb02e655a0d3847cd7/stb_image.h",
    "dfc2aadda6295f67f677587773f25e5bf8c8ad427ed0db7c518525c91e72e020",
)
BROTLI = (
    "https://codeload.github.com/google/brotli/tar.gz/refs/tags/v1.2.1",
    "98d35d11a78dc453aebb7d10c3748f3f73ff78c8267c0dc697b8631f67bf7e8f",
)
# Windows only. Other systems use the SDL3 their package manager provides.
SDL = (
    "https://github.com/libsdl-org/SDL/releases/download/release-3.4.22/"
    "SDL3-devel-3.4.22-mingw.tar.gz",
    "ae41d22d9ce52214e9d691415caaa1205d9e3eedd0a903a87b0202dba73975c0",
)


def fetch(pin, target):
    url, digest = pin
    if not target.exists():
        target.parent.mkdir(parents=True, exist_ok=True)
        print(f"Downloading {url}")
        part = target.with_name(target.name + ".part")
        with urllib.request.urlopen(url) as source, part.open("wb") as out:
            shutil.copyfileobj(source, out)
        part.replace(target)
    found = hashlib.sha256(target.read_bytes()).hexdigest()
    if found != digest:
        target.unlink()
        sys.exit(f"{target.name} does not match its pinned SHA-256. Nothing was unpacked.")
    return target


def unpack(archive, folder, inner, skip=()):
    """Extract one top-level directory of a verified archive as `folder`."""
    if folder.exists():
        return
    with tempfile.TemporaryDirectory(dir=folder.parent) as scratch:
        with tarfile.open(archive) as tar:
            wanted = [m for m in tar.getmembers()
                      if not any(m.name.startswith(f"{inner}/{part}/") for part in skip)]
            tar.extractall(scratch, members=wanted, filter="data")
        (Path(scratch) / inner).replace(folder)


def run(*command, **options):
    print(" ".join(str(part) for part in command))
    subprocess.run([str(part) for part in command], check=True, **options)


def tools():
    for tool in ("cmake",):
        if not shutil.which(tool):
            sys.exit(f"Missing {tool}. See desktop/README.md.")
    cc = os.environ.get("CC") or next((c for c in ("clang", "gcc", "cc") if shutil.which(c)), None)
    cxx = os.environ.get("CXX") or next(
        (c for c in ("clang++", "g++", "c++") if shutil.which(c)), None
    )
    if not cc or not cxx:
        sys.exit("Missing a C and C++ compiler. See desktop/README.md.")
    if shutil.which("ninja"):
        generator = "Ninja"
    else:
        generator = "MinGW Makefiles" if WINDOWS else "Unix Makefiles"
    return cc, cxx, generator


def dependencies():
    LOCAL.mkdir(exist_ok=True)
    DEPS.mkdir(parents=True, exist_ok=True)
    # The recorded test footage is not part of the library and nests deeply.
    unpack(fetch(MGBA, LOCAL / "core.tgz"), SOURCE, "mgba-0.10.5", skip=("cinema",))
    unpack(fetch(IMGUI, DEPS / "imgui-1.93.1.tar.gz"), DEPS / "imgui", "imgui-1.93.1")
    fetch(JSON, DEPS / "json" / "nlohmann" / "json.hpp")
    fetch(STB_IMAGE, DEPS / "stb" / "stb_image.h")
    unpack(fetch(BROTLI, DEPS / "brotli-1.2.1.tar.gz"), DEPS / "brotli", "brotli-1.2.1",
           skip=("tests", "research", "java", "js", "go", "python", "csharp", "docs"))
    if WINDOWS:
        unpack(fetch(SDL, DEPS / "SDL3-devel-3.4.22-mingw.tar.gz"), DEPS / "SDL3", "SDL3-3.4.22")


def core(cc, cxx, generator):
    """The same static library the iOS build links, compiled for this computer."""
    out = WORK / "mgba"
    run(
        "cmake", "-S", SOURCE, "-B", out, "-G", generator,
        "-DCMAKE_POLICY_VERSION_MINIMUM=3.5", f"-DCMAKE_C_COMPILER={cc}",
        f"-DCMAKE_CXX_COMPILER={cxx}", "-DLIBMGBA_ONLY=ON", "-DBUILD_STATIC=ON",
        "-DBUILD_SHARED=OFF", "-DCMAKE_BUILD_TYPE=Release", "-Wno-dev",
    )
    run("cmake", "--build", out, "--target", "mgba", "--parallel")
    # The driver must see the core's headers exactly as the core was compiled.
    for listing, prefix in ((out / "build.ninja", "DEFINES = "),
                            (out / "CMakeFiles/mgba.dir/flags.make", "C_DEFINES = ")):
        if listing.exists():
            for line in listing.read_text(encoding="utf-8", errors="replace").splitlines():
                if line.strip().startswith(prefix):
                    defines = line.strip()[len(prefix):]
                    (out / "defines.rsp").write_text(defines + "\n", encoding="utf-8")
                    return out, defines
    sys.exit("Could not read the core's compile definitions.")


def console(cc, cxx, generator, mgba, defines, args):
    out = WORK / "build"
    command = [
        "cmake", "-S", ROOT / "desktop", "-B", out, "-G", generator,
        f"-DCMAKE_C_COMPILER={cc}", f"-DCMAKE_CXX_COMPILER={cxx}", "-DCMAKE_BUILD_TYPE=Release",
        f"-DDEPS={DEPS.as_posix()}", f"-DMGBA_SOURCE={SOURCE.as_posix()}",
        f"-DMGBA_BUILD={mgba.as_posix()}", f"-DMGBA_DEFINES={defines}",
        f"-DINDEPENDENT={'ON' if args.independent else 'OFF'}",
    ]
    if args.name:
        command.append(f"-DAPP_NAME={args.name}")
    if WINDOWS:
        command.append(f"-DCMAKE_PREFIX_PATH={(DEPS / 'SDL3' / 'x86_64-w64-mingw32').as_posix()}")
    run(*command)
    run("cmake", "--build", out, "--parallel")
    handheld(out / "shell")
    name = args.name or ("Console" if args.independent else "superdream")
    print(f"\nBuilt {out / (name + ('.exe' if WINDOWS else ''))}")


def handheld(target):
    """Convert the photographed handheld for the forms a desktop window uses."""
    try:
        import pillow_heif
        from PIL import Image
    except ImportError:
        print("Left out the handheld artwork. To include it, run "
              "`python -m pip install pillow-heif` and this script again.")
        return
    pillow_heif.register_heif_opener()
    source = ROOT / "ios/Console/Hardware/deck"
    forms = json.loads((source / "deck.json").read_text(encoding="utf-8"))
    names = ("wide", "short", "duo")
    for name in names:
        for photo in sorted((source / name).iterdir()):
            png = target / name / (photo.stem + ".png")
            if png.exists() and png.stat().st_mtime >= photo.stat().st_mtime:
                continue
            png.parent.mkdir(parents=True, exist_ok=True)
            if photo.suffix == ".png":
                shutil.copyfile(photo, png)
            else:
                Image.open(photo).save(png, compress_level=3)
    (target / "deck.json").write_text(json.dumps({n: forms[n] for n in names}), encoding="utf-8")
    print(f"Handheld artwork is in {target}")


def sample():
    """The Sunseed cartridge and its Garden graphics pack, as ./setup sample makes them."""
    fixture = ROOT / "ios/Packages/Grove/fixture.py"
    if not fixture.exists():
        sys.exit("The sample needs the example package.")
    out = WORK / "sample"
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)
    # Work in the system's temporary folder: the fixture nests deeply, and a
    # Windows path can only be 260 characters long.
    with tempfile.TemporaryDirectory() as scratch:
        game = Path(scratch) / "game"
        rev = subprocess.run(
            [sys.executable, "-B", fixture, game], check=True, capture_output=True, text=True
        ).stdout.strip()
        data = game / "Library" / "Application Support"
        generation = next((data / "Packs" / rev / "generations").iterdir())
        pack = Path(scratch) / "Garden.prismpack"
        subprocess.run(
            [sys.executable, "-B", ROOT / "ios/Tools/prism_pack.py", "base", generation, pack,
             "--revision", rev, "--rights", ROOT / "ios/Packages/Grove/rights.json"],
            check=True, capture_output=True,
        )
        shutil.copy(data / "Games" / f"{rev}.gba", out / "Sunseed.gba")
        shutil.copy(pack, out / "Garden.prismpack")
        shutil.copy(ROOT / "ios/Packages/Grove/LICENSE", out / "LICENSE")
    print(out / "Sunseed.gba")
    print(out / "Garden.prismpack")


def pack(*arguments):
    subprocess.run([sys.executable, "-B", ROOT / "ios/Tools/prism_pack.py", *arguments],
                   check=True, capture_output=True)


def counter_cartridge():
    """A Game Boy program that counts presses of A and keeps the count in battery RAM.

    Every press is an in-game save, which is what the resume checks need. The
    count is mirrored at C000 so a check can read it from the running game.
    """
    code, labels, jumps = bytearray(), {}, []

    def emit(*values):
        code.extend(values)

    def label(name):
        labels[name] = len(code)

    def jump(opcode, name):
        emit(opcode, 0)
        jumps.append((len(code) - 1, name))

    emit(0xF3)                          # di
    emit(0x3E, 0x0A, 0xEA, 0x00, 0x00)  # enable cartridge RAM
    emit(0xFA, 0x00, 0xA0)              # ld a,(A000)
    emit(0xFE, 0xFF)                    # fresh battery RAM may read FF
    jump(0x20, "keep")                  # jr nz
    emit(0xAF)                          # xor a
    label("keep")
    emit(0x4F, 0xEA, 0x00, 0xC0)        # ld c,a ; ld (C000),a
    emit(0x06, 0x01)                    # ld b,1: A was up
    label("frame")
    label("until")
    emit(0xFA, 0x44, 0xFF, 0xFE, 144)   # wait for line 144
    jump(0x20, "until")
    label("while")
    emit(0xFA, 0x44, 0xFF, 0xFE, 144)   # and for it to pass
    jump(0x28, "while")
    emit(0x3E, 0x10, 0xEA, 0x00, 0xFF)  # select the action buttons
    emit(0xFA, 0x00, 0xFF, 0xFA, 0x00, 0xFF, 0xE6, 0x01)  # bit 0 clear: A is down
    emit(0x57, 0xB7)                    # ld d,a ; or a
    jump(0x20, "store")                 # up now
    emit(0x78, 0xB7)                    # ld a,b ; or a
    jump(0x28, "store")                 # already down last frame
    emit(0x0C, 0x79, 0xEA, 0x00, 0xA0, 0xEA, 0x00, 0xC0)  # count, save, mirror
    label("store")
    emit(0x42)                          # ld b,d
    jump(0x18, "frame")
    for at, name in jumps:
        code[at] = (labels[name] - (at + 1)) & 0xFF
    rom = bytearray(32768)
    rom[0x100:0x104] = bytes([0x00, 0xC3, 0x50, 0x01])  # nop ; jp 0150
    rom[0x104:0x108] = bytes([0xCE, 0xED, 0x66, 0x66])  # the bytes the core recognises
    rom[0x134:0x13B] = b"COUNTER"
    rom[0x147:0x14A] = bytes([0x03, 0x00, 0x02])        # MBC1 with battery RAM, 32 KiB, 8 KiB
    rom[0x150:0x150 + len(code)] = code
    return bytes(rom)


def check():
    """Run the headless checks against freshly made cartridges and packs."""
    program = WORK / "build" / ("checks.exe" if WINDOWS else "checks")
    if not program.exists():
        sys.exit("Build first: python desktop/setup.py")
    sample()
    rev = "a3a4f2622911c92a6205336ffcbb578005060fe7"
    with tempfile.TemporaryDirectory() as scratch:
        inputs = Path(scratch) / "inputs"
        shutil.copytree(WORK / "sample", inputs)
        (inputs / "not-a-game.gba").write_bytes(b"This is not a cartridge. " * 40)
        (inputs / "counter.gb").write_bytes(counter_cartridge())
        # The colours from ios/Tools/PACKS.md, as a base and as a personal pack.
        garden = inputs / "garden"
        pack("extract", inputs / "Garden.prismpack", garden)
        shutil.copy(garden / "flowers.json", inputs / "flowers.json")
        mine = inputs / "mine"
        mine.mkdir()
        (mine / "flowers.json").write_bytes(b'{"version":1,"petals":12003244,"heart":3369727}')
        pack("overlay", mine, inputs / "colors.prismpack", "--revision", rev,
             "--base", inputs / "Garden.prismpack")
        damaged = bytearray((inputs / "Garden.prismpack").read_bytes())
        damaged[-5] ^= 1
        (inputs / "damaged.prismpack").write_bytes(damaged)
        # A synthetic mesh over two 4 MiB blocks, for the compact format.
        world = inputs / "scene" / "world"
        world.mkdir(parents=True)
        mesh = bytearray()
        for i in range(250_000):
            mesh += (i * 7 & 0xffff).to_bytes(2, "little") * 3 + bytes((i * k) & 255 for k in range(14))
        (world / "scene.bin").write_bytes(mesh + b"tail")
        (world / "notes.json").write_bytes(b'{"about":"synthetic test mesh"}')
        other = "00000000000000000000000000000000000000a1"
        pack("base", inputs / "scene", inputs / "scene.prismpack", "--revision", other)
        arguments = [program, inputs, Path(scratch) / "work"]
        try:
            import brotli  # noqa: F401
            import numpy  # noqa: F401
            pack("compact", inputs / "scene.prismpack", inputs / "scene.dreampack",
                 "--mesh", "world/scene.bin")
            arguments.append("--compact")
        except ImportError:
            pass
        result = subprocess.run([str(a) for a in arguments])
    sys.exit(result.returncode)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("target", nargs="?", default="build", choices=("build", "sample", "check"))
    p.add_argument("--independent", action="store_true",
                   help="use the neutral name, as TRADEMARKS.md asks of forks")
    p.add_argument("--name", help="your own window title and data folder name")
    args = p.parse_args()
    if args.target == "sample":
        return sample()
    if args.target == "check":
        return check()
    cc, cxx, generator = tools()
    dependencies()
    mgba, defines = core(cc, cxx, generator)
    console(cc, cxx, generator, mgba, defines, args)


if __name__ == "__main__":
    main()
