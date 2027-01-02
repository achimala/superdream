"""Replay cartridge handoffs against the controller's recovery policy without game files."""
from pathlib import Path
import subprocess
import unittest

SOURCE = Path(__file__).resolve().parents[1] / "Packages/Emerald/Sources"


@unittest.skipUnless(SOURCE.exists(), "Emerald is absent from this edition")
class SceneRecoveryTests(unittest.TestCase):
    def test_handoffs(self):
        app = (SOURCE / "App.swift").read_text()
        recovery = app[app.index("struct SceneRecovery"):app.index("final class GameController")]
        program = """
let RegionIdle = 0, RegionBattlePan = 1, RegionBattleLoad = 2, RegionBattleEnd = 3
let RegionBattleReturn = 4, RegionStarterLoad = 5, RegionWhiteOut = 6, RegionRest = 7
let RegionLoad = 8, RegionFade = 9, RegionEnter = 10
var phase = RegionIdle
func emeraldCRC() -> UInt32 { 0x1f1c08fb }
func emeraldAddress(_ key: UInt32) -> UInt32 { key }
func regionPhase() -> Int { phase }
struct Port {
  var advanced = true, crc32: UInt32 = 0x1f1c08fb
  var callback: UInt32 = 0x08038421, main: UInt32 = 0x0803af81
  var result: UInt32 = 0
  func byte(_ address: UInt32) -> UInt32 {
    precondition(address == 0x0202433a)
    return result
  }
  func word(_ address: UInt32) -> UInt32 {
    precondition(address == 0x030022c4 || address == 0x03005d04)
    return address == 0x030022c4 ? callback : main
  }
}
struct Frame { var pointee = Port() }
var frame: Frame? = Frame()
func gameReadFrame() -> Frame? { frame }
""" + recovery + """
func allowed() -> Bool { SceneRecovery.transitioning() }
var gap = SceneRecovery()
for tick in 1...150 {
  phase = tick < 40 ? RegionBattlePan : tick < 95 ? RegionBattleLoad : RegionIdle
  frame?.pointee.main = tick < 112 ? 0x0803af81 : 0x0803b629
  precondition(gap.canWait(tick, transition: allowed()))
}
// Selector ownership ends the grace period. No blind confirmation.
frame?.pointee.main = 0x0803be75
precondition(!allowed())
precondition(gap.canWait(151, transition: allowed()))
precondition(!gap.canWait(174, transition: allowed()))
for transition in [RegionBattleEnd, RegionBattleReturn, RegionWhiteOut, RegionRest,
                   RegionEnter, RegionFade, RegionLoad, RegionStarterLoad] {
  phase = transition
  precondition(allowed())
}
gap = SceneRecovery()
for tick in 1...359 { precondition(gap.canWait(tick, transition: allowed())) }
precondition(!gap.canWait(360, transition: allowed()))
phase = RegionIdle
gap = SceneRecovery()
for tick in 1...59 { precondition(gap.canWait(tick, transition: allowed())) }
precondition(!gap.canWait(60, transition: allowed()))
precondition(gap.retryPreparation() && !gap.retryPreparation())
gap = SceneRecovery()
precondition(gap.retryPreparation())
frame?.pointee.main = 0x0803b159
precondition(allowed())
frame?.pointee.result = 1
precondition(!allowed())
frame?.pointee.result = 0
frame?.pointee.callback = 0
precondition(!allowed())
phase = RegionBattleLoad
frame?.pointee.crc32 = 0
precondition(!allowed())
frame = nil
precondition(!allowed())
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)
