import simd

// Keep the last displayed pose, rather than the last cartridge sample.
// Consecutive replies, an early menu or a faint can all retire one subject
// before a camera move has completed. Preserve velocity limits at the splice.
struct BattleLens {
  var tick: Int
  var aspect: Float
  var center: SIMD3<Float>
  var values: SIMD4<Float>  // azimuth, incline, roll, half height

  // Ease the rate-limited guide a second time. A sudden change in subject
  // can move the guide at full speed, but the lens accelerates into the pan
  // and coasts to a stop. The two stages never overshoot a stationary goal.
  private(set) var guideCenter: SIMD3<Float>?
  private(set) var guideValues: SIMD4<Float>?

  mutating func follow(_ previous: BattleLens, pace: Float = 1) {
    let ticks = tick - previous.tick
    guard (0...10).contains(ticks), abs(aspect - previous.aspect) < 0.24 else { return }
    guard ticks > 0 else { self = previous; return }
    let response = 1 - powf(0.62, pace)
    let limit = SIMD4<Float>(0.032, 0.024, 0.016, 0.061) * pace
    let goal = center
    var framing = values
    var point = previous.guideCenter ?? previous.center
    var guide = previous.guideValues ?? previous.values
    let turn = framing.x - guide.x
    framing.x = guide.x + atan2(sin(turn), cos(turn))
    center = previous.center
    values = previous.values
    // Run once per cartridge tick, including when a display frame was missed.
    for _ in 0..<ticks {
      let delta = goal - point
      point += delta * min(response, 0.15 * pace / max(0.001, length(delta)))
      guide += simd_clamp((framing - guide) * response, -limit, limit)
      center += (point - center) * response
      values += (guide - values) * response
    }
    guideCenter = point
    guideValues = guide
  }

  // Draw one cartridge tick behind the simulation, even when a refresh
  // spans two ticks. A pose swap need not interrupt a continuous pan.
  func between(_ before: BattleLens, fraction: Float) -> BattleLens? {
    let gap = tick - before.tick
    guard (1...3).contains(gap), abs(before.aspect - aspect) < 0.1,
      fraction >= 0, fraction < 1 else { return nil }
    let back = (1 - fraction) / Float(gap)
    var result = self
    result.aspect += (before.aspect - aspect) * back
    result.center += (before.center - center) * back
    result.values += (before.values - values) * back
    return result
  }
}

extension Encounter {
  func composeBattle(
    _ poses: [Int32: Pose], aspect: Float, quiet: Bool, center: inout SIMD3<Float>,
    theta: inout Float, slope: inout Float, roll: inout Float, size: inout Float
  ) {
    typealias V3 = SIMD3<Float>
    // A tall opponent can cross the HP strip even before the send-out
    // bounce. Frame the neutral silhouette once, without chasing each
    // animated vertex. The lens damps changes on switches and reversals.
    let turn = duel.active && duel.lesson == nil && duel.safari == nil && duel.capture == nil
      && take == nil && finish == nil && wallyIntro == nil
    // Keep authored cameras for scripted scenes. For normal combat the
    // action plays within one composition, including the handoff to menus.
    let shot = turn ? nil : self.shot.flatMap { $0.move == .tailWhip ? nil : $0 }
    let crest = duel.costumes[foeSlot]?.pack.standingHeight ?? 0
    let headroom = min(1, max(0, crest - 1.73))
    let panorama = smooth(aspect, 0.78, 1.14)
    guard inBattle, !quiet else {
      if inBattle, duel.active, !duel.trainer.isEmpty {
        center = V3(9.25, 0.88, 15.1)
        theta = -0.17
        slope = 0.35
        size = max(1.63, 2.64 / aspect)
        center.y += headroom * panorama * 0.50
        size += headroom * panorama * 0.53
      }
      stage.compose(self, aspect: aspect, center: &center, theta: &theta, slope: &slope, size: &size)
      battleLens = nil
      return
    }
    if turn {
      let introduction: Float = releaseFrame == 0 ? 1 : sending ? 1 - smooth(throwTime, 26, 85) : 0
      stage.composeTurn(aspect, introduction: introduction, headroom: headroom,
        center: &center, theta: &theta, slope: &slope, size: &size)
      roll = 0
    } else if trainerOpening && releaseFrame < 63 {
      // Ease across the pitch while the trainer announces their lead.
      // The Go! line brings us back to the existing animated grip socket.
      let drift = smooth(Float(entrance), 0, 224)
      let travel = smooth(Float(entrance), 218, 334) * (1 - smooth(Float(releaseFrame), 0, 63))
      let ready = V3(7.29, 1.19, 15.56)
      let ball = V3(11.16, 0.82, 14.18)
      center = ready + (ball - ready) * travel
      center.y -= 0.22 * sin(.pi * travel)
      let frame = max(1.13, 0.94 / aspect)
      size = frame + 0.67 * sin(.pi * travel) + 0.28 * travel
      theta = 0.51 - 0.47 * travel - 0.18 * (1 - drift)
      slope = 0.10 + 0.18 * travel
    } else if let age = foeThrow, age >= 0, releaseFrame == 149 {
      // Only the second and subsequent opponents use the reverse insert.
      let t = Float(age)
      let weight = smooth(t, 0, 33) * (1 - smooth(t, 67, 110))
      center += (V3(11.04, 0.74, 14.22) - center) * weight
      size += (max(1.22, 1.28 / aspect) - size) * weight
      slope -= 0.18 * weight
      theta += 0.32 * weight
    } else if let beat = shot,
      let performer = poses[beat.side > 0 ? allySlot : foeSlot],
      let target = poses[beat.side < 0 ? allySlot : foeSlot]
    {
      let t = beat.performanceAge
      let hit = beat.impact
      let side = beat.side
      let src = performer.position
      let dst = target.position
      let leer = beat.move == .leer
      let start = smooth(t, 5, leer ? 65 : 91)
      let push = start * (1 - beat.resolve)
      let cross = beat.status ? smooth(t, 82, 139) : smooth(t, 91, 150)
      let attack = V3(src.x, (leer ? 1 : side > 0 ? 0.68 : 0.47) + performer.lift * 0.66, src.y)
      let defend = V3(dst.x, 0.55 + target.lift * 0.7, dst.y)
      var weight: Float = beat.status ? 0.08 + 0.43 * cross : 0.40 + 0.09 * cross
      var width: Float = beat.status ? 1.31 + 0.96 * cross : 1.86 - 0.56 * smooth(t, 109, 177)
      var floor: Float = 1.08
      var height: Float = 0
      var pitch = 0.42 + (beat.move == .pound ? 0.03 : 0.012) * cross
      var angle: Float = side > 0 ? 0.45 : -0.04
      angle += (0.34 - angle) * cross
      switch beat.move {
      case .rainDance:
        // Start with the scooping step, then follow the bank over both
        // fighters and leave space for the silver tops above their heads.
        let rain = smooth(t, 29, 80) * (1 - smooth(t, 166, 211))
        let drift = smooth(t, 61, 141)
        let lift = stormLift
        weight = 0.28 + 0.28 * drift
        width = 2.1 + 0.39 * rain + 0.13 * lift
        floor = 1.50 + 0.58 * rain + 0.52 * lift
        height = 0.35 + 0.39 * rain + 0.56 * lift
        pitch = 0.36 - 0.21 * rain
        angle = 0.24 + side * (0.23 * drift - 0.14)
      case .earthquake:
        // Follow the moving fault across the meadow. One kick at the
        // stamp and a deeper one at the far bank, then hold for landing.
        let run = smooth(t, 47, 132)
        let hitWave = smooth(hit, 0, 9)
        let stamp = smooth(t, 47, 55) * (1 - smooth(t, 55, 69))
        let jolt = smooth(hit, 2, 6) * (1 - smooth(hit, 6, 16))
        weight = 0.29 + 0.28 * run
        width = 2.01 + 0.11 * run + 0.49 * hitWave
        floor = 1.36 + 0.23 * run + 0.27 * hitWave
        angle = 0.25 - side * (0.34 - 0.55 * run)
        pitch = 0.41 + 0.29 * run - 0.27 * hitWave
        height = -0.10 + 0.19 * hitWave + 0.15 * jolt - 0.067 * stamp
        roll += side * push * (0.032 * stamp - 0.054 * jolt)
      case .eruption:
        // Lower the horizon under the rising bomb, track its apex, then
        // tilt into the fountain of shards as the defender is thrown up.
        let lift = smooth(t, 44, 125)
        let track = smooth(t, 126, 192)
        let fall = smooth(t, 170, 200)
        let recoil = smooth(hit, 2, 13)
        // Allow for the far tail before the tilt. Avoid chasing moving
        // wing tips with the lens during the drop.
        let near = BattleStage.body(ally.species, duel.costumes[allySlot])
        let far = BattleStage.body(foe.species, duel.costumes[foeSlot])
        let spread = smooth(max(far.half, far.back * 0.82), 1.24, 2.28)
        let large = spread * smooth(near.front, 0.82, 1.55)
        let reserve = large * (1 - 0.51 * fall)
        let wings = side < 0 ? spread * (1 - 0.83 * recoil) : 0
        weight = 0.30 + 0.39 * track - 0.13 * recoil + side * (0.12 * reserve + 0.08 * wings)
        width = 1.94 + 0.57 * lift - 0.33 * fall + 0.37 * recoil + 0.51 * reserve
        floor = 1.33 + 0.77 * lift - 0.45 * fall + 0.22 * recoil + 0.18 * wings
        height = 0.76 * lift - 0.62 * fall + 0.29 * recoil
        pitch = 0.44 - 0.26 * lift + 0.22 * fall
        angle = 0.25 + side * (0.17 * lift - 0.34 * track) + 0.10 * reserve
      case .skyAttack:
        // Keep the diving wing and its target together. Reach the wider
        // lens while the hawk is still poised, before the six-tick dive.
        let slot = side > 0 ? allySlot : foeSlot
        let id = side > 0 ? ally.species : foe.species
        let body = BattleStage.body(id, duel.costumes[slot])
        let spread = smooth(max(body.half, body.back * 0.64), 0.77, 2.25)
        let soar = smooth(t, 31, 102) * (1 - smooth(hit, 12, 32))
        let narrow = 1 - smooth(aspect, 0.70, 1.18)
        width += (2.04 + (0.36 + 0.48 * spread) * soar - width) * narrow
        floor += (1.49 + (0.37 + 0.36 * spread) * soar - floor) * narrow
        height = 0.21 * soar * narrow
        pitch += (0.32 - 0.17 * soar + 0.18 * smooth(hit, 1, 11) - pitch) * narrow
        angle += (0.26 + side * (0.20 * soar - 0.34 * smooth(hit, 3, 21)) - angle) * narrow
        weight += (0.42 + 0.14 * smooth(hit, 0, 6) - weight) * narrow
      case .hornAttack:
        // Stay on the two subjects through the small flick.
        let flick = smooth(t, 107, 176)
        width = 1.87 - 0.19 * flick
        floor = 1.29
        pitch = 0.33 - 0.09 * flick
      case .megahorn:
        let lower = smooth(t, 29, 96)
        let ram = smooth(t, 112, 186)
        let throwUp = smooth(hit, 4, 15)
        width = 2.21 + 0.13 * lower + 0.31 * throwUp
        floor = 1.64 + 0.16 * throwUp
        weight = 0.31 + 0.21 * ram
        height = 0.23 * throwUp
        pitch = 0.46 - 0.22 * lower - 0.09 * ram + 0.21 * throwUp
        angle = 0.24 + side * (0.31 * lower - 0.46 * ram)
      case .hornDrill:
        let spin = smooth(t, 45, 157)
        let lift = smooth(hit, 8, 21)
        width = 2.31 - 0.30 * spin + 0.34 * lift
        floor = 1.58
        pitch = 0.38 - 0.23 * spin + 0.19 * lift
        weight = 0.30 + 0.26 * spin
        angle = 0.23 + side * (0.38 - 0.69 * spin)
      case .drillPeck:
        let dive = smooth(t, 113, 191)
        let hop = smooth(hit, 9, 19)
        width = 2.16 - 0.17 * dive + 0.29 * hop
        floor = 1.84 - 0.37 * dive + 0.26 * hop
        pitch = 0.29 + 0.13 * dive - 0.14 * hop
        angle = 0.27 - side * (0.32 * dive - 0.19 * hop)
        weight = 0.35 + 0.22 * dive
      case .megaPunch:
        let brace = smooth(t, 77, 165)
        let roll = smooth(hit, 2, 14)
        width = 2.33 - 0.19 * brace + 0.27 * roll
        floor = 1.59 + 0.19 * roll
        pitch = 0.35 - 0.13 * brace + 0.21 * roll
        angle = 0.24 - side * (0.39 * brace - 0.34 * roll)
        weight = 0.29 + 0.14 * brace + 0.21 * roll
      case .megaKick:
        let draw = smooth(t, 40, 113)
        let cut = smooth(t, 122, 189)
        let rise = smooth(hit, 5, 16)
        width = 2.19 + 0.21 * draw + 0.14 * rise
        floor = 1.69 + 0.12 * rise
        height = 0.16 * (cut + rise)
        pitch = 0.45 - 0.33 * cut + 0.23 * rise
        angle = 0.32 + side * (0.25 * draw - 0.47 * cut)
        weight = 0.29 + 0.21 * cut
      case .rollingKick:
        let turn = smooth(t, 61, 195)
        width = 2.26
        floor = 1.52
        angle = 0.29 + side * (0.25 - 0.46 * turn)
        pitch = 0.41 - 0.17 * turn
      case .slash:
        let cross = smooth(t, 71, 186)
        width = 2.11 - 0.34 * cross
        floor = 1.43
        weight = 0.33 + 0.21 * cross
        pitch = 0.36 - 0.16 * cross
        angle = 0.32 + side * (0.31 * cross - 0.19)
      case .metalClaw:
        let rise = smooth(t, 37, 99)
        let slice = smooth(t, 104, 189)
        width = 2.14 - 0.31 * rise + 0.39 * slice
        floor = 1.58
        weight = 0.33 + 0.23 * slice
        pitch = 0.38 - 0.21 * rise + 0.14 * slice
        angle = 0.21 + side * (0.34 * rise - 0.47 * slice)
      case .crossChop:
        let open = smooth(t, 69, 133)
        let close = smooth(t, 132, 199)
        width = 2.23 - 0.14 * close
        floor = 1.74
        height = 0.13 * open
        pitch = 0.43 - 0.26 * open
        angle = -0.28 + 0.19 * close + 0.12 * side
        weight = 0.31 + 0.23 * close
      case .hyperFang:
        let grab = smooth(t, 89, 182)
        let pull = smooth(hit, 4, 13)
        width = 2.06 - 0.22 * grab + 0.29 * pull
        floor = 1.46
        pitch = 0.41 - 0.23 * grab + 0.14 * pull
        angle = 0.19 + side * (0.22 * grab - 0.47 * pull)
        weight = 0.37 + 0.19 * grab
      case .superFang:
        let open = smooth(t, 51, 117)
        let lock = smooth(t, 122, 190)
        width = 2.23 + 0.11 * open
        floor = 1.71 + 0.13 * open
        height = 0.21 * open
        pitch = 0.39 - 0.21 * open + 0.14 * lock
        angle = -0.21 - 0.23 * open + 0.29 * lock
        weight = 0.29 + 0.27 * lock
      case .poisonFang:
        let lift = smooth(t, 61, 126)
        let strike = smooth(t, 125, 198)
        let spill = smooth(hit, 3, 17)
        width = 2.11 - 0.27 * lift + 0.49 * spill
        floor = 1.63 + 0.24 * lift - 0.29 * strike
        height = 0.32 * lift - 0.31 * spill
        pitch = 0.29 - 0.14 * lift + 0.31 * spill
        angle = -0.19 - 0.16 * lift + 0.39 * spill
        weight = 0.31 + 0.26 * strike
      case .viceGrip, .clamp:
        let close = smooth(t, 71, 177)
        let tug = smooth(hit, 3, 16)
        width = 2.14 - 0.29 * close + 0.33 * tug
        floor = 1.49
        pitch = 0.46 - 0.19 * close
        angle = -0.31 + 0.17 * side * close
        weight = 0.31 + 0.21 * close
      case .guillotine:
        let open = smooth(t, 49, 144)
        let cut = smooth(t, 136, 197)
        width = 2.34 + 0.17 * open
        floor = 1.67 + 0.11 * open
        pitch = 0.31 + 0.13 * open - 0.27 * cut
        angle = 0.07 - 0.47 * open + 0.14 * cut
        weight = 0.29 + 0.23 * cut
      case .crabhammer:
        let up = smooth(t, 36, 112)
        let drop = smooth(hit, 2, 13)
        width = 2.36 - 0.23 * up + 0.41 * drop
        floor = 1.81 + 0.24 * up - 0.23 * drop
        height = 0.51 * (up - drop)
        pitch = 0.32 - 0.15 * up + 0.37 * drop
        angle = 0.23 + side * (0.31 * up - 0.47 * drop)
        weight = 0.31 + 0.23 * smooth(t, 131, 192)
      case .jumpKick:
        let lift = smooth(t, 45, 116)
        let dash = smooth(t, 113, 193)
        width = 2.06 + 0.31 * lift - 0.26 * dash
        floor = 1.63 + 0.21 * lift - 0.27 * dash
        height = 0.19 * lift
        angle = 0.24 + side * (0.27 * lift - 0.33 * dash)
        pitch = 0.32 - 0.14 * lift + 0.19 * dash
        weight = 0.36 + 0.17 * dash
      case .hiJumpKick, .bounce:
        let rise = smooth(t, 32, 132)
        let turn = smooth(t, 133, 196)
        let drop = smooth(hit, 0, 14)
        let heightGain: Float = beat.move == .bounce ? 0.53 : 0.39
        width = 2.39 - 0.19 * turn + 0.24 * drop
        floor = 1.71 + 0.57 * rise - 0.37 * drop
        height = heightGain * (rise - drop)
        angle = 0.23 + side * (0.19 * rise - 0.43 * turn)
        pitch = 0.37 - 0.23 * rise + 0.33 * drop
        weight = 0.31 + 0.19 * turn + 0.11 * drop
      case .slam:
        let leap = smooth(t, 44, 135)
        let land = smooth(hit, 1, 12)
        width = 2.16 + 0.23 * leap
        floor = 1.41 + 0.49 * leap - 0.33 * land
        height = 0.39 * (leap - land)
        pitch = 0.37 - 0.16 * leap + 0.26 * land
        weight = 0.33 + 0.23 * smooth(t, 113, 189)
      case .submission:
        let lock = smooth(t, 83, 169)
        let turn = smooth(hit, 1, 21)
        width = 2.24 - 0.23 * lock + 0.29 * turn
        floor = 1.57 + 0.16 * lock
        angle = 0.23 + side * (0.17 * lock - 0.57 * turn)
        pitch = 0.37 - 0.13 * lock + 0.31 * turn
      case .seismicToss:
        let arch = smooth(t, 59, 161)
        let rise = smooth(hit, 0, 12)
        let fall = smooth(hit, 13, 25)
        width = 2.46 + 0.31 * arch + 0.41 * fall
        floor = 1.86 + 0.39 * arch + 0.49 * (rise - fall)
        height = 0.31 * arch + 0.48 * rise - 0.69 * fall
        weight = 0.39 + 0.13 * arch + 0.13 * rise
        pitch = 0.43 - 0.24 * arch + 0.39 * fall
        angle = 0.27 + side * (0.27 * arch - 0.49 * rise)
      case .boneClub:
        let wind = smooth(t, 34, 108)
        let fall = smooth(hit, 0, 11)
        width = 2.13
        floor = 1.73 + 0.19 * wind - 0.34 * fall
        height = 0.34 * (wind - fall)
        weight = 0.31 + 0.24 * smooth(t, 109, 191)
        pitch = 0.31 - 0.19 * wind + 0.31 * fall
        angle = 0.27 + side * (0.21 * wind - 0.39 * fall)
      case .dizzyPunch:
        let hook = smooth(t, 93, 188)
        let spin = smooth(hit, 3, 18)
        width = 2.17 - 0.21 * hook + 0.32 * spin
        floor = 1.61
        weight = 0.39 + 0.23 * hook
        angle = 0.23 + side * (0.21 * hook - 0.39 * spin)
        pitch = 0.31 - 0.14 * hook + 0.23 * spin
      case .needleArm:
        let bloom = smooth(t, 61, 139)
        let fade = smooth(hit, 0, 14)
        width = 2.14 - 0.29 * bloom + 0.41 * fade
        floor = 1.51
        weight = 0.33 + 0.18 * bloom
        pitch = 0.31 + 0.14 * fade
        angle = 0.21 - side * (0.16 * bloom - 0.39 * fade)
      case .takeDown:
        let run = smooth(t, 47, 143)
        let strike = smooth(hit, 0, 13)
        width = 2.33 - 0.19 * run + 0.31 * strike
        floor = 1.51
        weight = 0.29 + 0.13 * run + 0.19 * strike
        pitch = 0.41 - 0.29 * run + 0.19 * strike
        angle = 0.19 + side * (0.21 * run - 0.36 * strike)
      case .thrash:
        let wind = smooth(t, 41, 98)
        let turn = smooth(t, 101, 197)
        width = 2.36 - 0.23 * turn
        floor = 1.61
        weight = 0.31 + 0.23 * turn
        pitch = 0.29 + 0.17 * wind - 0.23 * turn
        angle = 0.27 - side * (0.29 * wind - 0.43 * turn)
      case .rage:
        let brace = smooth(t, 65, 174)
        width = 1.94 - 0.21 * brace
        floor = 1.37
        pitch = 0.34 - 0.13 * brace
        angle = -0.37 + 0.23 * smooth(hit, 1, 11)
      case .skullBash:
        let brace = smooth(t, 54, 119)
        let charge = smooth(t, 128, 193)
        width = 2.13 - 0.19 * brace + 0.29 * charge
        floor = 1.53
        angle = 0.21 + side * (0.21 * brace - 0.36 * charge)
        pitch = 0.37 - 0.21 * charge
        weight = 0.29 + 0.23 * charge
      case .thief:
        let dash = smooth(t, 93, 163)
        let swipe = smooth(hit, 0, 12)
        width = 2.19 + 0.23 * dash
        floor = 1.49
        weight = 0.26 + 0.29 * dash
        pitch = 0.39 - 0.21 * dash + 0.16 * swipe
        angle = 0.21 - side * (0.16 * dash - 0.41 * swipe)
      case .returnHit:
        let raise = smooth(t, 41, 127)
        let flower = smooth(hit, 1, 13)
        width = 2.14 - 0.19 * raise + 0.49 * flower
        floor = 1.71
        height = 0.21 * raise
        pitch = 0.31 - 0.13 * raise + 0.24 * flower
        weight = 0.27 + 0.26 * smooth(t, 111, 193)
        angle = 0.21 + side * (0.21 * raise - 0.33 * flower)
      case .frustration:
        let knot = smooth(t, 43, 147)
        let release = smooth(hit, 1, 16)
        width = 2.21 - 0.39 * knot + 0.41 * release
        floor = 1.53
        pitch = 0.43 - 0.23 * knot + 0.16 * release
        weight = 0.27 + 0.26 * smooth(t, 111, 193)
      case .covet:
        let nod = smooth(t, 53, 135)
        let snatch = smooth(hit, 1, 13)
        width = 2.09 - 0.37 * nod + 0.29 * snatch
        floor = 1.53
        height = 0.19 * nod
        pitch = 0.37 - 0.17 * nod + 0.23 * snatch
        weight = 0.29 + 0.23 * smooth(t, 121, 193)
      case .lick:
        let reach = smooth(t, 89, 177)
        width = 1.97 - 0.31 * reach
        floor = 1.41
        pitch = 0.34 - 0.11 * reach
        angle = 0.29 + 0.23 * reach
      case .constrict:
        let grip = smooth(t, 69, 157)
        let wind = smooth(hit, 2, 16)
        width = 2.11 - 0.23 * grip
        floor = 1.53
        pitch = 0.29 + 0.17 * wind
        angle = 0.18 - side * (0.21 * grip - 0.39 * wind)
        weight = 0.33 + 0.27 * grip
      case .smellingSalt:
        let slap = smooth(t, 98, 188)
        width = 2.21 - 0.31 * slap
        floor = 1.54
        pitch = 0.36 - 0.11 * slap
        angle = 0.21 - 0.29 * slap
        weight = 0.31 + 0.21 * slap
      case .struggle:
        width = 2.09
        floor = 1.41
        pitch = 0.39 - 0.11 * smooth(t, 71, 173)
        weight = 0.37 + 0.13 * smooth(t, 113, 191)
      case .reversal:
        let crouch = smooth(t, 42, 136)
        let lift = smooth(hit, 1, 13)
        width = 2.27 - 0.17 * crouch + 0.23 * lift
        floor = 1.63 + 0.31 * lift
        height = -0.09 * crouch + 0.31 * lift
        angle = 0.31 + side * (0.21 * crouch - 0.46 * lift)
        pitch = 0.44 - 0.24 * crouch
        weight = 0.33 + 0.21 * smooth(t, 109, 191)
      case .revenge:
        let lock = smooth(t, 69, 151)
        let recoil = smooth(hit, 2, 14)
        width = 2.31 - 0.41 * lock + 0.51 * recoil
        floor = 1.51 + 0.17 * recoil
        angle = -0.19 - 0.21 * lock + 0.37 * recoil
        pitch = 0.37 - 0.16 * lock + 0.17 * recoil
        weight = 0.29 + 0.23 * smooth(t, 109, 191)
      case .endeavor:
        let gather = smooth(t, 51, 148)
        width = 2.23 - 0.19 * gather
        floor = 1.51
        angle = 0.19 + 0.29 * gather
        pitch = 0.39 - 0.19 * gather
      case .dynamicPunch:
        // See the fist edge-on as it coils, then open the spiral.
        let turn = smooth(t, 69, 177)
        let unwind = smooth(hit, 3, 14)
        width = 2.24 - 0.16 * turn + 0.29 * unwind
        floor = 1.55 + 0.18 * unwind
        weight = 0.29 + 0.12 * turn + 0.19 * unwind
        pitch = 0.37 - 0.18 * turn + 0.15 * unwind
        angle = 0.21 + side * (0.34 * turn - 0.58 * unwind)
      case .superpower:
        // Leave headroom for the throw. Follow the descent and raise
        // the lens over the landing to reveal the ring of broken earth.
        let brace = smooth(t, 47, 112)
        let catchUp = smooth(t, 123, 190)
        let land = smooth(hit, 12, 25)
        width = 2.36 - 0.21 * brace + 0.52 * land
        floor = 1.65 + 0.24 * catchUp
        weight = 0.33 + 0.19 * catchUp + 0.10 * land
        height = 0.22 * (catchUp - land)
        pitch = 0.46 - 0.27 * brace + 0.42 * land
        angle = 0.26 - side * (0.28 * catchUp - 0.33 * land)
      case .blazeKick:
        let rise = smooth(t, 66, 133)
        let hook = smooth(t, 162, 197)
        let open = smooth(hit, 4, 16)
        width = 2.32 - 0.23 * rise + 0.24 * open
        floor = 1.76 - 0.11 * rise + 0.18 * open
        weight = 0.31 + 0.24 * hook
        height = 0.31 * rise
        angle = 0.32 - side * (0.22 * rise - 0.43 * hook)
        pitch = 0.35 - 0.14 * rise + 0.18 * open
      case .meteorMash:
        // Back away from the long forearms. Keep the shoulder and the
        // victim in frame while the fist travels through the last arc.
        let ready = smooth(t, 28, 128)
        let thrust = smooth(t, 161, 198)
        let breakaway = smooth(hit, 4, 14)
        width = 2.78 - 0.29 * ready + 0.50 * breakaway
        floor = 1.92 - 0.12 * ready + 0.21 * breakaway
        weight = 0.22 + 0.29 * thrust
        height = 0.31 * ready + 0.14 * breakaway
        pitch = 0.36 - 0.21 * ready + 0.26 * breakaway
        angle = 0.37 - side * (0.29 * ready - 0.24 * thrust)
      case .firePunch:
        // Watch the low shoulder turn, then rise with the hook.
        let wind = smooth(t, 78, 156)
        let swing = smooth(t, 159, 199)
        let lift = smooth(hit, 4, 12)
        weight = 0.43 - 0.13 * wind + 0.26 * swing
        width = 1.91 - 0.32 * wind + 0.36 * lift
        floor = 1.41 - 0.23 * wind + 0.21 * lift
        height = -0.06 * wind + 0.13 * swing + 0.24 * lift
        angle = 0.25 + side * (0.28 * wind - 0.42 * swing)
        pitch = 0.28 - 0.13 * wind + 0.17 * lift
      case .icePunch:
        let cross = smooth(t, 141, 198)
        let shock = smooth(hit, 4, 14)
        weight = 0.31 + 0.21 * cross
        width = 1.96 - 0.48 * cross + 0.57 * shock
        floor = 1.42 - 0.28 * cross + 0.32 * shock
        angle = 0.31 + side * (0.21 * cross - 0.26 * shock)
        pitch = 0.38 - 0.13 * cross
      case .thunderPunch:
        let rise = smooth(t, 92, 155)
        let drop = smooth(t, 161, 198)
        let press = smooth(hit, 3, 12)
        weight = 0.36 + 0.19 * drop
        width = 1.87 - 0.14 * rise + 0.49 * press
        floor = 1.41 + 0.24 * rise - 0.29 * drop + 0.39 * press
        height = 0.25 * (rise - drop)
        pitch = 0.39 - 0.21 * rise + 0.29 * drop + 0.11 * press
        angle = 0.34 - 0.20 * side * drop
      case .iceBall:
        // Follow the tread into the strike. Open with the broken shell
        // so we see the rebound and both landings in a single shot.
        let rollIn = smooth(t, 48, 166)
        let shatter = smooth(hit, 2, 14)
        weight = 0.36 + 0.11 * rollIn
        width = 2.22 - 0.21 * rollIn + 0.73 * shatter
        floor = 1.44 + 0.18 * rollIn
        height = -0.08 + 0.17 * shatter
        angle = 0.24 + side * (0.12 - 0.21 * rollIn)
        pitch = 0.39 - 0.17 * rollIn + 0.16 * smooth(hit, 10, 24)
      case .machPunch:
        // A short lens push in time with the shoulder, then settle back.
        let snap = smooth(t, 104, 143)
        weight = 0.36 + 0.18 * snap
        width = 1.84 - 0.53 * snap
        floor = 1.29 - 0.18 * snap
        pitch = 0.35 - 0.13 * snap
        angle = 0.31 + side * 0.13 * (1 - snap)
      case .extremeSpeed:
        // Show the foot plants in one view. Only chase the last bound.
        let cut = smooth(t, 94, 143)
        let pass = smooth(t, 165, 199)
        weight = 0.47 + 0.13 * pass
        width = 2.06 - 0.33 * pass
        floor = 1.49 - 0.11 * pass
        angle = 0.17 + side * (0.21 - 0.37 * cut)
        pitch = 0.48 - 0.21 * pass
      case .voltTackle:
        let chase = smooth(t, 137, 193)
        let shock = smooth(hit, 3, 12)
        weight = 0.26 + 0.25 * chase
        width = 2.02 - 0.13 * chase + 0.42 * shock
        floor = 1.37 - 0.11 * chase + 0.36 * shock
        pitch = 0.25 - 0.08 * chase + 0.27 * shock
        height = 0.18 * shock
        angle = 0.31 + side * (0.19 - 0.29 * chase)
      case .rockTomb:
        // Raise the sightline to catch the falling slabs. Each lands 39
        // frames apart, then the final boulder waits for the real HP write.
        let lock = smooth(t, 46, 132)
        let fall = smooth(t, 248, 304)
        weight = 0.43 + 0.51 * lock
        width = 2.05 - 0.34 * lock
        floor = 1.68 - 0.22 * fall
        height = lock * (0.45 - 0.26 * fall)
        pitch = 0.35 - 0.22 * lock + 0.31 * fall
        angle = 0.22 * side * lock
        for i in 0..<4 {
          let landing = t - (133 + 39 * Float(i))
          let thud = sin(.pi * smooth(landing, 0, 13))
          height -= 0.058 * thud
          roll += (i.isMultiple(of: 2) ? 0.021 : -0.021) * thud
        }
      case .rockThrow:
        let track = smooth(t, 88, 172)
        weight = 0.21 + 0.57 * track
        width = 1.77 + 0.32 * sin(.pi * track)
        floor = 1.47
        height = 0.37 * sin(.pi * track)
      case .absorb:
        weight = 0.5 + 0.06 * smooth(t, 0, 88) - 0.24 * smooth(hit, 0, 65)
        floor = 1.45
        width = 2.15
      case .block, .sandAttack, .stringShot:
        // Ride the spray until the last grains settle. Following the
        // first ones cuts off the tail during the thrower's pivot.
        let sand = beat.move == .sandAttack
        let travel = smooth(t, 43, beat.move == .stringShot ? 158 : sand ? 132 : 103)
        weight = 0.21 + (sand ? 0.37 : 0.51) * travel
        width = 1.55 + 0.59 * sin(.pi * travel)
        pitch = 0.28 + 0.14 * travel
        if sand {
          width += 0.19 * travel
          height -= 0.25 * travel * panorama
        }
      case .hydroCannon:
        // Leave air above the gun, then room for the eruption and the toss.
        let shot = smooth(hit, 0, 9)
        weight = 0.47 + 0.15 * shot
        width = 1.62 + 0.13 * shot
        floor = 1.30 + 0.16 * shot
        height = 0.14 + 0.10 * shot
      case .flash:
        // Sit close on the bud, then pull out to take in both of them as it
        // goes off and stay with the one who cannot see.
        let burst = smooth(t, 100, 118)
        let linger = smooth(t, 140, 176)
        weight = 0.24 + 0.20 * burst + 0.20 * linger
        width = 1.58 + 0.40 * burst - 0.24 * linger
        floor = 1.36 + 0.24 * burst - 0.12 * linger
        height = 0.14
        pitch = 0.36
      case .magicalLeaf:
        // Headroom for the wheel, then follow the hunt down the lane.
        let wheel = smooth(t, 76, 128)
        let chase = smooth(hit, 17, 31)
        weight = 0.22 + 0.24 * wheel + 0.14 * chase
        width = 1.74 + 0.30 * wheel - 0.16 * chase
        floor = 1.44 + 0.30 * wheel - 0.12 * chase
        height = 0.10 + 0.20 * wheel - 0.12 * chase
        pitch = 0.40
      case .attract:
        // Start on the caster's heartbeat, follow the kiss, then give the
        // closing frame and its fountain room above the target.
        let chase = smooth(t, 58, 96)
        let hold = smooth(t, 100, 128)
        weight = 0.22 + 0.24 * chase + 0.26 * hold
        width = 1.50 + 0.26 * chase + 0.22 * hold
        floor = 1.36 + 0.14 * hold
        height = 0.10 + 0.13 * chase + 0.10 * hold
        pitch = 0.32
        angle = 0.34
      case .taunt:
        // Sit with the finger, then swing across to the boil.
        let swing = smooth(t, 92, 136)
        weight = 0.32 + 0.23 * swing
        width = 1.62 + 0.26 * swing
        floor = 1.34 + 0.08 * swing
        height = 0.26 + 0.08 * swing
        pitch = 0.32
        angle = 0.34
      case .psychic, .futureSight:
        // Keep the open lotus and the last hour marks inside a narrow frame.
        weight += 0.08 * cross
        width = 1.94 - 0.24 * smooth(t, 109, 177)
      case .fakeOut:
        // Keep the whole burst inside the frame.
        width = 1.86 - 0.30 * smooth(t, 109, 177)
        height = 0.14 * smooth(t, 40, 92)
      case .faintAttack:
        // Leave the target exposed on one side and headroom for what
        // stands up behind it.
        let stalk = smooth(t, 84, 140) * (1 - smooth(hit, 7, 22))
        weight = 0.40 + 0.38 * stalk
        width = 1.78 - 0.10 * stalk
        floor = 1.30 + 0.16 * stalk
        height = 0.34 * stalk
      case .brickBreak:
        // Stand off to the side of the wall, with air above for the hand.
        let build = smooth(t, 38, 112)
        weight = 0.42 + 0.10 * build
        width = 1.92 - 0.10 * smooth(t, 132, 176) + 0.10 * smooth(hit, 4, 16)
        floor = 1.44
        height = 0.17
      case .skyUppercut:
        // Look up in time to see the clouds close, then follow the throw.
        let gather = smooth(t, 34, 104)
        let throwUp = smooth(hit, 2, 12) * (1 - smooth(hit, 22, 35))
        weight = 0.40 + 0.14 * gather
        width = 1.92 + 0.16 * throwUp
        floor = 1.60 + 0.20 * throwUp
        height = 0.50 * gather + 0.06 * throwUp
        pitch = 0.42 - 0.12 * gather
      case .razorLeaf:
        // Headroom for the wings and the shears, then down the lane with them.
        let wings = smooth(t, 30, 84)
        let chase = smooth(hit, 2, 16)
        weight = 0.30 + 0.10 * wings + 0.18 * chase
        width = 1.82 + 0.16 * wings
        floor = 1.48 + 0.14 * wings
        height = 0.10 + 0.24 * wings - 0.16 * chase
        pitch = 0.40
      case .vineWhip:
        // Air over the shoulders for the vines, a little more for the last blow.
        let reared = smooth(t, 20, 60)
        weight = 0.34 + 0.12 * smooth(hit, 0, 6)
        width = 1.86 + 0.16 * reared
        floor = 1.50 + 0.14 * reared
        height = 0.10 + 0.20 * reared - 0.08 * smooth(hit, 32, 44)
        pitch = 0.40
      case .willOWisp:
        // Room over the caster for the lights, then follow them across.
        let chase = smooth(t, 84, 142)
        let settle = smooth(t, 190, 214)
        weight = 0.20 + 0.46 * chase + 0.12 * settle
        width = 1.62 + 0.16 * chase + 0.14 * sin(.pi * chase)
        floor = 1.40
        height = 0.22 - 0.08 * settle
        pitch = 0.33
        angle = 0.34
      case .dragonRage:
        // Look up as the dragon rears, then keep the whole pillar in the shot.
        let rear = max(smooth(t, 40, 118), smooth(hit, 1, 12))
        let lunge = smooth(hit, 0, 9)
        weight = 0.30 + 0.14 * rear + 0.18 * lunge
        width = 1.90 + 0.14 * lunge
        floor = 1.52 + 0.22 * rear
        height = 0.10 + 0.42 * rear - 0.06 * lunge
        pitch = 0.34
      case .whirlpool:
        // Follow the water down the lane, then look over the near rim.
        let ring = max(smooth(t, 34, 100), smooth(hit, 0, 8))
        let throwUp = smooth(hit, 32, 40) * (1 - smooth(hit, 48, 60))
        weight = 0.34 + 0.34 * ring
        width = 1.80 + 0.06 * ring + 0.10 * throwUp
        floor = 1.24 + 0.24 * throwUp
        height = 0.04 + 0.24 * throwUp
        pitch = 0.42 + 0.06 * ring
      case .bubbleBeam:
        // Sit with the swarm, then leave air for the ride.
        let away = smooth(hit, 10, 26)
        weight = 0.38 + 0.36 * away
        width = 1.70 + 0.12 * away
        floor = 1.22 + 0.24 * away
        height = 0.10 + 0.22 * away
        pitch = 0.36
      case .charge:
        // Low on the scuffing feet, then back for the hoop and the ground.
        let up = smooth(t, 44, 96)
        let near = smooth(t, 196, 226)
        weight = 0
        width = 1.30 + 0.26 * up - 0.14 * near
        floor = 1.36 + 0.34 * up - 0.18 * near
        height = 0.10 + 0.40 * up - 0.24 * near
        pitch = 0.26
        angle = 0.24 * side
      case .wrap:
        // Follow the sash down the lane, then hold both ends of it.
        let go = smooth(t, 56, 124)
        weight = 0.34 + 0.18 * go
        width = 1.74 + 0.04 * go
        floor = 1.36
        height = 0.06
        pitch = 0.36
      case .bind:
        // High enough to read the ring in the grass.
        let lay = smooth(t, 60, 130)
        weight = 0.40 + 0.12 * lay
        width = 1.80 + 0.06 * lay
        floor = 1.38
        height = 0.02
        pitch = 0.42
      case .uproar:
        // Start low on the stomps, then follow the pressure front.
        let travel = smooth(t, 67, 145)
        let burst = smooth(hit, 1, 12)
        weight = 0.28 + 0.25 * travel + 0.08 * burst
        width = 1.87 + 0.27 * travel + 0.18 * burst
        floor = 1.42 + 0.18 * travel + 0.19 * burst
        height = 0.04 + 0.16 * burst
        pitch = 0.27 + 0.15 * travel
      case .perishSong:
        // The tolls arrive on both sides. Hold both orbits until they fall.
        let ring = smooth(t, 33, 91)
        let drop = smooth(t, 165, 184)
        weight = 0.29 + 0.21 * ring
        width = 1.94 + 0.73 * ring
        floor = 1.46 + 0.50 * ring
        height = 0.16 + 0.33 * ring - 0.37 * drop
        pitch = 0.30 + 0.17 * drop
        angle = side * (0.26 - 0.21 * ring)
      case .explosion:
        // Sit with it while it builds. Pull back with the front, look up after
        // the cloud, then come down to the crater.
        let build = smooth(t, 60, 170)
        let boom = smooth(beat.novaAge, -1, 9)
        let settle = smooth(beat.novaAge, 46, 68)
        weight = side > 0 ? 0.39 : 0.45
        width = 2.12 - 0.06 * build + 0.36 * boom - 0.24 * settle
        floor = 1.52 - 0.06 * build + 0.72 * boom - 0.36 * settle
        height = 0.10 + 0.08 * build + 0.44 * boom - 0.42 * settle
        pitch = 0.40 - 0.06 * boom
      case .selfDestruct:
        // Keep the whole coil in the picture, then room for the streamers.
        let boom = smooth(beat.novaAge, -1, 8)
        let settle = smooth(beat.novaAge, 40, 58)
        weight = 0.34 + 0.12 * boom - 0.08 * settle
        width = 2.02 + 0.22 * boom - 0.16 * settle
        floor = 1.44 + 0.46 * boom - 0.28 * settle
        height = 0.06 + 0.40 * boom - 0.26 * settle
        pitch = 0.46 - 0.08 * boom
      case .blastBurn:
        // Leave headroom for the column before it exists.
        let ground = smooth(t, 58, 118)
        weight = 0.38 + 0.22 * ground
        width = 1.92 + 0.20 * smooth(t, 118, 186)
        floor = 1.62
        height = 0.16 * smooth(t, 118, 186)
        pitch = 0.44
      case .steelWing:
        // Headroom for the raised wings, then stay wide for the ploughing.
        let blow = smooth(hit, 0, 8)
        weight = 0.24 + 0.36 * blow
        width = 1.72
        floor = 1.42
        height = 0.26 * (1 - blow)
      case .airCutter, .aeroblast:
        // Keep the whole wind lane in the shot.
        let shot = smooth(hit, 0, 10)
        weight = 0.40 + 0.18 * shot
        width = 1.66
        floor = 1.36
        height = 0.12
      case .shadowPunch:
        // Follow the hand down the lane, then make room for the launch.
        let track = smooth(t, 40, 112)
        let toss = smooth(hit, 0, 9) * (1 - smooth(hit, 20, 37))
        weight = 0.40 + 0.22 * track
        width = 1.78 - 0.12 * track + 0.12 * toss
        floor = 1.34 + 0.16 * toss
        height = 0.04 + 0.26 * toss
      case .curse:
        let pace = t * 276 / beat.statusDuration
        if beat.scriptMove < 0 {
          weight = 0.10
          width = 1.78
          floor = 1.56
          height = 0.20
          angle = 0.30
          pitch = 0.36
        } else {
          // Stay with the nail until the spirit has turned to look, then go
          // down the lane with it.
          let chase = smooth(pace, 176, 214)
          weight = 0.36 + 0.40 * chase
          width = 1.66 + 0.10 * sin(.pi * chase)
          floor = 1.40
          height = 0.16 - 0.04 * chase
          angle = 0.34
          pitch = 0.34
        }
      case .frenzyPlant:
        // Travel with the roots, then leave headroom for the hammer.
        let ground = smooth(t, 58, 122)
        weight = 0.36 + 0.26 * ground
        width = 1.92 + 0.22 * smooth(t, 104, 176) + 0.12 * smooth(hit, 2, 18)
        floor = 1.66 + 0.12 * smooth(hit, 2, 18)
        height = 0.24 * smooth(t, 104, 176) + 0.22 * smooth(hit, 2, 18) * (1 - smooth(hit, 26, 44))
        pitch = 0.42
      case .stomp:
        // Headroom for the raised foot, then stay wide for the splash.
        let blow = smooth(hit, 0, 8)
        weight = 0.52 + 0.22 * smooth(t, 84, 150)
        width = 1.74
        floor = 1.52 - 0.12 * blow
        height = 0.52 * smooth(t, 84, 146) * (1 - blow) + 0.08 * blow
        pitch = 0.33
      case .bodySlam:
        // Tilt up after the jump, then drop with the body.
        let blow = smooth(hit, 0, 7)
        weight = 0.45 + 0.27 * smooth(t, 104, 170)
        width = 1.86
        floor = 1.60
        height = 0.34 * smooth(t, 104, 160) * (1 - blow) + 0.10 * blow
        pitch = 0.33 + 0.05 * blow
      case .healBell:
        // Room for the arch and the notes, with a small push on the last toll.
        let grown = smooth(t, 24, 70)
        weight = 0
        width = 1.24
        floor = 1.36 + 0.20 * grown - 0.05 * smooth(t, 150, 182)
        height = 0.10 + 0.42 * grown
        pitch = 0.24
        angle = 0.24 * side
      case .refresh:
        // Sit close for the blots, then ease back before the water lets go.
        let back = smooth(t, 70, 122)
        weight = 0
        width = 1.18 + 0.34 * smooth(t, 112, 132) * (1 - smooth(t, 172, 204))
        floor = 1.06 + 0.34 * back - 0.14 * smooth(t, 186, 212)
        height = 0.02 + 0.22 * back
        pitch = 0.30
        angle = 0.24 * side
      case .painSplit:
        // Hold both fighters and the knot between them. Tighten a little
        // while it swells, then stand back for the two landings.
        let build = smooth(t, 60, 150)
        weight = 0.40 + 0.10 * build
        width = 2.06 - 0.16 * build + 0.14 * smooth(hit, 8, 17)
        floor = 1.42
        height = 0.24
        pitch = 0.32
        angle = 0.30
      case .trick, .rolePlay, .skillSwap:
        // Room for the orbit, and for the emblems over either head.
        let open = smooth(t, 20, 74)
        weight = 0.30 + 0.20 * open
        width = 1.86 + 0.18 * open
        floor = 1.42 + 0.06 * open
        height = 0.16 + 0.14 * open
        pitch = 0.30
        angle = 0.30
      case .snore:
        // Room over the sleeper for the floating letters, then swing to the
        // slam and stay for the boards coming down.
        let shot = smooth(hit, 1, 11)
        weight = 0.34 + 0.24 * shot
        width = 1.86 - 0.12 * smooth(t, 140, 180) + 0.10 * shot
        floor = 1.46
        height = 0.24 - 0.10 * shot
        pitch = 0.38
      case .sleepTalk:
        // Tilt up as the dream fills, come back down with the star.
        let grown = smooth(t, 26, 66) * (1 - 0.40 * smooth(t, 156, 184))
        weight = 0.05
        width = 1.40
        floor = 1.30 + 0.26 * grown
        height = 0.12 + 0.60 * grown
        pitch = 0.24
        angle = 0.24 * side
      case .detect:
        // Wide enough to see each strike coming, low enough for the hop.
        weight = 0.12
        width = 1.62
        floor = 1.36
        height = 0.10
        pitch = 0.36
        angle = 0.26 * side
      case .endure:
        // Headroom for the falling yokes, then room for the stones to fly.
        let free = smooth(t, 140, 156)
        weight = 0.05
        width = 1.52 + 0.22 * free
        floor = 1.28 + 0.16 * free
        height = 0.10
        pitch = 0.38
        angle = 0.24 * side
      case .ironTail:
        // Clear the raised hammer, then follow its arc to the ground.
        let raise = smooth(t, 50, 103)
        let fall = smooth(hit, 1, 12)
        weight = 0.32 + 0.28 * fall
        width = 1.89 + 0.22 * raise
        floor = 1.42 + 0.56 * raise - 0.25 * fall
        height = 0.08 + 0.39 * raise - 0.42 * fall
        pitch = 0.37 - 0.13 * raise + 0.20 * fall
      case .poisonTail:
        // Low and close to the coil, then across with the cut.
        let cut = smooth(hit, 0, 9)
        weight = 0.30 + 0.28 * cut
        width = 1.78
        floor = 1.36
        height = 0.02
        pitch = 0.40
      case .morningSun:
        // Low and wide for the horizon, then stay back for the open corona.
        let up = smooth(t, 30, 104)
        weight = 0
        width = 1.30 + 0.22 * up
        floor = 1.40 + 0.26 * up - 0.10 * smooth(t, 176, 216)
        height = 0.16 + 0.42 * up
        pitch = 0.20
        angle = 0.24 * side
      case .moonlight:
        // Room above for the moon, then ease in on the pool.
        let up = smooth(t, 24, 92)
        let near = smooth(t, 168, 214)
        weight = 0
        width = 1.34 + 0.16 * up
        floor = 1.42 + 0.26 * up - 0.14 * near
        height = 0.14 + 0.46 * up - 0.10 * near
        pitch = 0.24
        angle = 0.24 * side
      case .stockpile:
        // Room for the whole ring, then in close for the three gulps.
        let open = smooth(t, 14, 56)
        let close = smooth(t, 134, 160)
        weight = 0.02
        width = 1.62 - 0.22 * close
        floor = 1.42 + 0.20 * open - 0.06 * close
        height = 0.14 + 0.16 * open - 0.06 * close
        pitch = 0.34
        angle = 0.24 * side
      case .spitUp:
        // Hold on the loaded muzzle with the target in the frame, then stay
        // wide enough for the last splash.
        let load = smooth(t, 60, 130)
        let shot = smooth(hit, 0, 14)
        weight = 0.40 + 0.08 * load + 0.12 * shot
        width = 2.02 - 0.08 * load + 0.06 * shot
        floor = 1.52
        height = 0.26
        pitch = 0.32
        angle = side > 0 ? 0.56 : 0.30
      case .swallow:
        // Headroom for the drop, then come down with it to the flowers.
        let rise = smooth(t, 20, 66)
        let down = smooth(t, 108, 146)
        weight = 0
        width = 1.50
        floor = 1.34 + 0.32 * rise - 0.16 * down
        height = 0.10 + 0.52 * rise - 0.38 * down
        pitch = 0.28 + 0.10 * down
        angle = 0.24 * side
      case .crushClaw:
        // Room above the target for the open hand, then drop with it.
        let hang = smooth(t, 54, 124)
        let grip = smooth(hit, 0, 7)
        weight = 0.44 + 0.30 * hang
        width = 1.92
        floor = 1.40 + 0.22 * hang - 0.16 * grip
        height = 0.52 * hang - 0.30 * hang * grip
        pitch = 0.36
      case .furySwipes:
        // Stay tight on the scuffle, then let the last cross breathe.
        let close = smooth(t, 96, 160)
        weight = 0.34 + 0.24 * close
        width = 1.74 - 0.16 * close
        floor = 1.32
        height = 0.10
        pitch = 0.33
      case .psychoBoost:
        // Take in the crystal over the lane, then leave room for the hang.
        let build = smooth(t, 52, 120)
        let hang = smooth(hit, 5, 13)
        weight = 0.30 + 0.18 * build + 0.07 * hang
        width = 1.90 + 0.10 * build + 0.18 * hang
        floor = 1.56 + 0.18 * hang
        height = 0.16 + 0.12 * build + 0.12 * hang * (1 - smooth(hit, 29, 42))
        pitch = 0.36
      case .psybeam:
        // Hold the whole braid, then leave room behind the target for the fan.
        let braid = smooth(t, 78, 140)
        let throughShot = smooth(hit, 3, 10)
        weight = 0.40 + 0.10 * braid + 0.15 * throughShot
        width = 1.80 + 0.06 * braid + 0.46 * throughShot
        floor = 1.44 + 0.28 * throughShot
        height = 0.12 + 0.10 * throughShot
        pitch = 0.36
      case .psywave:
        // Look down the cloth, then up with the toss.
        let roll = smooth(t, 40, 120)
        let toss = smooth(hit, 3, 9) * (1 - smooth(hit, 24, 38))
        weight = 0.36 + 0.13 * roll + 0.10 * toss
        width = 1.84
        floor = 1.44 + 0.16 * toss
        height = 0.02 + 0.24 * toss
        pitch = 0.46
      case .doubleTeam:
        // Start on the user, then stand back for the ring around the target.
        let ring = smooth(t, 26, 66) * (1 - smooth(t, 190, 222))
        weight = 0.16 + 0.54 * ring
        width = 2.10 + 1.50 * ring
        floor = 1.50 + 0.66 * ring
        height = 0.16 + 0.24 * ring
        pitch = 0.34 + 0.14 * ring
        angle = 0.30
      case .agility:
        // Close on the collars, wide for the laps, back in for the landing.
        let race = smooth(t, 58, 92) * (1 - smooth(t, 168, 206))
        weight = 0.14 + 0.54 * race
        width = 2.10 + 1.30 * race
        floor = 1.42 + 0.60 * race
        height = 0.14 + 0.26 * race
        pitch = 0.32 + 0.12 * race
        angle = 0.30
      case .smog:
        // Watch the ring leave the lips, then stand back from the bank.
        let bank = smooth(t, 96, 150)
        let boil = smooth(hit, 8, 26)
        weight = 0.40 + 0.20 * bank
        width = 1.62 + 0.24 * bank + 0.12 * boil
        floor = 1.36 + 0.14 * bank
        height = 0.10 + 0.08 * bank + 0.08 * boil
        pitch = 0.37
      case .sludge:
        // Hold on the mouthful, then make room for the arc and the coil.
        let pour = smooth(hit, 0, 10)
        weight = 0.36 + 0.20 * pour
        width = 1.60 + 0.26 * pour
        floor = 1.34 + 0.12 * pour
        height = 0.12
        pitch = 0.37
      case .thunder:
        // Start on the caster and rise with the storm, so that the cloud and
        // the whole length of the bolt are in the picture when it falls.
        let up = max(smooth(t, 34, 150), smooth(hit, 0, 5))
        let down = smooth(hit, 14, 34)
        weight = 0.34 + 0.24 * up
        width = 1.70 + 0.66 * up - 0.44 * down
        floor = 1.40 + 0.52 * up - 0.34 * down
        height = 0.10 + 0.98 * up - 0.62 * down
        pitch = 0.40 - 0.15 * up + 0.10 * down
      case .leer:
        floor = 0.82
        width = 0.86 + 1.27 * cross
      case .harden, .magicCoat:
        // These close around one body. Stay on its back edge while
        // the plates build, then read the lock from the front.
        let coat = beat.move == .magicCoat
        let lock = coat ? smooth(t, 75, 125) : smooth(t, 104, 141)
        weight = 0
        width = (coat ? 1.89 : 1.42) - 0.17 * lock
        floor = coat ? 1.34 : 1.12
        pitch = 0.38 - 0.11 * lock
        angle = side * (coat ? 0.21 - 0.26 * lock : 0.09 + 0.17 * lock)
        height = 0.085
      case .growth, .ingrain, .aromatherapy:
        // These grow from the caster's mark. Hold there through the
        // second bloom instead of crossing to the far end of the lane.
        let root = beat.move == .ingrain
        let scent = beat.move == .aromatherapy
        let bloom = smooth(t, 61, 146)
        weight = 0
        width = scent ? 1.84 : 1.68 - 0.07 * bloom
        floor = scent ? 1.39 : 1.28
        pitch = root ? 0.36 + 0.13 * bloom : 0.39 - 0.16 * bloom
        angle = side * (0.15 + 0.12 * bloom)
        height = root ? 0 : 0.14
      case .barrier:
        // Offset the camera to read the wall across its face, even when
        // the opponent casts. Never turn the wall to face the lens.
        weight = 0.14
        width = 1.68
        floor = 1.27
        angle = -0.20 + 0.13 * smooth(t, 69, 137)
        pitch = 0.31 - 0.071 * smooth(t, 51, 118)
      case .safeguard:
        weight = 0
        width = 1.64 - 0.18 * cross
        floor = 1.28
        pitch = 0.46 - 0.25 * smooth(t, 36, 112)
        angle = 0.23 * side * cross
        height = 0.15
      case .haze:
        let front = smooth(t, 44, 142)
        weight = 0.28 + 0.24 * front
        width = 2.15 + 0.37 * front
        floor = 1.45
        pitch = 0.27 + 0.24 * front
        angle = 0.17 + 0.15 * side * front
      case .waterSport:
        weight = 0.07
        width = 1.77 + 0.17 * cross
        floor = 1.34
        height = 0.11
        pitch = 0.31 + 0.09 * cross
        angle = 0.31 + side * (0.15 - 0.31 * smooth(t, 49, 117))
      case .withdraw, .acidArmor:
        let duck = smooth(t, 36, 89) * (1 - smooth(t, 137, 187))
        weight = 0
        width = 1.52 - 0.19 * duck
        floor = 1.17
        pitch = 0.28 + (beat.move == .withdraw ? 0.21 : 0.32) * duck
        height = 0.07 - 0.18 * duck
        angle = 0.23 * side * smooth(t, 48, 166)
      case .ironDefense:
        weight = 0.03
        width = 1.58 - 0.13 * cross
        floor = 1.14
        pitch = 0.29 - 0.17 * cross
        angle = side * (0.24 - 0.53 * smooth(t, 56, 149))
        height = 0.11
      case .wish:
        let rise = smooth(t, 70, 173)
        weight = 0.11 + 0.12 * rise
        width = 1.65 + 0.29 * rise
        floor = 1.37
        pitch = 0.22 - 0.19 * rise
        angle = side * (0.28 - 0.33 * rise)
        height = 0.21 + 0.47 * rise
      case .softboiled, .milkDrink:
        weight = beat.move == .softboiled ? 0.09 : 0.14
        width = 1.51 - 0.12 * cross
        floor = 1.29
        angle = 0.29 + 0.17 * cross
        pitch = 0.22
        height = 0.24
      case .batonPass:
        let toss = smooth(t, 46, 133)
        weight = 0.06 - 0.21 * toss
        width = 1.63 + 0.37 * toss
        floor = 1.38
        pitch = 0.33 - 0.13 * toss
        angle = 0.31 - 0.18 * side * toss
        height = 0.13 + 0.27 * toss
      case .defenseCurl, .swordsDance:
        // A turning tail can be wider than the whole resting silhouette.
        // Frame its swept diameter once instead of chasing each rotation.
        let slot = side > 0 ? allySlot : foeSlot
        let id = side > 0 ? ally.species : foe.species
        let body = BattleStage.body(id, duel.costumes[slot])
        let radius = max(body.half, max(body.front, body.back))
        let span = min(2.1, max(0, radius - 0.98))
        let curl = beat.move == .defenseCurl
        let turn = smooth(t, 16, 66) * (1 - smooth(t, curl ? 159 : 125, curl ? 220 : 183))
        weight = 0.06 / (1 + span)
        width = 1.39 - 0.17 * cross + span * (0.48 + 0.38 * turn)
        floor = 1.15 + 0.66 * span
        pitch = curl ? 0.33 + 0.18 * turn : 0.36 - 0.18 * turn
        angle = side * (0.08 + 0.32 * cross)
        height = 0.12 + 0.44 * (body.mantle.y - 1)
      case .substitute:
        // Frame the gap between the doll and the caster through the peek.
        let slot = side > 0 ? allySlot : foeSlot
        let id = side > 0 ? ally.species : foe.species
        let fit = BattleStage.body(id, duel.costumes[slot]).mantle
        let hide = smooth(t, 47, 82) * (1 - smooth(t, 176, 209))
        weight = 0.10 + 0.11 * hide
        width = 1.53 + 0.61 * (fit.x - 1)
        floor = 1.25 + 0.54 * (fit.y - 1) + 0.29 * (fit.x - 1)
        height = 0.13 + 0.41 * (fit.y - 1) - 0.07 * hide
        pitch = 0.39 - 0.11 * hide
        angle = 0.22 + 0.16 * side * hide
      case .minimize:
        weight = 0
        width = 1.43 - 0.33 * cross
        floor = 1.09
        pitch = 0.25 + 0.19 * cross
        height = 0.07 - 0.22 * cross
      case .splash:
        weight = 0.03
        width = 1.61
        floor = 1.27
        pitch = 0.28 + 0.11 * cross
        angle = 0.24 + 0.064 * side * cross
      case .psychUp:
        let read = smooth(t, 44, 119)
        weight = 0.47 - 0.41 * read
        width = 2.36 - 0.91 * read
        floor = 1.22
        pitch = 0.32
        angle = 0.09 + 0.21 * read
      case .camouflage:
        let wrap = smooth(t, 44, 136)
        weight = 0.03
        width = 1.62 - 0.26 * wrap
        floor = 1.27
        pitch = 0.53 - 0.31 * wrap
        angle = 0.41 * side * wrap
      case .recycle:
        weight = 0.04
        width = 1.74
        floor = 1.36
        height = 0.17
        angle = 0.24 + 0.14 * cross
      case .followMe, .helpingHand:
        weight = 0.086
        width = 1.67 - 0.16 * cross
        floor = 1.38
        pitch = 0.23
        height = 0.38
        angle = 0.24 + side * 0.15 * cross
      case .bellyDrum:
        weight = 0.04
        width = 1.64 - 0.24 * cross
        floor = 1.24
        pitch = 0.26 - 0.14 * cross
        angle = 0.28 + side * 0.17 * smooth(t, 29, 148)
      case .tailGlow:
        weight = -0.13
        width = 1.7 - 0.29 * cross
        floor = 1.31
        angle = 0.29 - 0.39 * side * smooth(t, 28, 154)
        pitch = 0.43 - 0.27 * cross
      case .destinyBond:
        let bind = smooth(t, 49, 127)
        weight = 0.34 - 0.14 * bind
        width = 2.23 - 0.43 * bind
        floor = 1.36
        pitch = 0.37 - 0.21 * bind
        angle = 0.26 + side * (0.14 - 0.31 * bind)
        height = 0.17
      case .grudge:
        weight = 0
        width = 1.67 - 0.36 * cross
        floor = 1.21
        pitch = 0.27 - 0.16 * cross
        angle = 0.19 + 0.23 * side * cross
        height = 0.19
      case .imprison:
        weight = 0.13
        width = 1.63
        floor = 1.27
        pitch = 0.41 - 0.17 * cross
        angle = 0.14 + side * 0.21 * cross
        height = 0.19
      case _ where beat.targetsSelf:
        weight = 0.08
        width = 1.39 - 0.24 * cross
        pitch = 0.32 - 0.13 * cross
        angle = 0.34 * side * (0.18 + cross)
        height = 0.12
      default: break
      }
      switch beat.move {
      case .safeguard, .magicCoat, .harden, .barrier, .withdraw, .ironDefense, .acidArmor,
        .growth, .ingrain, .aromatherapy,
        .sharpen, .softboiled, .milkDrink, .slackOff, .wish, .followMe, .helpingHand, .bellyDrum,
        .tailGlow, .destinyBond, .grudge, .imprison:
        let slot = side > 0 ? allySlot : foeSlot
        let id = side > 0 ? ally.species : foe.species
        let fit = BattleStage.body(id, duel.costumes[slot]).mantle
        height += 0.59 * (fit.y - 1)
        floor += 0.63 * (fit.y - 1) + 0.26 * (fit.x - 1)
        width += 0.75 * (fit.x - 1)
      default: break
      }
      let aim = attack + (defend - attack) * weight + V3(0, height, 0)
      center += (aim - center) * push
      theta += (angle - theta) * push
      slope += (pitch - slope) * push
      size += (max(floor, width / aspect) - size) * push
      // Close in for as long as the cartridge makes them wait. The blow lets go.
      let strain = beat.strain
      size *= 1 - 0.13 * strain
      theta += side * 0.085 * strain
      slope -= 0.030 * strain
      let punch = hit < 0 ? 0 : sin(.pi * smooth(hit, 0, 17))
      size *= 1 - 0.054 * punch
      if !leer { roll += side * push * (0.025 - 0.046 * cross) + side * 0.011 * punch }
      if beat.knockout && !beat.detonates {
        let late: Float = beat.move == .dragonRage ? 23 : 0
        let fade = smooth(hit, 21 + late, 53 + late * 0.6) * (1 - smooth(hit, 63 + late * 0.5, 89))
        center += (defend - center) * fade
        size += (max(1.13, 1.37 / aspect) - size) * fade
      }
    }
    if duel.active && !turn {
      // The wide interface shifts the picture up for its command strip.
      // Leave room for the crown, especially on the lift out of the ball.
      let wide = smooth(aspect, 0.81, 1.23)
      let settled = trainerOpening ? smooth(Float(releaseFrame), 103, 145) : 1
      let airborne: Float
      if let age = foeThrow, age >= 0 {
        let t = Float(age)
        airborne = smooth(t, 0, 31) * (1 - smooth(t, 51, 76))
      } else {
        airborne = 0
      }
      let close = shot.map { $0.targetsSelf ? smooth($0.age, 0, 65) * (1 - $0.resolve) : 0 } ?? 0
      center.y += wide * (0.22 * settled + 0.21 * close + 0.24 * airborne) + 0.13 * airborne
      size += wide * (0.22 * settled + 0.21 * close + 0.18 * airborne)
      if headroom > 0 {
        // Preserve the authored impact crops. Return to the command shot
        // as the action resolves. Only bias the lens after the send-out.
        let action = shot.map { smooth($0.performanceAge, 0, 67) * (1 - $0.resolve) } ?? 0
        let margin = headroom * max(settled, airborne) * (1 - action)
        center.y += margin * (0.21 + 0.41 * panorama)
        size += margin * (0.24 + 0.45 * panorama)
      }
      // Include the throwing stance on a wide phone. Dissolve the bias
      // before the framing starts to chase either active combatant.
      if trainerOpening {
        let action = shot.map { smooth($0.performanceAge, 0, 67) * (1 - $0.resolve) } ?? 0
        let cut = foeThrow.map { smooth(Float($0), 0, 35) * (1 - smooth(Float($0), 58, 107)) } ?? 0
        let stance = settled * smooth(aspect, 1.49, 1.82) * (1 - max(action, cut))
        center.x -= 0.38 * stance
        size += 0.17 * stance
      }
    }
    finish?.compose(aspect, &center, &theta, &slope, &roll, &size)
    duel.capture?.compose(aspect, &center, &theta, &slope, &roll, &size)
    if !turn {
      stage.compose(self, aspect: aspect, center: &center, theta: &theta, slope: &slope, size: &size)
    }
    // Hold both ends of the throw in one wide shot. Track the lane,
    // so the arc of the ball never pitches the horizon up and down.
    if let swing = duel.capture?.swing, swing < 96, poses[410] != nil {
      let stand = stage.place(V3(Capture.stand.x, 0, Capture.stand.y))
      let target = stage.place(V3(11.04, 0, 14.22))
      // Start tracking a little earlier on narrow screens so the
      // approach and the flight do not reverse the pan at release.
      let narrow = 1 - smooth(aspect, 0.69, 1)
      let follow = Curve.glide(swing, 18 - 9 * narrow, 84)
      let weight = Curve.glide(swing, 0, 22 + 7 * narrow) * (1 - Curve.glide(swing, 64, 96))
      let goal = stand + (target - stand) * (0.24 + 0.76 * follow + 0.10 * narrow * (1 - follow))
      let tall = Capture.height(self.foe.species)
      center += (goal + V3(0, 1.05 + 0.48 * tall * follow, 0) - center) * weight
      let wide = max(1.88, max(3.05 / aspect, 0.94 * tall))
      size += (wide - size) * weight
      theta += (-0.14 - theta) * weight
      slope += (0.20 - slope) * weight
      roll *= 1 - weight
    }
    var lens = BattleLens(
      tick: tick, aspect: aspect, center: center, values: SIMD4(theta, slope, roll, size))
    if let shot, !shot.missed && !shot.knockout {
      let rise = smooth(shot.performanceAge, 52, 128)
      let tall = 1 - smooth(aspect, 0.68, 1.08)
      switch shot.move {
      case .cosmicPower:
        // Both stars orbit the planted mark. Follow that point through
        // the lift, leaving the lower arc visible until the shell closes.
        let near = shot.side > 0
        if let caster = poses[near ? allySlot : foeSlot] {
          let orbit = shot.timeline.envelope(.announce, -7, 39, 174, 217)
          let lane = near ? stage.shift.x : stage.shift.y
          let p = caster.position + BattleStage.axis * lane
          let right = V3(cos(theta), 0, -sin(theta))
          let slide = dot(V3(p.x, center.y, p.y) - center, right)
          lens.center += right * (slide * (0.91 * tall + 0.07 * panorama) * orbit)
          if near { lens.center.y -= size * 0.156 * panorama * orbit }
          lens.values.w *= 1 + (0.14 * tall + (near ? 0.07 : 0) * panorama) * orbit
        }
      case .dragonDance:
        // Hold the pivot through both turns. The ribbons sweep around it
        // on opposite sides, so following either one would rock the lens.
        let near = shot.side > 0
        let caster = BattleStage.body(
          near ? ally.species : foe.species, duel.costumes[near ? allySlot : foeSlot])
        let wings = smooth(caster.half, 0.89, 1.42)
        let turn = shot.timeline.envelope(.announce, 3, 59, 159, 204) * tall
        let rise = shot.timeline.envelope(.announce, -3, 32, 121, 180)
        let right = V3(cos(theta), 0, -sin(theta))
        lens.center -= right * (shot.side * size * aspect * 0.31 * turn)
        lens.values.w *= 1 + 0.12 * turn + 0.12 * wings * rise * tall
        if near { lens.center.y -= size * panorama * (0.018 + 0.13 * wings * rise) }
      case .protect:
        // A sealing shell reads as a single silhouette. Track its anchor,
        // not the sparks or the side of the lane the caster is facing.
        let slot = shot.side > 0 ? allySlot : foeSlot
        if let caster = poses[slot] {
          let shell = shot.timeline.envelope(.announce, 10, 58, 171, 206) * tall
          let lane = shot.side > 0 ? stage.shift.x : stage.shift.y
          let p = caster.position + BattleStage.axis * lane
          let right = V3(cos(theta), 0, -sin(theta))
          let slide = dot(V3(p.x, center.y, p.y) - center, right)
          lens.center += right * (0.87 * shell * slide)
          lens.values.w *= 1 + 0.13 * shell
        }
      case .safeguard, .magicCoat:
        // The first hem picks up from the turf before the close-up.
        let hem = shot.timeline.envelope(.announce, 4, 23, 36, 73)
        lens.center.y -= (shot.move == .magicCoat ? 0.23 : 0.13) * panorama * hem
      case .ironDefense, .sharpen:
        // The plates assemble at ankle height. The blade then crosses
        // the far shoulder before coming out on the other side.
        let plates = shot.move == .ironDefense
        let hem = shot.timeline.envelope(.announce, 3, 18, 32, 68)
        let edge = shot.timeline.envelope(.announce, 32, 65, 136, 168)
        lens.center.y -= size * (plates ? 0.20 : 0.11) * panorama * hem
        lens.values.w *= 1 + tall * (plates ? 0.14 * hem : 0.19 * edge)
      case .swagger, .encore, .torment, .flatter, .mimic, .mirrorMove, .transform, .sketch:
        // Play the gesture as a two-shot. Keep room for the answering
        // expression, especially when the foreground actor bows.
        let far = shot.side < 0
        let play = shot.timeline.envelope(.announce, 16, 66, 125, 162)
        let settle = shot.timeline.envelope(.announce, -5, 22, 113, 163)
        let spread = shot.move == .torment || shot.move == .transform
        let ease: Float = spread ? 0.18 : 0.085
        let lead: Float
        switch shot.move {
        case .swagger, .encore:
          lead = far ? shot.timeline.envelope(.announce, 31, 58, 78, 110) : 0
        case .sketch:
          lead = far ? shot.timeline.envelope(.announce, 38, 69, 106, 149) : 0
        default: lead = 0
        }
        let right = V3(cos(theta), 0, -sin(theta))
        let sweep = lead * tall * 0.09 + 0.076 * play * panorama * shot.side
        lens.center += right * (size * aspect * sweep)
        lens.center.y -= size * (far ? 0.22 : 0) * panorama * settle
        lens.values.w *= 1 + play * (ease * tall + (far ? 0.13 : 0.05) * panorama)
      case .rapidSpin, .psybeam, .psywave, .smog, .sludge, .mudSlap, .bulletSeed:
        frameLane(&lens, shot, tall, panorama)
      case .payDay, .eggBomb, .present:
        // Follow the small projectile into the catch, keeping the
        // receiver's feet visible when it travels toward the camera.
        let coins = shot.move == .payDay
        let focus = smooth(shot.performanceAge, 68, 147) * (1 - smooth(shot.impact, 19, 35))
        let turn = smooth(shot.performanceAge, -6, 26) * (1 - smooth(shot.impact, 24, 51))
        if shot.side > 0 {
          let right = V3(cos(theta), 0, -sin(theta))
          lens.center += right * (size * aspect * tall * focus * (coins ? 0.115 : 0.056))
        }
        lens.values.w *= 1 + (coins ? 0.10 : 0.066) * tall * focus
        lens.center.y -= size * (shot.side > 0 ? 0.047 : 0.19) * panorama * turn
      case .softboiled, .milkDrink, .slackOff:
        // See the final restorative glints clear the near shoulder.
        let finish = shot.timeline.envelope(.announce, 101, 145, 179, 212)
        lens.values.w *= 1 + 0.085 * tall * finish
      case .aromatherapy:
        // The second flower drifts back across the far shoulder. Keep
        // tracking it through the handoff as the petals come apart.
        let scent = shot.timeline.envelope(.announce, 122, 202, 227, 260)
        let right = V3(cos(theta), 0, -sin(theta))
        lens.center -= right * (shot.side * size * aspect * tall * 0.29 * scent)
        lens.values.w *= 1 + 0.12 * scent * tall
        fallthrough
      case .wish, .synthesis:
        // Keep the turf under the front tail until the next shot.
        if shot.side > 0 {
          lens.center.y -= size * 0.085 * smooth(shot.age, 206, 252) * panorama
        }
      case .sing, .grassWhistle, .metalSound, .hyperVoice, .whirlwind, .smokescreen, .cottonSpore:
        frameWave(&lens, shot, tall, panorama)
      case .icyWind, .powderSnow:
        // Let the gust fill the screen on the way in. Keep the ground
        // in view as it billows around the receiver's feet.
        let blast = shot.move == .icyWind
        let launch = smooth(shot.performanceAge, -8, 22) * (1 - shot.resolve)
        let gust = smooth(shot.performanceAge, 46, 132) * (1 - shot.resolve)
        let bloom = shot.timeline.envelope(.hit, -2, 10, 24, 38)
        let snow = blast ? 0.28 * bloom : 0
        let drift = (blast ? 0.22 : 0.14) * bloom
        lens.center.y -= size * (shot.side > 0 ? 0.146 : 0.20) * launch * panorama
        lens.values.w *= 1 + (0.16 * gust + snow) * tall + (0.09 * gust + drift) * panorama
      case .twineedle, .pinMissile, .spikeCannon, .barrage, .rockBlast, .bonemerang:
        // Hold the catch throughout the volley. Bonemerang also has to
        // leave room for the throwing arm when the bone comes back.
        let returning = shot.move == .bonemerang
        let plant = smooth(shot.performanceAge, -10, 19) * (1 - shot.resolve)
        let reach = rise * (1 - shot.resolve)
        let arc: Float = returning ? 0.32 : 0.10
        let turn = returning ? shot.timeline.envelope(.hit, -2, 6, 12, 23) : 0
        lens.values.w *= 1 + arc * tall * reach + 0.15 * turn
        lens.center.y -= size * (shot.side > 0 ? 0.15 : 0.205) * panorama * plant
      case .vitalThrow:
        // The landing is a beat later and farther out than the toss.
        let toss = smooth(shot.impact, 0, 12) * (1 - smooth(shot.impact, 24, 39))
        lens.values.w *= 1 + 0.47 * tall * toss
      case .viceGrip, .stomp, .rage, .lick, .dizzyPunch, .fakeOut, .endeavor, .astonish:
        // Two long necks need the extra room on the approach only.
        // Let the original shot take over again as the target recoils.
        let approach = rise * (1 - smooth(shot.impact, 0, 14))
        frameContact(&lens, poses, shot, approach, tall)
      case .bodySlam, .pursuit, .rockSmash, .flail, .furyCutter, .ironTail, .crabhammer,
        .aerialAce, .brickBreak, .machPunch, .knockOff, .reversal, .slam, .facade, .lowKick,
        .waterfall, .clamp, .fly, .steelWing, .falseSwipe, .boneClub, .crunch:
        frameContact(&lens, poses, shot, rise, tall)
      default: break
      }
      frameRecoil(&lens, shot, tall, panorama)
    }
    // Give narrow screens a longer ease into the throw and back out of
    // a capture. Keep the same filter across move and menu boundaries.
    var pace: Float = (turn || duel.capture != nil) ? 0.48 + 0.14 * panorama : 1
    if let beat = shot, beat.move == .rollout, !beat.missed {
      // See the loose plates lift off the floor before the ball forms.
      // The rider rebounds while the receiver is still sliding. Open on
      // the bite, hold through the skid, then follow both fighters home.
      let tall = 1 - smooth(aspect, 0.70, 1.20)
      let load = beat.timeline.envelope(.announce, 0, 15, 78, 125)
      let close = smooth(beat.age, 98, 154) * (1 - smooth(beat.impact, 9, 19))
      let skip = beat.timeline.envelope(.hit, 1, 14, 25, 37)
      lens.center.y -= (0.12 + 0.081 * load) * (1 - tall)
      let room = (0.054 + 0.089 * load) * (1 - tall) + 0.095 * close * tall
      lens.values.w *= 1 + room + (0.14 + 0.20 * tall) * skip
      pace += 0.82 * skip
    }
    if let beat = shot, beat.move == .skyAttack, beat.impact >= 0 {
      let narrow = 1 - smooth(aspect, 0.70, 1.18)
      let rebound = narrow * smooth(beat.impact, 0, 4) * (1 - smooth(beat.impact, 25, 42))
      lens.values.w *= 1 + 0.19 * rebound
      pace += 1.17 * rebound
    }
    if let beat = shot, beat.move == .doubleEdge, beat.impact >= 0 {
      // The one blow that throws both apart. Open up as it lands and keep
      // pace with them, or the lens arrives after they have left the frame.
      let apart = smooth(beat.impact, 0, 9) * (1 - smooth(beat.impact, 25, 37))
      lens.values.w *= 1 + 0.12 * apart
      pace += 1.5 * apart
    }
    if let previous = battleLens { lens.follow(previous, pace: pace) }
    battleLens = lens
    center = lens.center
    theta = lens.values.x
    slope = lens.values.y
    roll = lens.values.z
    size = lens.values.w
    // An arrival has a shot of its own, from the first picture of the battle: a
    // single slow push along a fixed line. Nothing that moves can steer it.
    let clock = duel.breach.clock
    let since = duel.rare.1.since
    guard clock != nil || since != nil, let foe = poses[foeSlot] else {
      arrivalShift = nil
      return
    }
    let shift = arrivalShift ?? stage.shift.y
    if arrivalShift == nil, tick > 0 { arrivalShift = shift }
    var weight: Float = 1
    var push: Float = 0
    if duel.breach.active {
      push = Curve.glide(clock ?? 400, -60, 236)
      if since == nil, duel.rare.1.shine == nil { weight = 1 - Curve.glide(clock ?? 400, 236, 340) }
    } else if let since {
      weight = Curve.glide(since, 0, 80)
      push = weight
    }
    if let since {
      weight *= 1 - Curve.glide(since, RareArrival.chime + 50, RareArrival.chime + 176)
    }
    guard weight > 0 else { return }
    let tall = Capture.height(self.foe.species)
    let front = BattleStage.body(self.foe.species, duel.costumes[foeSlot]).front
    let home = BattleStage.origin + BattleStage.axis * (BattleStage.mark + shift)
    let mark = duel.breach.active ? home : foe.position + BattleStage.axis * shift
    let ahead = V3(-BattleStage.axis.x, 0, -BattleStage.axis.y) * max(0, front - 1.55)
    let goal = V3(mark.x, (0.52 - 0.08 * push) * tall, mark.y) + ahead
    center += (goal - center) * weight
    size += (max((1.06 - 0.36 * push) * tall, 0.8) - size) * weight
    slope += (0.17 - 0.03 * push - slope) * weight
    theta += (-0.26 - 0.16 * push - theta) * weight
    roll *= 1 - weight
  }

  // The stage caps shoulder width to keep a close two-shot. Here the
  // outer arm stays extended as the attack crosses the lane. Bias toward
  // that edge using the resting span, never the spinning pose.
  private func frameLane(
    _ lens: inout BattleLens, _ beat: BattleBeat, _ tall: Float, _ wide: Float
  ) {
    let t = beat.performanceAge
    let h = beat.impact
    let near = beat.side > 0
    let front = smooth(BattleStage.body(ally.species, duel.costumes[allySlot]).half, 0.95, 1.53)
    let back = smooth(BattleStage.body(foe.species, duel.costumes[foeSlot]).half, 0.95, 1.53)
    let broad = max(front, back)
    // A lingering cloud resolves much later than a thrown seed.
    // Return with the fighters, after the last crest has passed.
    let hold = 1 - smooth(beat.resolve, 0.48, 1)
    let plant = smooth(t, -10, 16) * hold
    let flight = smooth(t, 36, 92) * hold
    let right = SIMD3<Float>(cos(lens.values.x), 0, -sin(lens.values.x))
    let size = lens.values.w
    var shift = (0.122 * back - 0.025 * front) * hold
    var room = (0.255 * tall + 0.086 * wide) * broad * hold
    var low: Float = 0
    switch beat.move {
    case .rapidSpin:
      // Leave room for the blade on the approach and for the longer
      // outside edge when the attacker springs back to its mark.
      let sweep = smooth(t, 25, 81) * (1 - smooth(h, 7, 19))
      let spring = beat.timeline.envelope(.hit, 3, 14, 23, 37)
      room += (0.17 * tall + 0.054 * wide) * sweep + 0.28 * tall * spring
      shift -= beat.side * 0.082 * tall * spring * (1 - broad)
      if near { shift -= front * 0.03 * (sweep + spring) }
      low = (near ? 0.14 : 0.227) * plant
    case .psybeam:
      // Hold the prism through the split. In reverse, the fan spreads
      // toward the camera instead of behind the far shoulder.
      let fan = beat.timeline.envelope(.hit, 2, 10, 32, 49)
      room += tall * (near ? 0.075 : 0.13) * flight
      shift -= (near ? 0.058 * fan : 0.034 * flight) * tall * (1 - broad)
      low = near ? 0.035 * plant : 0.21 * plant
    case .psywave, .smog:
      // Follow the low edge as it curls around the receiver's feet.
      let cloud = beat.move == .smog
      let wash = smooth(t, 34, cloud ? 132 : 78) * hold
      if cloud || !near {
        room += (cloud ? 0.13 : 0.16) * tall * wash
        shift += beat.side * (cloud ? 0.035 : 0.074) * tall * wash
      }
      if !near && !cloud { shift -= wide * 0.11 * wash * (1 - broad) }
      low = near ? 0.063 * plant : 0.245 * plant
    case .sludge, .mudSlap, .bulletSeed:
      // Keep the loaded foot in the shot. Give the flying dirt room
      // only as it scatters, after the slap has landed.
      let mud = beat.move == .mudSlap
      let slap = beat.timeline.envelope(.hit, 3, 15, 26, 41)
      low = (near ? 0.108 : 0.246) * plant
      if mud {
        low += near ? 0.052 * plant : 0.07 * slap
        room += tall * (0.092 * slap + 0.063 * front * flight)
      } else {
        room += 0.082 * flight * tall
      }
    default: return
    }
    lens.center += right * (size * lens.aspect * shift)
    lens.center.y -= size * wide * low
    lens.values.w *= 1 + room
  }

  // The leading shoulder and the returning body trade places very
  // quickly. Open once across the exchange, then settle on the landing.
  private func frameRecoil(
    _ lens: inout BattleLens, _ beat: BattleBeat, _ tall: Float, _ wide: Float
  ) {
    let t = beat.performanceAge
    let h = beat.impact
    let near = beat.side > 0
    // Leave headroom for the horn on the downswing, then for the
    // kickback. The far fighter skids toward the lens in a wide shot.
    let room: (swing: Float, kick: Float, skid: Float, wide: Float)
    switch beat.move {
    case .takeDown: room = (0.17, 0.32, 0.28, 0.21)
    case .thrash: room = (0.25, 0.13, 0.09, 0.18)
    case .rage: room = (0, 0.31, 0.20, 0.19)
    case .skullBash: room = (0.08, 0.34, 0.29, 0.29)
    case .hornAttack: room = (0, 0, 0, 0)
    case .hornDrill: room = (0, 0.46, 0.15, 0.12)
    case .drillPeck: room = (0, 0.39, 0.08, 0)
    case .megahorn: room = (0.25, 0.26, 0.22, 0.16)
    case .firePunch: room = (0, 0.31, 0, 0.15)
    case .icePunch: room = (0, 0.28, 0, 0.11)
    case .thunderPunch: room = (0, 0.22, 0, 0.11)
    case .boneClub: room = (0.14, 0.12, 0, 0)
    case .dizzyPunch: room = (0.11, 0.10, 0, 0.06)
    case .needleArm: room = (0.11, 0.25, 0.13, 0.12)
    case .viceGrip: room = (0.12, 0.27, 0.08, 0.08)
    case .guillotine: room = (0.14, 0.32, 0.21, 0.20)
    case .clamp: room = (0.025, 0.04, 0, 0)
    case .crabhammer: room = (0.19, 0.25, 0.17, 0.16)
    case .megaPunch: room = (0.10, 0.27, 0.14, 0.12)
    case .megaKick: room = (0.08, 0.25, 0.17, 0.18)
    case .rollingKick: room = (0.065, 0.14, 0.12, 0.09)
    case .jumpKick: room = (0.040, 0.04, 0.14, 0.06)
    case .hiJumpKick: room = (0.070, 0.14, 0.06, 0.08)
    case .bounce: room = (0.10, 0.36, 0.08, 0.12)
    case .boneRush, .furyAttack: room = (0.08, 0.23, 0.10, 0.09)
    case .iceBall: room = (0.06, 0.19, 0.09, 0.09)
    case .machPunch: room = (0.28, 0.09, 0.15, 0.125)
    case .extremeSpeed: room = (0.26, 0.19, 0.17, 0.18)
    case .voltTackle: room = (0.29, 0.19, 0.18, 0.17)
    case .wingAttack: room = (0.22, near ? 0.60 : 0.42, 0.24, 0.17)
    case .aerialAce: room = (0.33, near ? 0.36 : 0.27, 0.25, 0.23)
    case .furyCutter: room = (0.095, 0.23, 0.055, 0.08)
    case .pursuit: room = (0.13, 0.21, 0.16, 0.13)
    case .flail: room = (0.11, 0.19, 0.13, 0.13)
    case .headbutt: room = (0.13, 0.31, 0.13, 0.27)
    case .facade: room = (0.15, 0.25, 0.15, 0.14)
    case .dragonClaw: room = (0.19, 0.015, 0.04, 0.10)
    case .stomp: room = (0.22, 0.12, 0.15, 0.22)
    case .bodySlam: room = (0.12, 0.21, 0.15, 0.19)
    case .strength: room = (0.09, 0.26, 0.17, 0.20)
    case .dig: room = (0.11, 0.18, 0.10, 0.15)
    case .meteorMash: room = (0.06, 0.04, 0, 0.045)
    default: return
    }
    let brace = beat.timeline.envelope(.announce, -5, 16, 34, 72)
    let plant = beat.move == .takeDown || beat.move == .thrash || beat.move == .skullBash
    let swing = smooth(t, 104, 194)
    let kick = smooth(h, 0, 14)
    let lift = 1 - smooth(h, 28, 44)
    let approach = plant ? 0.14 * brace : 0.046 * smooth(t, 0, 66)
    let width = (approach + room.swing * swing + room.kick * kick) * tall
    let close = (near ? min(room.wide, 0.12) : room.wide) * (0.36 * swing + 0.64 * kick) * wide
    lens.values.w *= 1 + (width + close) * lift
    let feet = near ? (plant ? 0.26 : 0.10) * brace : 0.20 * smooth(t, -6, 31)
    let ground = near ? 0.067 * swing : room.skid * smooth(h, 7, 24)
    lens.center.y -= lens.values.w * (feet + ground) * wide * lift

    // The stage caps shoulder room to keep the usual two-shot close.
    // These moves turn broad wings and arms across the lane. Reserve
    // their span from the resting mesh, never from a moving limb.
    switch beat.move {
    case .dragonClaw, .stomp, .bodySlam, .strength, .meteorMash:
      let first = BattleStage.body(ally.species, duel.costumes[allySlot])
      let last = BattleStage.body(foe.species, duel.costumes[foeSlot])
      let spread = smooth(max(first.half, last.half), 0.98, 1.35)
      let reach: Float = beat.move == .strength ? 0.32 : 0.24
      let reachWide: Float = beat.move == .dragonClaw ? 0.14 : 0
      lens.values.w *= 1 + spread * (reach * tall + reachWide * wide) * lift
    default: break
    }

    switch beat.move {
    case .dragonClaw:
      // The rake starts outside the elbow, then crosses the body.
      let rake = smooth(t, 96, 148) * (1 - smooth(h, 2, 17))
      lens.values.w *= 1 + (0.16 * tall + 0.12 * wide) * rake
    case .stomp, .bodySlam:
      // Read the heel over the target, then hold through the second
      // landing instead of following the first spray of dirt.
      let stomp = beat.move == .stomp
      let leap = smooth(t, 48, 104) * (1 - smooth(h, 5, 22))
      let airtime: Float = stomp ? 0.27 : 0.15
      lens.values.w *= 1 + (airtime * wide + 0.14 * tall) * leap
      if near, !stomp { lens.center.y -= lens.values.w * 0.04 * wide * brace }
    case .strength:
      // The sweep of the hand arrives before the shove. Start opening
      // as the knuckles tuck in, then let the chips leave the shot.
      let drive = smooth(t, 154, 203) * (1 - smooth(h, 13, 31))
      lens.values.w *= 1 + 0.11 * drive
    case .dig:
      // Follow the seam in the ground between dive and breach.
      let dive = smooth(t, 8, 51) * (1 - smooth(h, 0, 11))
      lens.center.y -= lens.values.w * (near ? 0.24 : 0.03) * wide * dive
      lens.values.w *= 1 + (0.17 * tall + 0.09 * wide) * dive
    case .meteorMash:
      // Keep the planted foot underneath the hanging star.
      lens.center.y -= lens.values.w * 0.10 * wide * smooth(h, 22, 35)
    case .aerialAce:
      // Catch the climb, then leave room for the trailing foot to land.
      let climb = smooth(t, 0, 23) * (1 - smooth(t, 92, 204))
      let bank = smooth(h, 9, 19) * (1 - smooth(h, 26, 43))
      lens.values.w *= 1 + 0.32 * climb + (near ? 0.08 : 0) * wide * bank
      lens.center.y -= lens.values.w * (near ? 0.31 : 0.13) * wide * bank
    case .wingAttack:
      let spread = smooth(t, -8, 19) * (1 - smooth(t, 51, 88))
      lens.values.w *= 1 + 0.14 * spread * tall
    case .headbutt:
      // A compact impact, then the attacker springs well past its mark.
      if near { lens.values.w *= 1 + 0.16 * kick * lift * wide }
    case .flail:
      let hop = smooth(t, -12, 15) * (1 - smooth(t, 140, 188))
      lens.values.w *= 1 + (0.10 * tall + 0.15 * wide) * hop
    case .voltTackle:
      // Hold space behind the runner while the charge throws off arcs.
      let charge = smooth(t, -9, 29) * (1 - smooth(h, 3, 19))
      lens.values.w *= 1 + (0.16 * tall + 0.22 * wide) * charge
      if near { lens.center.y -= lens.values.w * 0.16 * wide * charge }
    case .megaPunch:
      // Follow the cuff as the rear hand dips under the guard.
      let coil = smooth(t, 5, 23) * (1 - smooth(t, 51, 98))
      if near { lens.center.y -= lens.values.w * 0.34 * wide * coil }
    case .megaKick:
      if !near { lens.center.y -= lens.values.w * 0.065 * wide * brace }
    case .jumpKick, .hiJumpKick, .bounce:
      // Follow the spring and leave a beat for the foot to settle.
      let soar = smooth(t, 38, 116) * (1 - smooth(t, 140, 197))
      let foot = smooth(h, 20, 33) * (1 - smooth(h, 35, 55))
      lens.values.w *= 1 + tall * (beat.move == .bounce ? 0.33 : 0.21) * soar
      lens.center.y -= lens.values.w * (near ? 0.18 : 0.085) * wide * foot
    default: break
    }

    // The shorter grips snap back before the wide camera has settled.
    if near {
      switch beat.move {
      case .clamp, .viceGrip, .boneClub, .boneRush, .furyAttack, .furyCutter, .headbutt:
        lens.center.y -= lens.values.w * 0.15 * wide * smooth(h, 11, 32)
      default: break
      }
    }

    // In portrait follow the horn as it arcs up, or the attacker's
    // shoulder as the two spring apart. Let go before the target lands.
    let trail: Float
    switch beat.move {
    case .megahorn:
      trail = 0.18 * beat.timeline.envelope(.hit, -1, 6, 10, 19)
    case .takeDown, .skullBash:
      let pull: Float = beat.move == .takeDown ? 0.22 : 0.12
      trail = (near ? 0.13 : pull) * beat.timeline.envelope(.hit, 2, 13, 17, 28)
    case .drillPeck, .icePunch, .hornDrill:
      let pull: Float = beat.move == .icePunch ? 0.12 : 0.15
      trail = near ? 0 : pull * beat.timeline.envelope(.hit, 5, 14, 17, 28)
    case .boneClub, .crabhammer:
      // Start on the defender, then stay with the raised weapon.
      // Return across the crest as it falls.
      let pull: Float = beat.move == .boneClub ? 0.16 : 0.09
      let watch = beat.move == .boneClub ? 0.06 * smooth(t, 15, 51) * (1 - smooth(t, 83, 119)) : 0
      trail = near ? 0 : pull * smooth(t, 120, 168) * (1 - smooth(h, 1, 17)) - watch
    case .needleArm:
      trail = near ? 0.16 * smooth(t, 83, 127) * (1 - smooth(t, 155, 190)) : 0
    case .bounce:
      trail = near ? 0 : 0.19 * beat.timeline.envelope(.hit, 1, 10, 20, 31)
    case .megaPunch:
      trail = near ? 0 : 0.08 * beat.timeline.envelope(.hit, 3, 12, 19, 28)
    case .machPunch:
      trail = near ? 0 : 0.10 * beat.timeline.envelope(.hit, 7, 16, 22, 31)
    case .aerialAce:
      // The diving fighter banks farther out before returning to earth.
      trail = (near ? 0.30 : 0.08) * beat.timeline.envelope(.hit, 6, 16, 22, 30)
    case .wingAttack:
      trail = 0.07 * beat.timeline.envelope(.hit, 6, 15, 22, 29)
    case .headbutt, .facade:
      trail = near ? 0 : 0.10 * beat.timeline.envelope(.hit, 4, 14, 20, 28)
    case .extremeSpeed:
      trail = (near ? 0.16 : 0.25) * smooth(t, 144, 184) * (1 - smooth(h, 5, 18))
    case .voltTackle:
      trail = 0.24 * smooth(t, 144, 184) * (1 - smooth(h, 5, 18))
    default: return
    }
    let theta = lens.values.x
    let right = SIMD3<Float>(cos(theta), 0, -sin(theta))
    lens.center -= right * (beat.side * lens.values.w * lens.aspect * tall * trail)
  }

  // The stage fits the two bodies. A crest needs extra room as it rolls
  // past the receiver. Use the launch and landing beats so the shot
  // doesn't chase successive particles, or pull back once per wave.
  private func frameWave(
    _ lens: inout BattleLens, _ beat: BattleBeat, _ tall: Float, _ wide: Float
  ) {
    let theta = lens.values.x
    let size = lens.values.w
    let right = SIMD3<Float>(cos(theta), 0, -sin(theta))
    var sweep: Float = 0
    var room: Float = 0
    var low: Float = 0
    switch beat.move {
    case .hyperVoice:
      // Open as the first disc forms. Its outside wings take another
      // twelve ticks to split and pass around the target after contact.
      let swell = smooth(beat.performanceAge, 120, 200)
      let split = smooth(beat.impact, 0, 12)
      let crest = (0.62 * swell + 0.38 * split) * (1 - smooth(beat.impact, 19, 39))
      sweep = (0.074 + (beat.side > 0 ? 0.33 : 0.17) * tall) * crest
      room = (0.19 + 0.23 * tall) * crest
      low = smooth(beat.impact, 0, 10) * (1 - smooth(beat.impact, 20, 35))
    case .sing:
      break
    default:
      // Begin on the extended neck, then ease toward the landing.
      // The two rows of teeth stop abruptly. Smoke drifts much longer.
      let flight = beat.timeline.envelope(.announce, 18, 68, 115, 184)
      var shoulder: Float = 0.054
      var drift: Float = 0
      var spill = 0.07 * tall
      var end: Float = 174
      switch beat.move {
      case .metalSound:
        shoulder = 0.17
        drift = 0.11
        spill = 0.10
        end = 159
      case .smokescreen:
        shoulder = 0.075
        drift = 0.20
        spill += 0.18 * wide
        end = 206
      case .grassWhistle:
        shoulder = 0.10
      case .whirlwind:
        drift = 0.07
        low = beat.timeline.envelope(.announce, 71, 107, 139, 173)
      default: break
      }
      let land = smooth(beat.age, 75, 110) * (1 - smooth(beat.age, end - 18, end + 20))
      sweep = tall * (drift * land - shoulder * (1 - land) * flight * 0.55)
      room = shoulder * flight * tall + spill * land
    }
    lens.center += right * (beat.side * size * lens.aspect * sweep)
    lens.values.w *= 1 + room
    if beat.side < 0 && wide > 0 {
      // In the reverse angle the foreground fighter takes the hit.
      // Keep the turf beneath its feet in the picture.
      let settle = smooth(beat.age, -3, 21) * (1 - beat.resolve) * wide
      lens.center.y -= size * (0.21 + 0.10 * low) * settle
      lens.values.w *= 1 + (0.061 + 0.11 * low) * settle
    }
  }

  // Wide forelimbs cast a screen across the defender on a tall phone.
  // See past the leading edge from the defender's side of the lane. Use
  // the planted marks so flapping wings cannot make the lens pump.
  private func frameContact(
    _ lens: inout BattleLens, _ poses: [Int32: Pose], _ beat: BattleBeat,
    _ rise: Float, _ tall: Float
  ) {
    guard tall > 0, let near = poses[allySlot], let far = poses[foeSlot] else { return }
    let first = BattleStage.body(ally.species, duel.costumes[allySlot])
    let last = BattleStage.body(foe.species, duel.costumes[foeSlot])
    let long = smooth(min(first.front, last.front), 1.07, 1.55)
    var wide = long
    switch beat.move {
    case .pursuit, .rockSmash, .flail, .furyCutter, .ironTail, .crabhammer, .bodySlam:
      if beat.side > 0 { wide = max(long, smooth(first.half, 1.38, 2.22)) }
    case .aerialAce:
      wide = max(long, smooth(max(first.half, last.half), 1.38, 2.22))
    default: break
    }
    guard wide > 0 else { return }
    let amount = tall * wide * rise * (1 - beat.resolve)
    let a = near.position + BattleStage.axis * stage.shift.x
    let b = far.position + BattleStage.axis * stage.shift.y
    let center = (a + b) * 0.5
    let lift = max(near.lift, far.lift)
    let size = 1.84 + 0.49 * length(b - a) + 0.56 * long
    let goal = SIMD3<Float>(center.x, 0.68 + 0.37 * lift, center.y)
    lens.center += (goal - lens.center) * (0.88 * amount)
    let angle: Float = 0.64 + 0.57 * beat.side
    lens.values.x += (angle - lens.values.x) * amount
    lens.values.y += (0.25 - lens.values.y) * (0.83 * amount)
    lens.values.w += (size / lens.aspect - lens.values.w) * (0.84 * amount)
  }
}
