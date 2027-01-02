"""Exercise CheatCodeParser, CheatStore, and live mGBA cheat lifecycle."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

IOS = Path(__file__).resolve().parents[1]
LOCAL = IOS.parent / ".local"
CORE = LOCAL / "iphonesimulator"
KEY = "a1" * 20


def gb_cartridge(title: bytes):
    """MBC1 counter cartridge: A increments and saves 0xC000 to 0xA000; B increments RAM only."""
    rom = bytearray(0x8000)
    rom[0x100:0x108] = bytes.fromhex("00c35001 ceed6666")
    rom[0x134 : 0x134 + len(title)] = title
    rom[0x147:0x14A] = bytes([3, 0, 2])  # MBC1 + 8 KiB battery RAM
    code = bytes.fromhex(
        "f3 3e0a ea0000"  # Enable battery RAM.
        "2100c0 fa00a0 77 0600"  # counter = saved, held = 0
        "f044 fe90 20fa"  # Wait for VBlank.
        "3e10 e000 f000 f000 2f e603"  # Read A and B.
        "b8 280d 47 a7 2809"  # Continue only on a new press.
        "34 7e cb48 2003 ea00a0"  # counter += 1, and saved = counter unless B is down
        "f044 fe90 28fa 18d7"  # Wait for the next frame.
    )
    rom[0x150 : 0x150 + len(code)] = code
    for byte in rom[0x134:0x14D]:
        rom[0x14D] = (rom[0x14D] - byte - 1) & 255
    return bytes(rom)


def gba_cartridge(game_code: bytes):
    """Tiny GBA ROM: initializes EWRAM[0] = 0x11, mirrors EWRAM[0] -> SRAM[0], A sets 0x22."""
    rom = bytearray(0x400)
    rom[0x00:0x04] = bytes.fromhex("2e0000ea")  # b 0xC0
    rom[0xAC:0xB0] = game_code[:4]
    rom[0xB2] = 0x96
    instructions = [
        0xE3A00402,  # mov r0, #0x02000000 (EWRAM)
        0xE3A0140E,  # mov r1, #0x0E000000 (SRAM)
        0xE3A02404,  # mov r2, #0x04000000 (I/O)
        0xE2822F4C,  # add r2, r2, #0x130  (KEYINPUT)
        0xE3A03011,  # mov r3, #0x11
        0xE5C03000,  # strb r3, [r0]
        # loop:
        0xE1D240B0,  # ldrh r4, [r2]
        0xE3140001,  # tst r4, #1
        0x03A03022,  # moveq r3, #0x22
        0x05C03000,  # streqb r3, [r0]
        0xE5D05000,  # ldrb r5, [r0]
        0xE5C15000,  # strb r5, [r1]
        0xEAFFFFF8,  # b loop
    ]
    offset = 0xC0
    for word in instructions:
        rom[offset : offset + 4] = word.to_bytes(4, "little")
        offset += 4
    rom[0x100:0x10A] = b"SRAM_V110\0"
    return bytes(rom)


def simulator():
    listing = subprocess.check_output(
        ["xcrun", "simctl", "list", "devices", "available", "--json"]
    )
    devices = [
        device
        for runtime, group in json.loads(listing)["devices"].items()
        if "iOS" in runtime
        for device in group
    ]
    if not devices:
        raise unittest.SkipTest("No iOS simulator is installed")
    device = next((d for d in devices if d["state"] == "Booted"), devices[-1])
    subprocess.run(["xcrun", "simctl", "bootstatus", device["udid"], "-b"], check=True)
    return device["udid"]


class CheatStoreTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = tempfile.TemporaryDirectory()
        cls.probe = Path(cls.work.name) / "cheat-probe"
        subprocess.run(
            [
                "swiftc",
                "-module-cache-path",
                cls.probe.parent / "modules",
                IOS / "Platform/Engine/Cheats.swift",
                IOS / "Tests/CheatStoreProbe.swift",
                "-o",
                cls.probe,
            ],
            check=True,
        )

    @classmethod
    def tearDownClass(cls):
        cls.work.cleanup()

    def run_probe(self, *args):
        result = subprocess.run([self.probe, *args], text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result.stdout.strip()

    def test_code_parser_normalization_and_validation(self):
        self.assertEqual(self.run_probe("parser"), "parser-ok")

    def test_cheat_store_persistence_toggles_and_safety(self):
        with tempfile.TemporaryDirectory() as directory:
            self.assertEqual(self.run_probe("store", directory, KEY), "store-ok")


@unittest.skipUnless((CORE / "libmgba.a").is_file(), "Run ./setup simulator first")
class CheatCoreLifecycleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        work = tempfile.TemporaryDirectory()
        cls.addClassCleanup(work.cleanup)
        cls.work = Path(work.name)
        target = ["-target", "arm64-apple-ios18.0-simulator"]
        sdk = ["xcrun", "--sdk", "iphonesimulator"]
        core = IOS / "Platform/Core"
        include = [LOCAL / "mgba-0.10.5/include", CORE / "include"]
        subprocess.run(
            [*sdk, "clang", *target, "-O2", "-c", IOS / "Console/Core.c"]
            + [f"@{CORE / 'defines.rsp'}", "-o", cls.work / "core.o"]
            + [f"-I{path}" for path in (core, *include)],
            check=True,
        )
        subprocess.run(
            [*sdk, "swiftc", *target, "-I", core, "-module-name", "PlatformKit"]
            + ["-module-cache-path", cls.work / "modules"]
            + sorted((IOS / "Platform/Engine").glob("*.swift"))
            + [IOS / "Tests/CheatCoreProbe.swift", cls.work / "core.o", CORE / "libmgba.a"]
            + ["-framework", "CoreFoundation", "-lz", "-o", cls.work / "check"],
            check=True,
        )
        cls.device = simulator()

    def run_core_probe(self, mode, rom_a, rom_b):
        storage = Path(tempfile.mkdtemp(dir=self.work))
        result = subprocess.run(
            ["xcrun", "simctl", "spawn", self.device, self.work / "check"]
            + [mode, storage, rom_a, rom_b],
            text=True,
            capture_output=True,
            timeout=300,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result.stdout.strip()

    def test_gb_toggle_cartridge_switch_and_quick_resume(self):
        rom_a = self.work / "CartA.gb"
        rom_b = self.work / "CartB.gb"
        rom_a.write_bytes(gb_cartridge(b"CHEAT A"))
        rom_b.write_bytes(gb_cartridge(b"CHEAT B"))
        self.assertEqual(self.run_core_probe("gb-lifecycle", rom_a, rom_b), "gb-lifecycle-ok")

    def test_gba_toggle_cartridge_switch_and_quick_resume(self):
        rom_a = self.work / "CartA.gba"
        rom_b = self.work / "CartB.gba"
        rom_a.write_bytes(gba_cartridge(b"CHT1"))
        rom_b.write_bytes(gba_cartridge(b"CHT2"))
        self.assertEqual(self.run_core_probe("gba-lifecycle", rom_a, rom_b), "gba-lifecycle-ok")


if __name__ == "__main__":
    unittest.main()
