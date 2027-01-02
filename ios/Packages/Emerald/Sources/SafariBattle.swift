import Foundation
import simd

// The near station is the player throughout. Age only the current ROM cue,
// including the case's return animation. Decisions and results stay in BPEE.
struct SafariBattle {
  let balls: Int32
  let actions: [String]
  private enum Cue { case idle, enter, approach, feed, flee }
  private let cue: Cue
  private let frame, origin, target: UInt32
  private var age: Float { Float(frame &- origin) }
  var offstage: Bool { cue == .enter || cue == .flee }
  private var palm: SIMD3<Float>?

  init?(_ f: BattleFrame, after old: SafariBattle?) {
    guard f.flags == BattleSafari else { return nil }
    frame = f.frame
    target = f.battlers.1.mon.personality
    balls = f.safariBalls
    let a = f.safariActions
    actions =
      f.menu == BattleActionCursor
      ? [Duel.text(a.0), Duel.text(a.1), Duel.text(a.2), Duel.text(a.3)].map { $0.capitalized }
      : []
    if f.battlers.0.command == BattleTrainerIntro {
      cue = .enter
    } else if f.outcome == BattleFoeFled {
      cue = .flee
    } else if f.script == emeraldAddress(0x082d_bec9) {
      cue = .approach
    } else if f.battlers.0.command == BattleAnimation {
      cue = .feed
    } else {
      cue = .idle
    }
    if let old, old.target == target, old.cue == cue, frame &- old.frame <= 1 {
      origin = old.origin
    } else {
      origin = frame
    }
  }

  mutating func pitch(
    _ grip: [[Float]], _ clock: Float, _ capture: inout Capture?,
    _ poses: inout [Int32: Pose]
  ) {
    let step = cue == .approach ? smooth(age, 0, 38) * (1 - smooth(age, 64, 104)) : 0
    let arrival = cue == .enter ? 1 - smooth(age, 0, 102) : 0
    let base = V2(8.74, 15.98) + V2(0.55, -0.41) * step - V2(1.65, -1.23) * arrival
    let time = capture?.safariPitch ?? (cue == .feed ? age : 0)
    // Follow the baked palm to pose six. From release onward use that same
    // socket for the start of the arc, independent of skipped draws.
    let swing = time <= 58 ? time : 58 * (1 - smooth(time, 58, 104))
    let live = Encounter.pitch(
      grip, base: base, angle: 2.215, t: swing, clock: clock, poses: &poses)
    poses[410]?.lift = 0.055 * abs(sin((step + 3 * arrival) * .pi * 2))
    guard cue == .feed || capture?.throwing == true else { return }
    var socket = [Int32: Pose]()
    let point =
      time <= 30
      ? live
      : Encounter.pitch(
        grip, base: base, angle: 2.215, t: 30,
        clock: clock, poses: &socket)
    let hand = SIMD3(point.hand.x, point.height, point.hand.y)
    if cue == .feed { palm = hand }
    capture?.safariHand = hand
  }

  func stage(_ poses: inout [Int32: Pose], foe: Int32) {
    guard var p = poses[foe] else { return }
    if cue == .enter {
      let u = smooth(age, 14, 85)
      p.position += V2(1.24, -0.93) * (1 - u)
      p.lift += 0.14 * abs(sin(2 * .pi * u))
      poses[foe] = p
    }
    guard cue == .flee else { return }
    let u = smooth(age, 5, 48)
    p.position += V2(3.5, -2.6) * u
    p.yaw += .pi * smooth(age, 0, 12)
    p.lift += 0.17 * abs(sin(u * .pi * 3))
    p.scale *= 1 - smooth(u, 0.69, 1)
    poses[foe] = u < 1 ? p : nil
  }

  // A small faceted treat travels from the throwing hand to the grass.
  func paint(_ ink: inout BattleInk) {
    guard cue == .feed, let palm else { return }
    typealias V = SIMD3<Float>
    let u = smooth(age, 30, 72)
    var center = palm + (V(10.67, 0.12, 14.49) - palm) * u
    center.y += 3.4 * u * (1 - u)
    let r = 0.105 * smooth(age, 0, 8) * (1 - smooth(age, 92, 116))
    let x = V(cos(6.28 * u), sin(6.28 * u), 0) * r
    let y = V(-x.y, x.x, 0)
    let z = V(0, 0, r)
    let light = SIMD4<Float>(1, 0.84, 0.44, 1)
    let shade = SIMD4<Float>(0.86, 0.21, 0.16, 1)
    for (a, b, c) in [(x, y, z), (y, z, x), (z, x, y)] {
      for sign: Float in [-1, 1] {
        let p = center + c * sign
        let side = a * sign
        ink.quad(p - side - b, p + side - b, p + side + b, p - side + b, shade, light)
      }
    }
  }
}

extension Duel {
  mutating func safariPitch(_ grip: [[Float]], _ clock: Float, _ poses: inout [Int32: Pose]) {
    safari?.pitch(grip, clock, &capture, &poses)
  }
}
