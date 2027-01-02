"""Run Emerald's ROM-free package probes under the existing unittest discovery."""
from pathlib import Path
import subprocess
import tempfile
import unittest

IOS = Path(__file__).resolve().parents[1]
PACKAGE = IOS / "Packages" / "Emerald"


@unittest.skipUnless(PACKAGE.is_dir(), "Emerald is absent from this edition")
class EmeraldTests(unittest.TestCase):
    def probe(self, *command):
        with tempfile.TemporaryDirectory() as work:
            exe = Path(work) / "probe"
            if command[0] == "clang":
                command = (*command, "Sources/Edition.c")
            subprocess.run([*command, "-o", exe], cwd=PACKAGE, check=True)
            subprocess.run([exe], cwd=work, check=True)

    def test_ending(self):
        self.probe("clang", "-O2", "-ISources", "-I../../Platform/Core",
                   "Tests/Ending.c", "Sources/HallOfFame.c")

    def test_regional_text(self):
        self.probe("clang", "-O2", "-Wl,-dead_strip", "-ISources", "-I../../Platform/Core",
                   "Tests/RegionalText.c")

    def test_item_storage(self):
        self.probe("clang", "-ISources", "-I../../Platform/Core",
                   "Tests/ItemStorage.c", "Sources/Storage.c")

    def test_room_fixtures(self):
        self.probe("swiftc", "Sources/RoomFixtures.swift", "Tests/RoomFixturesProbe.swift")

    def test_battle_menus(self):
        for menu in ("TEST_BAG", "TEST_PARTY"):
            with self.subTest(menu=menu):
                self.probe("clang", "-O2", "-Wl,-dead_strip", "-D" + menu,
                           "-ISources", "-I../../Platform/Core", "Tests/BattleMenus.c")

    def test_caught(self):
        self.probe("clang", "-ISources", "-I../../Platform/Core",
                   "Tests/Caught.c", "Sources/IndexBook.c")

    def test_decorations(self):
        self.probe("clang", "-ISources", "-I../../Platform/Core",
                   "Tests/Decorations.c", "Sources/Decorations.c")
