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

    def test_battle_menu_layout(self):
        def structure(file, name):
            source = (PACKAGE / "Sources" / file).read_text()
            start = source.index("struct " + name + " {")
            return source[start:source.index("\n}", start) + 2]

        with tempfile.TemporaryDirectory() as work:
            swift = Path(work) / "main.swift"
            swift.write_text("\n".join([
                "import Foundation", "import CoreGraphics",
                structure("Controls.swift", "Layout"),
                structure("EncounterHUD.swift", "BattleMenuLayout"),
                structure("PairedBattle.swift", "PairedLayout"),
                """
func check(_ w: CGFloat, _ h: CGFloat, _ x: CGFloat, _ top: CGFloat, _ bottom: CGFloat,
           row: Bool, split: CGRect? = nil) {
  let bounds = CGRect(x: 0, y: 0, width: w, height: h)
  let safe = CGRect(x: x, y: top, width: w - 2*x, height: h - top - bottom)
  let layout = Layout(bounds, division: split, classic: false)
  let single = BattleMenuLayout.area(in: bounds, safe: safe, layout: layout)
  let pair = PairedLayout(layout, bounds: bounds, safe: safe)!
  precondition(pair.field.contains(pair.stage))
  for (n, actions) in [(4, true), (4, false), (3, false), (2, false), (1, false)] {
    let menu = BattleMenuLayout(area: pair.area, count: n, actions: actions, grid: !actions)
    let normal = BattleMenuLayout(area: single, count: n, actions: actions, grid: !actions)
    precondition(!pair.field.intersects(menu.box))
    var frames = [menu.original, menu.back, menu.heading]
    for i in 0..<n {
      let button = menu.button(i)
      precondition(single.insetBy(dx: -0.01, dy: -0.01).contains(button))
      precondition(button.width > 0 && button.height > 0)
      precondition(!frames.contains { $0.intersects(button.insetBy(dx: 0.01, dy: 0.01)) })
      if h > 320 { precondition(button == normal.button(i)) }
      frames.append(button)
    }
    if n == 4 {
      precondition((menu.button(0).midY == menu.button(3).midY) == row)
      if !row && actions { precondition(menu.button(0).height > 2 * menu.button(1).height) }
      if !row && !actions { precondition(menu.button(0).minX == menu.button(2).minX) }
    }
  }
}
check(393, 852, 0, 59, 34, row: false)
check(852, 393, 59, 0, 21, row: true)
check(568, 320, 0, 0, 0, row: false)
check(900, 520, 0, 24, 20, row: false)
check(1024, 768, 0, 24, 20, row: false, split: CGRect(x: 500, y: 0, width: 24, height: 768))
check(768, 1024, 0, 24, 20, row: true, split: CGRect(x: 0, y: 630, width: 768, height: 24))
"""]))
            self.probe("swiftc", str(swift))
