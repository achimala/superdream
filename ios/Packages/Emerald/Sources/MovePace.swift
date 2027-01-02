import Foundation

// What the cartridge is doing with the running attack, read once per frame.
struct StrikeCue {
  var move: Int32 = 0, side: Float = 0
  var saying = false       // the "used" line is still being printed
  var left: Float = 0      // glyphs it still has to print
  var swinging = false     // the attacker's own animation runs
  var razorGathering = false
  var still = false        // animations are switched off in the options
  var struck = false       // the target blinks, or its health bar sets off
  var fainting = false     // the target goes down
  var damage: Int32 = 0
  var shown: (Int32?, Int32?) = (nil, nil)  // a moving health bar, near and far

  init() {}
  init(_ f: BattleFrame) {
    let fighters = [f.battlers.0, f.battlers.1]
    shown = (fighters[0].shownHP < 0 ? nil : fighters[0].shownHP,
             fighters[1].shownHP < 0 ? nil : fighters[1].shownHP)
    guard f.attacker == 0 || f.attacker == 1 else { return }
    // Doom Desire's end-of-turn controller blinks with currentMove cleared.
    guard f.move > 0 || BattleBeat.doomBlink(f) else { return }
    let user = fighters[Int(f.attacker)], other = fighters[1 - Int(f.attacker)]
    move = f.move
    side = f.attacker == 0 ? 1 : -1
    damage = f.damage
    still = f.hitMarker & 0x80 != 0
    saying = f.printerOwner >= 0 && f.printerOwner < 2 && fighters[Int(f.printerOwner)].stringID == 4 && f.printing
    left = Float(max(0, f.textLength - f.textOffset))
    swinging = user.command == BattleAnimateMove
    razorGathering = swinging && user.animation == 13 && user.argument == 0
    fainting = other.command == BattleFaintAnimation
    struck = other.command == BattleHitAnimation || (other.command == BattleHealthBar && other.barDamage > 0)
  }
}

// One event per used-move printer, even when the same move is selected
// again. A restored checkpoint can start inside the animation itself.
struct MoveAnnouncement {
  private var previous: Int32 = 0
  private var printing = false

  mutating func sample(_ cue: StrikeCue) -> BattleBeat.Move? {
    let key = cue.side > 0 ? cue.move : -cue.move
    defer { printing = cue.saying }
    guard cue.side != 0, let move = BattleBeat.Move.cartridge(cue.move) else {
      previous = 0
      return nil
    }
    guard (cue.saying && (!printing || previous != key)) ||
      (cue.swinging && previous != key && !cue.razorGathering) else { return nil }
    previous = key
    return move
  }
}

// The cartridge plays its own animation of a move at a fixed length, then
// blinks the target. Knowing that length, a performance can be spread so that
// its blow falls on the blink, whatever the text speed, instead of getting
// there early and standing still. Every frame corrects the estimate.
struct StrikeClock {
  let move: BattleBeat.Move
  private var printed: Float = 0, letter: Float = 4, last: Float = -1
  private var quiet: Float = 0, swung: Float = 0, over: Float = 0

  init(_ move: BattleBeat.Move) { self.move = move }

  // Frames from the attacker's animation command to the target's blink,
  // measured on the cartridge from both sides. A few depend on the side, the
  // weather or a random strength by up to a quarter of a second.
  static let lengths: [BattleBeat.Move: Float] = [
    .pound: 39, .scratch: 38, .cut: 48, .tackle: 47, .absorb: 211, .rockTomb: 179, .rockThrow: 92,
    .payDay: 92, .present: 206, .eggBomb: 109,
    .doubleSlap: 39, .cometPunch: 42, .beatUp: 45,
    .razorWind: 51, .petalDance: 249, .silverWind: 198,
    .tripleKick: 42, .icicleSpear: 98,
    .furyAttack: 49, .twineedle: 69, .pinMissile: 98, .spikeCannon: 89,
    .mudShot: 150, .sandTomb: 129, .leechLife: 241,
    .hyperVoice: 110,
    .quickAttack: 38, .twister: 205, .uproar: 78, .dragonClaw: 149, .outrage: 125, .doubleEdge: 146,
    .falseSwipe: 97, .counter: 93, .hydroCannon: 182, .swift: 83, .dive: 98, .waterfall: 176,
    .shadowBall: 160, .astonish: 68, .flamethrower: 215, .fireSpin: 109, .thunder: 266, .shockWave: 271,
    .waterSpout: 280, .muddyWater: 149, .sheerCold: 196, .hydroPump: 146, .surf: 149, .solarBeam: 243,
    .hyperBeam: 285, .iceBeam: 208, .blizzard: 377, .rapidSpin: 136, .psychic: 150, .flail: 119,
    .fissure: 259, .ancientPower: 133,
    .zapCannon: 117, .hiddenPower: 185, .secretPower: 59,
    .weatherBall: 169, .waterPulse: 165, .rockSlide: 143, .earthquake: 213, .magnitude: 164,
    .fireBlast: 202, .flameWheel: 175, .fly: 73, .dragonBreath: 98, .wingAttack: 102, .aerialAce: 55,
    .megaDrain: 223, .gigaDrain: 235, .facade: 86, .headbutt: 53, .rollout: 172, .overheat: 235,
    .sonicBoom: 57, .dig: 73, .strength: 107, .leafBlade: 229, .karateChop: 54, .thunderbolt: 242,
    .thunderShock: 153, .spark: 131, .lowKick: 38, .vitalThrow: 124, .armThrust: 68, .rockSmash: 83,
    .focusPunch: 160, .furyCutter: 48, .pursuit: 107, .mudSlap: 57, .bulletSeed: 120, .doubleKick: 41,
    .bide: 167, .gust: 136, .peck: 36, .confusion: 150, .waterGun: 132, .ember: 75, .poisonSting: 118,
    .bite: 46, .smog: 311, .sludge: 117, .razorLeaf: 177, .vineWhip: 37, .dragonRage: 183, .whirlpool: 138,
    .bubbleBeam: 244, .wrap: 43, .bind: 47, .explosion: 228, .selfDestruct: 138, .sludgeBomb: 174,
    .skyAttack: 187, .knockOff: 55, .magicalLeaf: 187, .fakeOut: 91, .faintAttack: 231, .brickBreak: 158,
    .skyUppercut: 193, .blastBurn: 122, .airCutter: 117, .steelWing: 202, .shadowPunch: 115,
    .frenzyPlant: 190, .stomp: 72, .bodySlam: 112, .painSplit: 93, .snore: 75, .ironTail: 140,
    .poisonTail: 203, .spitUp: 113, .crushClaw: 74, .furySwipes: 53, .psychoBoost: 399, .psybeam: 165,
    .psywave: 210,
    .mirrorCoat: 91, .lusterPurge: 338, .mistBall: 218, .extrasensory: 167,
    .bubble: 265, .octazooka: 85, .acid: 148,
    .powderSnow: 305, .icyWind: 292, .iceBall: 81,
    .machPunch: 116, .extremeSpeed: 326, .voltTackle: 291,
    .auroraBeam: 221, .triAttack: 289, .signalBeam: 151,
    .heatWave: 173, .eruption: 487,
    .firePunch: 107, .icePunch: 189, .thunderPunch: 141,
    .nightShade: 233, .dreamEater: 271, .doomDesire: 95,
    .barrage: 77, .bonemerang: 77, .boneRush: 56, .rockBlast: 95,
    .blazeKick: 102, .meteorMash: 220,
    .dynamicPunch: 126, .superpower: 253,
    .hornAttack: 66, .hornDrill: 198, .drillPeck: 96, .megahorn: 182,
    .megaPunch: 165, .megaKick: 165, .rollingKick: 60,
    .slash: 51, .metalClaw: 163, .crossChop: 93,
    .hyperFang: 118, .superFang: 205, .poisonFang: 118,
    .viceGrip: 47, .guillotine: 170, .clamp: 43, .crabhammer: 110,
    .jumpKick: 59, .hiJumpKick: 97, .bounce: 69,
    .slam: 59, .submission: 129, .seismicToss: 226,
    .boneClub: 49, .dizzyPunch: 92, .needleArm: 113,
    .takeDown: 103, .thrash: 108, .rage: 86, .skullBash: 119,
    .thief: 140, .returnHit: 105, .frustration: 197, .covet: 141,
    .lick: 78, .constrict: 88, .smellingSalt: 126,
    .struggle: 117, .reversal: 179, .revenge: 150, .endeavor: 73,
    .sacredFire: 245, .aeroblast: 225, .crunch: 147,
  ]
  // Side-dependent timings override the measured duration of the named move.
  static func measured(_ id: Int32, side: Float) -> Float? {
    switch id {
    case 242: return side < 0 ? 146 : 147
    case 138: return side < 0 ? 272 : 271
    case 181: return side < 0 ? 304 : 305
    case 284: return side < 0 ? 499 : 487
    case 318: return side < 0 ? 201 : 198
    case 324: return side < 0 ? 150 : 151
    case 341: return side < 0 ? 149 : 150
    case 344: return side < 0 ? 292 : 291
    default: return nil
    }
  }
  static let handover: Float = 11  // from the last glyph to the animation
  // Magnitude tells its strength on a line of its own before it starts.
  static let preface: [BattleBeat.Move: Float] = [.magnitude: 170]

  /// The attack is over and nothing was hit: a substitute, or a move that only affects its user.
  var spent: Bool { over > 16 }

  mutating func due(_ cue: StrikeCue) -> Float {
    let length = cue.still ? 4 : Self.measured(cue.move, side: cue.side) ?? Self.lengths[move] ?? 130
    if cue.swinging {
      swung += 1
      over = 0
      return max(0, length - swung)
    }
    if swung > 0 {
      over += 1
      return max(0, 3 - over)
    }
    if cue.saying {
      printed += 1
      if last >= 0, cue.left < last {
        // Learn the text speed from the letters as they come.
        letter += (min(9, max(0.5, printed / (last - cue.left))) - letter) * 0.4
        printed = 0
      }
      last = cue.left
      return cue.left * letter + Self.handover + (Self.preface[move] ?? 0) + length
    }
    quiet += 1
    return max(1, Self.handover + (Self.preface[move] ?? 0) - quiet) + length
  }
}
