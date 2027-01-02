"""Exercise surface rider selection and foot placement without a game or artwork."""
from pathlib import Path
import subprocess
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[1] / "Packages/Emerald/Sources/SurfRide.swift"


@unittest.skipUnless(SOURCE.exists(), "Emerald is absent from this edition")
class SurfaceCostumeTests(unittest.TestCase):
    def test_walk_and_seated(self):
        source = SOURCE.read_text()
        helper = source[source.index("enum SurfaceCostume {"):source.index("struct SurfRide {")]
        program = """import Foundation
typealias V2 = SIMD2<Float>
struct Pose {
  var position = V2.zero
  var graphic: Int32?
  var lift: Float = 0
  var yaw: Float = .pi / 2
  var tilt: Float = 0.25
  var phase: Float = 1
  var weight: Float = 1
}
""" + helper + r"""
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
func install(_ id: Int, _ counts: [Int]) throws {
  let folder = root.appendingPathComponent("humans/\(id)")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let scene = ["chunks": counts.map { ["poses": $0] }]
  try JSONEncoder().encode(scene).write(to: folder.appendingPathComponent("scene.json"))
  try Data().write(to: folder.appendingPathComponent("scene.bin"))
}
try install(2, [13])
try install(92, [13, 13])
precondition(SurfaceCostume.replacements(root).isEmpty)
try install(0, [13])
try install(89, [13])
precondition(SurfaceCostume.replacements(root) == [2: 0, 92: 89])
try install(2, [19])
precondition(SurfaceCostume.replacements(root) == [92: 89])
for counts in [[], [13, 19], [18], [19]] {
  try install(92, counts)
  precondition(SurfaceCostume.replacements(root).isEmpty)
}
for t: Float in [0, 0.5, 1] {
  var pose = Pose()
  SurfaceCostume.stand(&pose, graphic: 89, contact: t)
  precondition(pose.graphic == 89 && pose.phase == 0 && pose.weight == 0)
  precondition(abs(pose.lift - 0.61 * t * cos(pose.tilt)) < 0.00001)
  precondition(abs(pose.position.x - 0.61 * t * sin(pose.tilt)) < 0.00001)
  precondition(abs(pose.position.y) < 0.00001)
}
"""
        with tempfile.TemporaryDirectory() as work:
            main = Path(work) / "main.swift"
            main.write_text(program)
            exe = main.with_suffix("")
            subprocess.run(["swiftc", main, "-o", exe], check=True)
            subprocess.run([exe], cwd=work, check=True)
