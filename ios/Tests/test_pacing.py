"""Exercise the Enhanced display scheduler and automatic waits without a ROM."""
from pathlib import Path
import subprocess
import unittest

SOURCE = Path(__file__).resolve().parents[1] / "Packages/Emerald/Sources"


def section(name, start, end):
    text = (SOURCE / (name + ".swift")).read_text()
    i = text.index(start)
    return text[i:text.index(end, i)]


@unittest.skipUnless(SOURCE.exists(), "Emerald is absent from this edition")
class Pacing(unittest.TestCase):
    def test_schedule(self):
        program = (SOURCE / "AudioSync.swift").read_text() + """
for hz in [30, 60, 120] {
  let clock = AudioSync()
  var frame = 0
  _ = clock.ticks(at: 0, rate: 59.73)
  for speed in [1, 4, 2, 6, 2, 1] {
    var count = 0
    for _ in 0..<(hz * 10) {
      frame += 1
      count += clock.ticks(at: Double(frame) / Double(hz), rate: 59.73, speed: speed)
    }
    precondition(abs(Double(count) - 597.3 * Double(speed)) <= 1)
  }
  precondition(clock.ticks(at: 90, rate: 59.73, speed: 6) == 24)
  precondition(clock.ticks(at: 90, rate: 59.73, speed: 1) == 0)
}
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)

    def test_interactive_boundaries(self):
        save = section("EmeraldPanels", "  var automaticSaveDelay:", "\n  }") + "\n  }"
        intro = section("Encounter", "  var automaticIntroDelay:", "\n  }") + "\n  }"
        speed = section("Session", "  var playbackSpeed:", "\n  }") + "\n  }"
        program = """
let SavePromptSaved = 2, SavePromptError = 3
class SavePrompt {
  var choice = -1, waiting = false, mode = 1
  var page: SavePrompt? { self }
}
class Panels {
  var owner: AnyObject?
  var visible: Bool { owner != nil }
""" + save + """
}
struct Rare { var since: Float? }
class Duel {
  var active = true, waiting = false, choices = false, recorded = false
  var lesson, safari, capture: Int?
  var rare = (Rare(), Rare())
  var breach = Breach()
  struct Breach { var clock: Float? }
}
class Encounter {
  let duel = Duel()
  var introPending = true, mode = 3, entrance = 1, releaseFrame = 0, throwTime = 0
  var foeThrow, shot, finish: Int?
""" + intro + """
}
class EmeraldProfile {
  let encounter = Encounter()
  var approachingBattle = false
}
class Session {
  let panels = Panels(), pair = Duel()
  var profile: AnyObject? = EmeraldProfile()
  var fastForward = false, usesClassicVideo = false, hasMenuPage = false
  let opening = Panels()
""" + speed + """
}
let session = Session()
session.pair.active = false
let e = (session.profile as! EmeraldProfile).encounter
for base in [1, 2] {
  session.fastForward = base == 2
  func check(_ n: Int) { precondition(session.playbackSpeed == n) }
  e.introPending = true
  check(4)
  e.duel.waiting = true
  check(base)
  e.duel.waiting = false
  e.foeThrow = 12
  check(base)
  e.foeThrow = nil
  e.releaseFrame = 70
  e.throwTime = 30
  check(base)
  e.throwTime = 79
  check(4)
  e.duel.choices = true
  check(base)
  e.duel.choices = false
  e.introPending = false
  check(base)
  let save = SavePrompt()
  session.panels.owner = save
  check(6)
  save.choice = 0
  check(base)
  save.choice = -1
  save.mode = SavePromptError
  check(base)
  save.mode = SavePromptSaved
  save.waiting = true
  check(6)
  session.usesClassicVideo = true
  check(base)
  session.usesClassicVideo = false
  session.panels.owner = nil
  e.releaseFrame = 0
  e.throwTime = 0
}
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)
