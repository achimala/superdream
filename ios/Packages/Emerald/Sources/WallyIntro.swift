import simd

// One immutable sample per game tick. Keep the optional on Encounter and
// replace it with duel.lesson.flatMap(WallyIntro.init) on every sample.
// No throw state survives into the demonstration menus or WallyThrow's catch.
struct WallyIntro {
  private typealias V = SIMD3<Float>
  private static let mark = Pose(
    position: V2(5.65, 17.80), graphic: 135, scale: 1.05, yaw: 2.12)
  private static let outlet = V(8.96, 0.73, 15.78)
  private let pitch: WallyThrow
  private let phase: Int
  private let step, breath: Float

  init?(_ lesson: TutorialFrame) {
    var live = lesson
    var sample = WallyIntroFrame()
    guard wallyIntroRead(&live, &sample), let pitch = WallyThrow(Self.mark) else { return nil }
    self.pitch = pitch
    phase = Int(sample.phase)
    step = Float(sample.step)
    breath = sin(Float(lesson.battle.frame % 168) * (2 * .pi / 168))
  }

  // In Renderer, OR usesPitch into both gates for WallyThrow.directory
  // (loading the pack and selecting it for actor 8135).
  // Hold the recovery step until the camera has cleared the near shoulder.
  var usesPitch: Bool { phase != WallyEmerge || step < 19 }

  // After Encounter's normal releaseFrame update. Reuse its GO! banner,
  // trail, light, grass and shell 401. The rescue clock starts the trail
  // just after 30 and opens the shell at 52. Never advance it on draw.
  func prepare(_ event: Encounter) {
    event.starter = 0  // BattleInk.summon looks up the shell at 401 + starter.
    switch phase {
    case WallyCall: event.releaseFrame = step >= 3 ? 1 : 0
    case WallyCast:
      let time = step < 0 ? 30 * (1 + step / 32) : 30 + step * (22 / 45)
      event.releaseFrame = 63 + Int(time.rounded())
    case WallyEmerge: event.releaseFrame = min(149, 115 + Int(step))
    default: event.releaseFrame = 0
    }
  }

  // WallyThrow uses -25...3 for the approach and 35 ticks of flight.
  // Stretch them to this controller's 32 and 45. Match derivatives at
  // release so the shell inherits the velocity of the actual wrist.
  private var pitchTime: Float {
    if phase == WallyEmerge { return 38 + step }
    if step < 0 { return 3 + step * (28 / 32) }
    let u = step / 45
    return 3 + 35 * u * (1 + 0.125 * (1 - u))
  }

  // After Duel.stage, before drawing actors or evaluating the rig palettes.
  func stage(_ poses: inout [Int32: Pose]) {
    if phase == WallyEmerge && step >= 2 {
      emerge(&poses)
    } else {
      poses[288] = nil
    }
    if var wild = poses[392] {
      // A dip, a little turn in the air, then the hem settles behind him.
      let cry = phase == WallyCry ? step : 0
      let bend = pulse(cry, 5, 32) + 0.74 * pulse(cry, 65, 94)
      let leap = pulse(cry, 32, 65)
      let listen = phase == WallyWatch ? pulse(step, 8, 99) : 0
      wild.lift = 0.22 * leap
      wild.yaw += 0.31 * leap - 0.16 * listen
      wild.action.x = 0.09 * bend
      wild.action.z = 0.075 * leap - 0.035 * listen
      poses[392] = wild
    }
    guard usesPitch else { return }
    // Both the grip socket and baked vertices must sample the same eased
    // interval 0...1 as the hands close around the ball during the pause.
    let gather: Float
    switch phase {
    case WallySlide: gather = 4 * smooth(step, 0, 95)
    case WallyCry: gather = 4 + 3 * smooth(step, 0, 97)
    case WallyWatch:
      // Half-close, draw the hands back towards his chest, then commit.
      // Use the timed wait only. The call printer can linger on a glyph.
      gather = 7 + 14 * smooth(step, 61, 88) - 6 * smooth(step, 88, 102)
        + 19 * smooth(step, 104, 125)
    default: gather = 34
    }
    let ready = gather + 1.7 * breath * (1 - smooth(gather, 7, 34))
    let t = phase >= WallyCast ? pitchTime : -59 + 34 * smooth(ready, 0, 34)
    if phase != WallyEmerge || step < 12 {
      let point = pitch.flight(t, to: Self.outlet)
      let open = smooth(t, 37, 41)
      let spin = max(0, (t - 3) / 35) * (2 * Float.pi)
      poses[401] = Pose(
        position: V2(point.x, point.z), lift: point.y,
        scale: 0.79 * (1 - smooth(t, 42, 50)), tilt: spin,
        flash: smooth(t, 35, 40), action: SIMD4(open, 4, 0, 0), yaw: Self.mark.yaw)
    }
    pitch.stage(&poses, at: t, ready: ready, shake: 0, full: 0.79)
  }

  private func pulse(_ t: Float, _ a: Float, _ b: Float) -> Float {
    guard t > a, t < b else { return 0 }
    let u = (t - a) / (b - a)
    return 4 * u * (1 - u)
  }

  private func emerge(_ poses: inout [Int32: Pose]) {
    guard var p = poses[288] else { return }
    // The shell sits above the mark. Rise through it with paws tucked,
    // touch down a little to one side, then bound across onto the mark.
    let u = min(1, (step - 1) / 19)
    let side = V2(0.6, 0.8)
    let cast = smooth(step, 1, 20) - smooth(step, 26, 38)
    let skip = pulse(step, 26, 38)
    p.position -= side * (0.21 * cast)
    p.scale = u * (2 - u)
    p.lift = (1 - u) * (Self.outlet.y + 1.48 * u) + 0.14 * skip
    p.tilt = -0.32 * (1 - u) + 0.13 * pulse(step, 11, 20)
    p.yaw += 0.21 * cast - 0.12 * skip
    p.flash = 1 - smooth(step, 4, 19)
    if step < 12 { p.eyes = V2(0, 0.5) }
    else if step < 15 { p.eyes = V2(0, 0.25) }
    poses[288] = p
  }

  // In RescueRig.palette, before the joint transforms. Layer over its
  // breathing and independent ear twitches. Let the tail trail the brake.
  func articulate(
    _ species: Int32, _ angles: inout [String: SIMD3<Float>], _ offset: inout SIMD3<Float>
  ) {
    guard species == 288, phase == WallyEmerge else { return }
    let air = 1 - smooth(step, 6, 20) + 0.48 * pulse(step, 26, 38)
    let load = pulse(step, 19, 27) + 0.61 * pulse(step, 37, 46)
    let bark = pulse(step, 40, 55)
    let wag = pulse(step, 16, 32) - 0.67 * pulse(step, 32, 49)
    // In the rescue bind the hind toes sit 0.131 above the palms. Bring
    // the heels down and shorten the two front links (0.122 + 0.132)
    // under the chest. Release the crouch into the normal idle on the cry.
    let plant = smooth(step, 10, 19) * (1 - smooth(step, 40, 55))
    let sink = 0.087 * plant + 0.033 * load
    let elbow = acos(1 - sink / 0.254)
    offset.y -= sink
    angles["Spine1", default: .zero].x += 0.23 * air + 0.11 * load
    angles["Neck", default: .zero].x -= 0.28 * air + 0.32 * bark
    angles["Head", default: .zero].z += 0.14 * wag
    angles["Jaw", default: .zero].x += 0.34 * bark
    angles["Tail1", default: .zero] += V(-0.32 * air + 0.38 * load, 0.49 * wag, 0)
    angles["Tail2", default: .zero].x += 0.34 * pulse(step, 24, 43)
    for side in ["L", "R"] {
      let s: Float = side == "L" ? 1 : -1
      let fold = air * (0.69 + s * 0.11)
      angles[side + "Arm", default: .zero].x += elbow + fold
      angles[side + "ForeArm", default: .zero].x -= 2 * elbow + 1.57 * fold
      angles[side + "Hand", default: .zero].x += elbow + 0.57 * fold
      let heel = 0.36 * plant - 0.29 * load
      angles[side + "Thigh", default: .zero].x -= heel + 0.66 * fold
      angles[side + "Foot", default: .zero].x += heel + 0.87 * fold
      angles[side + "Toe", default: .zero].x -= 0.21 * fold
      angles[side + "Ear1", default: .zero] += V(-0.5 * air, 0, s * (0.23 * load - 0.19 * bark))
    }
  }

  // First branch of Frame.compose, with its normal battle defaults as
  // inputs. Leave the final wide-screen correction and lens follow intact.
  func compose(
    _ aspect: Float, _ quiet: Bool, _ center: inout SIMD3<Float>, _ theta: inout Float,
    _ slope: inout Float, _ size: inout Float
  ) {
    if quiet {
      // Two locked shots. Cut on the bright shell rather than dropping
      // the still-visible trainer from the wide shot on his exit.
      if phase == WallyEmerge && step >= 4 { return }
      center = V(8.15, 1.02, 16.18)
      theta = 0.44
      slope = 0.32
      size = max(1.8, 4.15 / aspect)
      return
    }
    let look: Float
    switch phase {
    case WallySlide: look = smooth(step, 2, 120)
    case WallyCry: look = 1
    case WallyWatch: look = 1 - smooth(step, 35, 127)
    default: look = 0
    }
    let age = phase == WallyCast ? step : phase == WallyEmerge ? 45 + step : -33
    let chase = smooth(age, -9, 44)
    let settle = smooth(age, 65, 100)
    let near = V(Self.mark.position.x + 0.43, 0.87, Self.mark.position.y - 0.18)
    let far = V(11.04, 0.58, 14.22)
    let aim = near + (far - near) * look + (Self.outlet - near) * chase
    let rise = 0.69 * sin(.pi * chase) + 0.12 * pulse(age, 44, 65)
    let framing = aim + V(0, rise, 0)
    let arc = sin(.pi * look)
    // Look down the lane as we cross it. On a narrow screen a straight
    // lateral pan loses both subjects in the middle of the clearing.
    let close = max(1.17, 1.03 / aspect) + max(0.57, 1.71 / aspect) * arc + 0.14 * sin(.pi * chase)
    center = framing + (center - framing) * settle
    let angle = 0.46 - 0.63 * look - 0.69 * chase - 0.64 * arc
    let tilt = 0.18 + 0.13 * look + 0.17 * arc + 0.11 * chase
    theta = angle + (theta - angle) * settle
    slope = tilt + (slope - tilt) * settle
    size = close + (size - close) * settle
  }
}
