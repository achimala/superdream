"""Build the real Emerald ball meshes and exercise controller transitions."""
from pathlib import Path
import subprocess
import tempfile
import unittest

IOS = Path(__file__).resolve().parents[1]
SOURCE = IOS / "Packages/Emerald/Sources"


@unittest.skipUnless(SOURCE.exists(), "Emerald is absent from this edition")
class BallTests(unittest.TestCase):
    def test_balls_and_send_outs(self):
        mesh = (SOURCE / "BattleBall.swift").read_text()
        cue = (SOURCE / "Duel.swift").read_text().split("struct SendOut {", 1)[1]
        probe = mesh.replace("import MetalCore", "").split("  func mesh(", 1)[0]
        probe += "}\nstruct SendOut {" + cue + r"""
precondition(MemoryLayout<BattleBall.Vertex>.stride == 20)
var looks = Set<Data>()
for item in 1...12 {
  let mesh = BattleBall(item)
  precondition(mesh.indices.count % 3 == 0 && !mesh.indices.isEmpty)
  precondition(mesh.vertices.contains { $0.lid == 1 })
  precondition(mesh.vertices.contains { $0.lid == 0 })
  for i in stride(from: 0, to: mesh.indices.count, by: 3) {
    let a = mesh.vertices[Int(mesh.indices[i])]
    let b = mesh.vertices[Int(mesh.indices[i + 1])]
    let c = mesh.vertices[Int(mesh.indices[i + 2])]
    precondition(a.lid == b.lid && b.lid == c.lid)
  }
  if item == 2 { precondition(mesh.vertices.contains { $0.r > 140 && $0.g > 100 && $0.b < 60 }) }
  looks.insert(mesh.vertices.withUnsafeBytes { Data($0) })
  precondition(SendOut.kind(Int32(item)) == Float(item))
}
precondition(looks.count == 12 && SendOut.kind(0) == 4 && SendOut.kind(13) == 4)
var b = BattleBattler()
b.mon.ball = 9
b.mon.item = 2
b.mon.hp = 30
b.command = Int32(BattleThrowMon)
let opening = SendOut(b, after: SendOut(), enabled: true)
precondition(opening.launch && opening.ball == 9)
precondition(!SendOut(b, after: opening, enabled: true).launch)
precondition(!SendOut(b, after: SendOut(), enabled: false).launch)
b.command = Int32(BattleSwitchIn)
b.slot = 2
let replacement = SendOut(b, after: opening, enabled: true)
precondition(replacement.launch)
b.command = Int32(BattleLoadMon)
precondition(!SendOut(b, after: replacement, enabled: true).launch)
b.command = Int32(BattleChooseAction)
precondition(!SendOut(b, after: SendOut(), enabled: true).launch)
b.absent = true
b.command = Int32(BattleThrowMon)
precondition(!SendOut(b, after: SendOut(), enabled: true).launch)
"""
        with tempfile.TemporaryDirectory() as work:
            main = Path(work) / "main.swift"
            main.write_text("import Foundation\n" + probe)
            exe = main.with_suffix("")
            subprocess.run(["swiftc", "-I", IOS / "Platform/Core", "-import-objc-header",
                            SOURCE / "BattleReader.h", main, "-o", exe], check=True)
            subprocess.run([exe], check=True, cwd=work)
