"""Probe the Enhanced battle lens on macOS with synthetic camera targets."""
from pathlib import Path
import subprocess
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[1] / "Packages/Emerald/Sources"


@unittest.skipUnless(SOURCE.exists(), "Emerald is absent from this edition")
class BattleCamera(unittest.TestCase):
    def test_motion(self):
        lens = (SOURCE / "MoveCamera.swift").read_text().split("extension Encounter {", 1)[0]
        probe = lens + r"""
func target(_ tick: Int, _ x: Float, aspect: Float = 1) -> BattleLens {
  BattleLens(tick: tick, aspect: aspect, center: SIMD3(x, 1, 0), values: SIMD4(x, 0, 0, 2))
}
let start = target(0, 0)
var current = start
for tick in 1...90 {
  var next = target(tick, 1)
  next.follow(current)
  let dx = next.center.x - current.center.x
  let turn = next.values.x - current.values.x
  precondition(dx >= 0 && dx <= 0.15001 && next.center.x <= 1)
  precondition(turn >= 0 && turn <= 0.03201 && next.values.x <= 1)
  if tick == 1 { precondition(dx < 0.07 && turn < 0.014) }
  current = next
}
precondition(current.center.x > 0.999 && current.values.x > 0.999)
// A repeated refresh must not advance the filter. Reset on a cut or rotation.
var duplicate = target(90, -1)
duplicate.follow(current)
precondition(duplicate.center == current.center && duplicate.values == current.values)
var cut = target(105, -2)
cut.follow(current)
precondition(cut.center.x == -2)
var portrait = target(91, 4, aspect: 0.55)
portrait.follow(current)
precondition(portrait.center.x == 4)
// Advancing three ticks together must match three single steps at a fixed goal.
var skipped = target(3, 1)
skipped.follow(start)
var stepped = start
for i in 1...3 {
  var next = target(i, 1)
  next.follow(stepped)
  stepped = next
}
precondition(skipped.center == stepped.center && skipped.values == stepped.values)
let half = target(1, 1).between(start, fraction: 0.5)!
precondition(half.center.x == 0.5 && half.values.x == 0.5)
precondition(target(2, 2).between(start, fraction: 0.5)?.center.x == 1.5)
precondition(target(4, 4).between(start, fraction: 0.5) == nil)
precondition(portrait.between(current, fraction: 0.5) == nil)
var wrap = target(1, -3.13)
wrap.follow(target(0, 3.13))
precondition(wrap.values.x > 3.13 && wrap.values.x < 3.16)
"""
        with tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            swift = folder / "main.swift"
            swift.write_text(probe)
            subprocess.run(["swiftc", swift, "-o", folder/"probe"], check=True)
            subprocess.run([folder/"probe"], check=True, cwd=folder)

    def test_portrait_framing(self):
        # Exercise the stage fit on fixed marks without loading the renderer.
        stage = (SOURCE / "BattleStage.swift").read_text()
        fields = stage[stage.index("struct BattleStage {"):stage.index("  private(set) var view")]
        lane = stage[stage.index("  static func lane("):stage.index("  // MARK: Timing")]
        fit = stage[stage.index("  // MARK: Camera"):stage.index("  // MARK: Screen")]
        probe = r"""
import simd
typealias V2 = SIMD2<Float>
func smooth(_ x: Float, _ a: Float, _ b: Float) -> Float {
  let t = min(1, max(0, (x - a) / (b - a)))
  return t * t * (3 - 2 * t)
}
struct Encounter {
  enum Move { case tackle, tailWhip }
  struct Beat {
    var age: Float = 0, resolve: Float = 0
    var move = Move.tackle
    var targetsSelf = false, staged = false, collapse = false, knockout = false
  }
  struct Duel { var capture: Int? }
  var duel = Duel()
  var shot: Beat?
  var calm = false, inBattle = true, sending = false
  var wallyIntro: Int?, finish: Int?
  var releaseFrame = 0, throwTime: Float = 0
}
""" + fields + lane + fit + r"""
  func offset(_ s: Float) -> Float { 0 }
  static func turn(_ aspect: Float, _ attack: Float, _ intro: Float) -> [Float] {
    var stage = BattleStage()
    stage.home = V2(-0.75, 0.75)
    stage.busy = attack > 0
    stage.root.x += 1.4 * attack
    stage.shift = stage.home + V2(1.5 * attack, 0)
    var center = V.zero
    var theta: Float = 0, slope: Float = 0, size: Float = 0
    stage.composeTurn(aspect, introduction: intro, headroom: 0, center: &center,
                      theta: &theta, slope: &slope, size: &size)
    return [center.x, center.y, center.z, theta, slope, size]
  }
  static func sample(_ event: Encounter, _ aspect: Float) -> SIMD3<Float> {
    var stage = BattleStage()
    stage.live = true
    stage.busy = event.shot != nil
    stage.shift = V2(-0.75, 0.75)
    stage.home = stage.shift
    var focus = V(10, 0.61, 15)
    var yaw: Float = -0.17, slope: Float = 0.46, size = max(1.34, 1.93 / aspect)
    stage.compose(event, aspect: aspect, center: &focus, theta: &yaw, slope: &slope, size: &size)
    return V(yaw, slope, size)
  }
}
for aspect: Float in [0.46, 0.636, 1, 2.17] {
  let turn = BattleStage.turn(aspect, 0, 0)
  var prior = BattleStage.turn(aspect, 0, 1)
  for tick in 0...100 {
    let t = Float(tick) / 100
    precondition(BattleStage.turn(aspect, t, 0) == turn)
    let next = BattleStage.turn(aspect, 0, 1 - smooth(Float(tick), 26, 85))
    for j in turn.indices {
      precondition(abs(next[j] - turn[j]) <= abs(prior[j] - turn[j]) + 0.00001)
    }
    prior = next
  }
  precondition(prior == turn)
}
let idle = Encounter()
var move = Encounter()
move.shot = .init()
let start = BattleStage.sample(idle, 0.636)
precondition(BattleStage.sample(move, 0.636) == start)
move.shot?.age = 80
precondition(BattleStage.sample(move, 0.636) != start)
move.shot?.resolve = 1
precondition(BattleStage.sample(move, 0.636) == start)
var send = Encounter()
send.sending = true
send.releaseFrame = 63
send.throwTime = 23
precondition(BattleStage.sample(send, 0.636).z > start.z)
precondition(BattleStage.sample(send, 2.17) == BattleStage.sample(idle, 2.17))
send.calm = true
precondition(BattleStage.sample(send, 0.636) == start)
"""
        with tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            swift = folder / "main.swift"
            swift.write_text(probe)
            subprocess.run(["swiftc", swift, "-o", folder/"probe"], check=True)
            subprocess.run([folder/"probe"], check=True, cwd=folder)
