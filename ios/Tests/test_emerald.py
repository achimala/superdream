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
            subprocess.run([*command, "-o", exe], cwd=PACKAGE, check=True)
            subprocess.run([exe], cwd=work, check=True)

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

    def test_instant_dialogue_printer(self):
        self.probe("clang", "-ISources", "-I../../Platform/Core", "Tests/InstantDialogue.c")

    def test_instant_dialogue_catch_up(self):
        session = (PACKAGE / "Sources" / "Session.swift").read_text()
        self.assertIn("InstantDialogue.catchUp(", session)
        tick = session[session.index("func tick()"):session.index("enum InstantDialogue")]
        self.assertNotIn("gameStepQuiet(0)", tick)
        helper = session[session.index("enum InstantDialogue {"):]
        program = helper + """
enum Token { case char, sound, pagePrompt, choicePrompt }

func runScenario(_ script: [Token], expect: Token) {
  var idx = 0
  var quietSounds = 0
  var normalSounds = 0
  var reachedPrompt: Token?

  func isPrinting() -> Bool {
    guard reachedPrompt == nil, idx < script.count else { return false }
    switch script[idx] {
    case .sound: return false
    case .char, .pagePrompt, .choicePrompt: return true
    }
  }
  func step(quiet: Bool) {
    guard reachedPrompt == nil, idx < script.count else { return }
    switch script[idx] {
    case .char:
      idx += 1
    case .sound:
      if quiet { quietSounds += 1 } else { normalSounds += 1 }
      idx += 1
    case .pagePrompt:
      reachedPrompt = .pagePrompt
      idx += 1
    case .choicePrompt:
      reachedPrompt = .choicePrompt
      idx += 1
    }
  }

  let first = InstantDialogue.catchUp(
    isPrinting: isPrinting,
    cursor: { UInt32(idx) },
    stepQuiet: { _ in step(quiet: true) })
  precondition(first == 2)
  precondition(quietSounds == 0)
  precondition(reachedPrompt == nil)

  // Normal playback frame handles the sound command with audio intact.
  step(quiet: false)
  precondition(normalSounds == 1)
  precondition(quietSounds == 0)

  // Subsequent catch-up prints remaining text and stops at the prompt.
  let second = InstantDialogue.catchUp(
    isPrinting: isPrinting,
    cursor: { UInt32(idx) },
    stepQuiet: { _ in step(quiet: true) })
  precondition(second == 3)
  precondition(quietSounds == 0)
  precondition(reachedPrompt == expect)
}

runScenario([.char, .char, .sound, .char, .char, .pagePrompt], expect: .pagePrompt)
runScenario([.char, .char, .sound, .char, .char, .choicePrompt], expect: .choicePrompt)
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)
