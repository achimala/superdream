import Foundation
import simd

// A faint, the result, the other trainer's walk back in and the money
// message are separate cartridge events. The player can wait at each page.
// Keep the actors on their marks until the next command actually happens.
struct MoveFinish {
  let won: Bool
  private let trainer: Int32
  private let cast: [Int32]
  private var speaker: Int32? { cast.first }
  private var frame: UInt32
  private var age: Float = 0
  private var entrance: Float?
  private var payment: Float?
  private var bow: Float?
  var cheer: Float { won && age < 81 ? age : 0 }

  // BPEE trainer portrait -> field look. Only follow an actual installed
  // model. Unmapped portraits keep the camera on the winning partner.
  #if EMERALD_PACKAGE
  private static let portraitsCache = GenerationValue(loadPortraits)
    private static var portraits: [Int32: [Int32]] { portraitsCache.value(at: content) }
  #else
  private static let portraits = loadPortraits(content)
  #endif
  private static func loadPortraits(_ root: URL) -> [Int32: [Int32]] {
    let folder = root.appendingPathComponent("humans")
    let candidates: [Int32: [Int32]] = [
      0: [55], 1: [117], 21: [20], 40: [125], 47: [218], 53: [35], 72: [89], 73: [36],
      // Dual portraits use a single trainer entry and controller for both people.
      46: [132, 131], 67: [6, 6],
    ]
    return candidates.filter { _, ids in
      ids.allSatisfy { id in
        let path = folder.appendingPathComponent(String(id))
        return ["scene.json", "scene.bin"].allSatisfy {
          FileManager.default.fileExists(atPath: path.appendingPathComponent($0).path)
        }
      }
    }
  }

  private init(_ battle: BattleFrame) {
    won = battle.outcome == BattleWon
    trainer = battle.opponent.id
    cast = Self.portraits[battle.opponent.portrait] ?? []
    frame = battle.frame
  }

  static func sample(_ f: BattleFrame, into state: inout MoveFinish?) {
    guard f.trainer, f.count == 2 || f.flags == BattleTrainerDouble,
      f.outcome == BattleWon || f.outcome == BattleLost
    else {
      state = nil
      return
    }
    let old = state
    var next = old ?? MoveFinish(f)
    if next.trainer != f.opponent.id || next.won != (f.outcome == BattleWon)
      || f.frame &- next.frame > 1
    {
      next = MoveFinish(f)
    }
    let delta = Float(f.frame &- next.frame)
    next.frame = f.frame
    next.age += delta
    next.entrance = next.entrance.map { $0 + delta }
    next.payment = next.payment.map { $0 + delta }
    next.bow = next.bow.map { $0 + delta }
    let opponent = f.battlers.1
    let line = f.printerOwner == 1 ? opponent.stringID : f.battlers.0.stringID
    if next.won {
      if opponent.command == BattleTrainerIn && next.entrance == nil { next.entrance = 0 }
      // A save restored during the speech or payout has no earlier walk.
      if line == 12 || line == 30 {
        if next.entrance == nil {
          next.entrance = 60
          next.age = max(next.age, 146)
        }
        if line == 12 && next.bow == nil { next.bow = 0 }
        if line == 30 && next.payment == nil { next.payment = 0 }
      }
    } else if line == 32 && next.bow == nil {
      next.bow = 0
    }
    state = next
  }

  private var turn: Float {
    let face = smooth(age, 4, 45)
    let answer = speaker == nil ? 0 : smooth(entrance ?? 0, 0, 45)
    return face * (1 - answer) + 0.46 * smooth(payment ?? 0, 10, 75)
  }

  func stage(_ poses: inout [Int32: Pose], ally: Int32) {
    guard won else { return }
    if var pose = poses[ally] {
      let spring = sin(.pi * smooth(age, 13, 39))
      let crouch = sin(.pi * smooth(age, 0, 15)) + 0.7 * sin(.pi * smooth(age, 37, 52))
      pose.yaw -= 1.38 * turn + 0.22 * spring
      pose.tilt += 0.12 * crouch - 0.12 * spring
      pose.lift += 0.28 * spring
      pose.action.x += 0.1 * crouch
      poses[ally] = pose
    }
    guard let speaker, let t = entrance else { return }
    // Arrive from outside even the widest play area, then ease onto
    // the planted idle sample ahead of the first text wait.
    let walk = smooth(t, -8, 56)
    let stride = sin(.pi * walk)
    let position = V2(10.99, 14.31) + V2(3.88, -1.41) * (1 - walk)
    let acknowledge = sin(.pi * smooth(bow ?? 0, 0, 61))
    let breath = sin(t * 0.053)
    // Key 8135 is the lead field actor in a battle. The tutorial and
    // a trainer's victory dialogue are mutually exclusive.
    poses[8135] = Pose(
      position: position, graphic: speaker, scale: 1.04,
      tilt: 0.052 * acknowledge + 0.007 * breath,
      yaw: -1.22 + 0.52 * smooth(t, 25, 60) + 0.013 * breath,
      phase: walk * 18.2, weight: min(1, stride * 2.7))
  }

  // Each trainer crosses from their own sideline. The next caption cues
  // the first bow, then the partner answers a few beats later. Both remain
  // on their marks for as long as the player leaves the dialogue open.
  func stagePair(_ poses: inout [Int32: Pose]) {
    guard won, let entrance, cast.count == 2 else { return }
    for i in 0..<2 {
      let side: Float = i == 0 ? -1 : 1
      let t = entrance - Float(i) * 3
      let walk = smooth(t, -9, 49)
      let stride = sin(.pi * walk)
      let nod = sin(.pi * smooth((bow ?? 0) - Float(i) * 9, 0, 48))
      let breath = sin(t * 0.055 + side)
      let mark = V2(10 + side * 0.79, 13.31 + side * 0.09)
      let position = mark + V2(side * 5.9, -1.34) * (1 - walk)
      let turn = smooth(t, 20, 51)
      poses[8135 + Int32(i)] = Pose(
        position: position, graphic: cast[i], scale: 1.04,
        tilt: 0.068 * nod + 0.009 * breath,
        yaw: -side * (1.35 - 1.13 * turn + 0.023 * breath),
        phase: walk * 27.6, weight: min(1, stride * 2.7))
    }
  }

  // Reuse the actual hand socket. Bend over the closed ball on the loss
  // message, leaving the trainer and ball in place until the ROM fades.
  func receive(_ grip: [[Float]], ball: Int32, poses: inout [Int32: Pose]) {
    guard !won, grip.count >= 13 else { return }
    let hold = smooth(age, 33, 101)
    let lower = smooth(bow ?? 0, 0, 67)
    let phase = 12 - 2.06 * hold + 1.21 * lower
    let yaw = 1.32 - 0.55 * hold
    let drive = 0.24 * hold + 0.58 * lower
    let base = V2(7.24, 15.52)
    poses[410] = Pose(position: base, action: SIMD4(drive, 0, 0, 0), yaw: yaw, phase: phase)
    let (hand, height) = Encounter.palm(grip, base: base, angle: yaw, phase: phase, drive: drive)
    let close = smooth(age, 29, 49)
    poses[ball] = Pose(
      position: hand, lift: height, scale: 0.79 * close,
      flash: sin(.pi * close), yaw: yaw)
  }

  func compose(_ aspect: Float, _ center: inout SIMD3<Float>, _ theta: inout Float,
    _ slope: inout Float, _ roll: inout Float, _ size: inout Float)
  {
    typealias V = SIMD3<Float>
    let wide = smooth(aspect, 0.85, 1.28)
    let pull = smooth(age, 0, won ? 52 : 124)
    var aim: V
    var pitch: Float
    var azimuth: Float
    var height: Float
    if won {
      let move = speaker == nil ? 0 : smooth(entrance ?? 0, 3, 61)
      let dolly = smooth(entrance ?? 0, 61, 310) * move
      let pair = smooth(payment ?? 0, 4, 94)
      let group = smooth(aspect, 1.46, 1.82)
      let winner = V(8.96, 0.80 + 0.14 * wide, 15.78)
      let speech = V(10.99, 1.03 + 0.14 * wide + 0.17 * dolly, 14.31)
      aim = winner + (speech - winner) * move
      aim += (V(9.94 - 0.52 * group, 0.88 + 0.21 * wide, 15.08) - aim) * pair
      let arc = sin(.pi * move)
      azimuth = 0.31 - 0.74 * move - 0.13 * dolly + pair * 0.42
      pitch = 0.21 - 0.10 * move + 0.12 * arc + pair * 0.21
      height = max(1.14 + 0.22 * wide + move * (0.17 - 0.27 * dolly), 0.95 / aspect)
      height += 0.46 * arc
      height += (max(1.57 + 0.21 * group, 1.75 / aspect) - height) * pair
    } else {
      let fall = smooth(bow ?? 0, 0, 94)
      aim = V(7.40, 1.14 + 0.15 * wide - fall * 0.13, 15.55)
      azimuth = 0.19 + 0.39 * pull
      pitch = 0.22 + 0.23 * fall
      height = max(1.26 + 0.18 * wide - 0.13 * fall, 1.02 / aspect)
    }
    center += (aim - center) * pull
    theta += (azimuth - theta) * pull
    slope += (pitch - slope) * pull
    roll *= 1 - pull
    size += (height - size) * pull
  }
}
