import Foundation
import simd

extension FieldActor {
  var surfing: Bool { graphic == 2 || graphic == 92 || graphic == 111 || graphic == 112 }
}

// Some base packs use ordinary walk cycles in the two surface rider slots.
// Keep the original ride animation for seated models and unknown layouts.
enum SurfaceCostume {
  private struct Scene: Decodable {
    struct Chunk: Decodable { let poses: Int }
    let chunks: [Chunk]
  }

  static func replacements(_ root: URL) -> [Int32: Int32] {
    var result: [Int32: Int32] = [:]
    let people = root.appendingPathComponent("humans")
    for (ride, idle): (Int32, Int32) in [(2, 0), (92, 89)] {
      let folder = people.appendingPathComponent(String(idle))
      guard ["scene.json", "scene.bin"].allSatisfy({
        FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
      }), let data = try? Data(contentsOf: people.appendingPathComponent("\(ride)/scene.json")),
        let scene = try? JSONDecoder().decode(Scene.self, from: data),
        !scene.chunks.isEmpty, scene.chunks.allSatisfy({ $0.poses == 13 })
      else { continue }
      result[ride] = idle
    }
    return result
  }

  static func stand(_ pose: inout Pose, graphic: Int32, contact: Float) {
    pose.graphic = graphic
    pose.phase = 0
    pose.weight = 0
    // Move the foot origin to the animated saddle after current and bank.
    let height = contact * 0.61
    let direction = V2(sin(pose.yaw), cos(pose.yaw))
    pose.position += direction * (sin(pose.tilt) * height)
    pose.lift += cos(pose.tilt) * height
  }
}

struct SurfRide {
  static let mount: Int32 = 9720
  struct Signal {
    let phase: Int32
    let partner: Int32
    let jump: Float
    let diveTick: Int32
    var transfer: Bool { phase == 1 || phase == 2 || phase == 4 || diveTick > 0 }
  }

  #if EMERALD_PACKAGE
  private static let surfaceCache = GenerationValue(SurfaceCostume.replacements)
  private static var surfaceModels: [Int32: Int32] { surfaceCache.value(at: content) }
  private static let ridersCache = GenerationValue(loadRiders)
  private static var riders: Set<Int32> { ridersCache.value(at: content) }
  #else
  private static let surfaceModels = SurfaceCostume.replacements(content)
  private static let riders = loadRiders(content)
  #endif
  private static func loadRiders(_ root: URL) -> Set<Int32> {
    Set(
      [2, 92, 111, 112].filter { id in
        let folder = root.appendingPathComponent("humans/\(id)")
        return ["scene.json", "scene.bin"].allSatisfy { part in
          FileManager.default.fileExists(atPath: folder.appendingPathComponent(part).path)
        }
      })
  }
  func supported(_ signal: Signal, hero: FieldActor) -> Bool {
    if signal.phase == 0 { return !hero.surfing }
    let id: Int32 = [89, 92, 93, 112].contains(Int(hero.graphic)) ? 92 : 2
    let equipped = signal.phase == 5 && Self.riders.contains(Int32(hero.graphic))
    guard equipped || Self.riders.contains(id) else { return false }
    let partner = ridingPartner(signal)
    return Duel.installed.contains(partner == 0 ? 313 : partner)
  }

  private func ridingPartner(_ signal: Signal) -> Int32 {
    if swimming && species != 0
      && (signal.phase != 1 || signal.partner == 0 || signal.partner == species)
    {
      return species
    }
    return Self.surfer(signal.partner)
  }

  // The last field effect can belong to a different move after a warp.
  // Prefer the reported Surf user. On a cold restore only infer a partner
  // when the party has a single possible Surf species.
  private static func surfer(_ reported: Int32) -> Int32 {
    var candidates = Set<Int32>()
    for slot in 0..<6 {
      var mon = BattleMon()
      guard battleReadPartySlot(UInt32(slot), &mon),
        [mon.moves.0.id, mon.moves.1.id, mon.moves.2.id, mon.moves.3.id].contains(57)
      else { continue }
      if mon.species == reported { return reported }
      candidates.insert(mon.species)
    }
    guard candidates.count == 1, let only = candidates.first else { return 0 }
    return only
  }

  // Keep the three fitted contacts. For other dex meshes measure the
  // top under the hips once per ride, excluding spread wings and tails.
  private struct Contact {
    let scale, submerged: Float
    var seatAdjustment: Float = 0
    var saddle = false

    static func fit(_ species: Int32) -> Contact {
      switch species {
      case 183: return Contact(scale: 1.045, submerged: 0.307)
      case 184: return Contact(scale: 1.08, submerged: 0.307)
      case 0, 313: return Contact(scale: 0.535, submerged: 0.622)
      default: break
      }
      struct Scene: Decodable {
        struct Chunk: Decodable { let vertex, stride: Int }
        let chunks: [Chunk]
        let rigs: [String: [RescueJoint]]?
      }
      let folder = Duel.directory.appendingPathComponent(String(species))
      let height = Duel.catalog?.lookup(species)?.pack.standingHeight ?? 0
      let fallback = Contact(scale: height > 0 ? 1.1 / height : 0.57, submerged: 0.54)
      guard let json = try? Data(contentsOf: folder.appendingPathComponent("scene.json")),
        let scene = try? JSONDecoder().decode(Scene.self, from: json),
        let data = try? Packs.data(folder.appendingPathComponent("scene.bin"))
      else { return fallback }
      if species == 406, let joints = scene.rigs?.values.first, RideSkeleton(406, joints) != nil {
        return Contact(
          scale: joints.count == 56 ? 1.06 : 0.86, submerged: -0.396, seatAdjustment: 0.0,
          saddle: true)
      }
      var top: Float = 0
      var span: Float = 0
      for chunk in scene.chunks {
        guard chunk.vertex >= 0, chunk.stride > 0, chunk.stride % 20 == 0,
          chunk.vertex <= data.count - chunk.stride
        else { return fallback }
        data.withUnsafeBytes { bytes in
          for i in stride(from: chunk.vertex, to: chunk.vertex + chunk.stride, by: 20) {
            func axis(_ offset: Int) -> Float {
              Float(bytes.loadUnaligned(fromByteOffset: i + offset, as: Int16.self)) / 768
            }
            let radius = max(abs(axis(0)), abs(axis(4)))
            span = max(span, radius)
            if radius < 0.24 { top = max(top, axis(2)) }
          }
        }
      }
      guard top > 0, span > 0 else { return fallback }
      let scale = min(1.16 / top, 1.44 / span, 1.65 / max(height, top))
      // The seated hips are 0.64 above the trainer root, which rides
      // 0.085 below the surface. Keep broad, low bodies in the water.
      let depth = top * scale - 0.555
      return Contact(
        scale: scale, submerged: max(0.03, depth), seatAdjustment: min(0, depth - 0.03))
    }
  }

  static func read() -> Signal {
    var data = SurfState()
    let phase = fieldSurfRead(&data)
    return Signal(phase: phase, partner: data.partner,
                  jump: phase == 2 || phase == 4 ? Float(data.frame) / 32 : 0,
                  diveTick: phase == 3 || phase == 5 ? data.frame : 0)
  }

  private(set) var wake = SurfWake()
  private(set) var current = CurrentRide()
  private(set) var swimming = false
  var waterVisible: Bool { swimming || (vessel?.visible ?? 0) > 0 }
  static let berth: Int32 = 9721
  private var vessel: Submarine?
  private var calling: Float = 0
  private var time: Float = 0
  private var species: Int32 = 0
  private var contact = Contact.fit(0)
  private var previous: V2?
  private var lastRide: Signal?
  private var previousPhase: Int32 { lastRide?.phase ?? 0 }
  private var heading: Float = 0
  private var power: Float = 0
  private var stroke: Float = 0
  private var map: Int32 = -1
  private var crossing: DiveCrossing?
  private var arrival = 0

  // On the 127 → 128 connection the new header is two ticks ahead of
  // the avatar. Test both coordinate systems before shifting the wake.
  func waitingForTransfer(_ link: Region.Link) -> Bool {
    guard swimming, let previous else { return false }
    var actors = [FieldActor](repeating: FieldActor(), count: 24)
    let count = Int(townActors(&actors))
    guard let rider = actors.prefix(count).first(where: { $0.id == 255 && $0.surfing }) else {
      return false
    }
    let point = V2(rider.x, rider.z)
    return distance(point, previous) < distance(point + V2(link.x, link.z), previous)
  }

  private func ramp(_ f: Float) -> Float {
    let t = min(1, max(0, f))
    return t * t * (3 - 2 * t)
  }

  mutating func sample(
    _ state: Signal, hero: FieldActor, map id: Int32, field: Follow, poses: inout [Int32: Pose]
  ) {
    if map != id {
      let entering = crossing != nil && ((previousPhase == 3 && state.phase == 5)
        || (previousPhase == 5 && state.phase == 3))
      if let link = RegionStream.catalog[map]?.links.first(where: { $0.id == id }),
        (state.phase == 3 || state.phase == 5), let point = previous
      {
        let shift = V2(-link.x, -link.z)
        wake.rebase(shift)
        current.rebase(shift)
        previous = point + shift
      } else {
        self = Self()
      }
      if entering { arrival = 35 }
      map = id
    }
    crossing = nil
    wake.advance()
    if state.phase == 0 && (id == 0x0909 || id == 0x1918) {
      if vessel == nil { vessel = Submarine() }
      vessel?.sail(id, poses: &poses, field: field, wake: &wake)
      return
    }
    guard state.phase > 0, var trainer = poses[255] else {
      if swimming {
        let fading = wake
        self = Self()
        map = id
        wake = fading
      }
      return
    }
    let partner = ridingPartner(state)
    if species != partner {
      species = partner
      contact = Contact.fit(species)
    }
    swimming = true
    time += 1
    let deep = state.phase == 5
    let girl = [89, 92, 93, 112].contains(Int(hero.graphic))
    let angle = Pose.angle(hero.face)
    if previous == nil { heading = angle }
    if let course = current.sample(state, hero: hero, map: id, heading: heading) {
      heading = course
    } else {
      heading += atan2(sin(angle - heading), cos(angle - heading)) * 0.35
    }
    let forward = V2(sin(heading), cos(heading))
    let jumping = state.phase == 2 || state.phase == 4
    let target = V2(Float(hero.tx), Float(hero.tz))
    let entered = state.phase == 2
    let landing = state.phase == 4
    let callingNow = state.phase == 1
    if callingNow {
      if state.partner != 0 && calling < 26 { calling = 26 }
      calling += 1
    }
    var center = current.center ?? V2(hero.x, hero.z)
    if callingNow { center = target + forward }
    if jumping { center = entered ? target : target - forward }
    let step = distance(center, previous ?? center)
    if step > 1.75 { wake = SurfWake() }
    let speed: Float = step < 0.5 && (state.phase == 3 || deep) ? min(1, 8 * step) : 0
    power += (speed - power) * 0.235
    stroke += deep ? 0.039 + 0.129 * power : 0.064 + 0.158 * power
    let motion = sin(stroke)
    let buoyancy = 0.042 * motion + 0.021 * sin(time * 0.11 + 1.17)
    let surface: Float = id == 0x1200 ? 0.075 : 0.028
    let progress = state.jump
    let seat: Float = jumping ? (entered ? progress : 1 - progress) : 1
    let flight = jumping ? sin(progress * .pi) : 0
    let load = entered ? ramp((progress - 0.84) * 6) : 0
    let bounce = state.phase == 3 ? wake.compression : 0
    let dip = 0.087 * load + bounce
    let flotation = surface + buoyancy - dip
    let amount: Float =
      callingNow ? ramp((calling - 25) / 13) : landing ? 1 - ramp((progress - 0.22) * 1.58) : 1
    let turn = callingNow ? 2.61 * (1 - ramp((calling - 56) / 45)) : 0
    let surfSpecies: Int32 = species == 0 ? 313 : species
    let marill = surfSpecies == 183, azumarill = surfSpecies == 184
    let basePitch: Float = marill ? 0.096 : azumarill ? 0.143 : 0.009
    let tilt = basePitch + 0.048 * cos(stroke) + 0.029 * power
    var body = Pose(
      position: center, graphic: surfSpecies, yaw: heading + turn)
    let face = V2(sin(body.yaw), cos(body.yaw))
    if marill { body.position -= face * 0.207 }
    if azumarill { body.position -= face * 0.376 }
    body.scale = contact.scale * amount
    body.lift =
      flotation - contact.submerged * amount
      + (callingNow ? 0.43 * sin(.pi * ramp((calling - 25) / 32)) : 0)
    body.tilt = tilt
    body.phase = stroke
    body.weight = power
    body.flash = 1 - amount
    trainer.action = .zero
    trainer.weight = 1
    trainer.yaw = heading
    if callingNow {
      trainer.graphic = girl ? 93 : 3
      let cue =
        4 * ramp(calling / 27) + 2 * ramp((calling - 27) / 24) + 5 * ramp((calling - 73) / 35)
      trainer.phase = cue * (2 * .pi / 12)
      trainer.yaw += 0.25 * sin(.pi * ramp((calling - 12) / 87))
      trainer.position = target - forward * (0.128 * sin(.pi * ramp((calling - 12) / 89)))
      trainer.tilt = 0
      trainer.lift = 0
      wake.call(trainer.position, center: body.position, age: calling, amount: amount)
    } else {
      trainer.graphic = girl ? 92 : 2
      let arc =
        seat < 1 ? 5 * seat : 5 + 12 * stroke.truncatingRemainder(dividingBy: 2 * .pi) / (2 * .pi)
      trainer.phase = arc * (2 * .pi / 18)
      trainer.position = jumping ? target - forward * (1 - progress) : center
      trainer.tilt = seat * 0.026 * cos(stroke) + 0.189 * flight * (1 - 2 * progress)
      trainer.lift =
        0.79 * flight + (flotation + (marill ? -0.072 : -0.085) - 0.027 * motion) * seat
      trainer.lift += contact.seatAdjustment * seat
      if landing { trainer.lift += 0.045 * flight }
      if contact.saddle && !jumping {
        trainer.lift = body.lift - trainer.scale * 0.61
        trainer.tilt = body.tilt
      }
    }
    if deep {
      // In the water column the mount carries the trainer above the sand.
      // A power stroke first pulls the nose down and then lifts the saddle
      // through the glide. Keep both origins on that same pitching axis.
      let breath = sin(time * (2 * .pi / 174))
      let buoy = 0.94 + 0.081 * breath + 0.057 * cos(stroke - 0.74) - 0.13 * power
      let pitch = 0.042 * motion + power * (0.14 + 0.063 * cos(stroke))
      let costume: Int32 = girl ? 112 : 111
      if Self.riders.contains(costume) {
        trainer.graphic = costume
        trainer.phase = stroke
      }
      trainer.tilt += pitch + 0.017 * breath
      body.tilt += pitch
      body.lift += buoy
      trainer.lift += buoy + 0.012 * breath
      trainer.position += forward * ((trainer.lift - body.lift) * sin(pitch))
    }
    if state.diveTick > 0 {
      let shot = DiveCrossing(rider: trainer, mount: body, ascending: deep)
      shot.stroke(Float(state.diveTick), rider: &trainer, mount: &body)
      crossing = shot
    } else if arrival > 0 {
      arrival -= 1
      DiveCrossing.arrive(deep, frame: 35 - arrival, rider: &trainer, mount: &body)
      if !deep && arrival == 26 { wake.splash(center, surface: surface, landing: true) }
    }
    current.fit(&trainer, &body)
    if !deep, state.diveTick == 0, let idle = Self.surfaceModels[girl ? 92 : 2] {
      SurfaceCostume.stand(&trainer, graphic: idle, contact: callingNow ? 0 : seat)
    }
    poses[255] = trainer
    if amount > 0.001 { poses[Self.mount] = body }
    if deep {
      if id == 0x1a18 { Submarine.berth(poses: &poses, field: field, clock: time) }
      wake.shore(field)
      wake.dive(trainer, power: power, clock: time, stroke: stroke)
      previous = center
      lastRide = state
      return
    }
    if (callingNow && calling == 54) || (state.phase == 3 && previousPhase == 2)
      || (landing && previousPhase == 3)
    {
      wake.splash(center, surface: surface, landing: state.phase == 3)
    }
    wake.shore(field)
    wake.sample(center, forward: forward, level: surface, amount: amount, power: power, clock: time)
    previous = center
    lastRide = state
  }

  // During a warp the hero object disappears before its replacement exists.
  // Keep moving the visible pair, without advancing the emulator or input.
  mutating func hold(
    _ phase: RegionPhase, hero: FieldActor?, field: Follow, poses: inout [Int32: Pose]
  ) -> Bool {
    // A submerged doorway has no Dive call. The cartridge parks the pair
    // on the exit tile, then replaces its object pool during the loader.
    // Continue the same buoyancy, stroke and bubble simulation at that tile.
    if phase == RegionFade || phase == RegionLoad, crossing == nil,
      let ride = lastRide, ride.phase == 5, let hero, hero.surfing
    {
      sample(ride, hero: hero, map: map, field: field, poses: &poses)
      return true
    }
    guard phase == RegionFade || phase == RegionLoad, var shot = crossing else {
      crossing = nil
      return false
    }
    shot.frame += 1
    crossing = shot
    time += 1
    var rider = shot.rider, body = shot.mount
    shot.stroke(80 + Float(shot.frame), rider: &rider, mount: &body)
    poses[255] = rider
    poses[Self.mount] = body
    wake.advance()
    if shot.ascending {
      wake.dive(rider, power: 1, clock: time, stroke: body.phase)
    } else {
      let face = V2(sin(rider.yaw), cos(rider.yaw))
      if shot.frame == 7 || shot.frame == 16 {
        wake.splash(rider.position, surface: 0.028, landing: shot.frame == 7)
      }
      wake.sample(rider.position, forward: face, level: 0.028,
                  amount: 1 - ramp(Float(shot.frame) / 22), power: 0, clock: time)
    }
    return true
  }

  // Use joint names, not a particular editor's numbering. The supplied
  // source and the corrected combat skin have different link hierarchies.
  static func palette(_ joints: [RescueJoint], _ body: Pose) -> [simd_float4x4]? {
    guard let species = body.graphic, species == 183 || species == 184 || species == 313,
      !joints.isEmpty, joints.count <= 64
    else { return nil }
    typealias V = SIMD3<Float>
    let t = body.phase
    let stroke: Float = 0.29 + 0.71 * body.weight
    var result = [simd_float4x4]()
    for (i, bone) in joints.enumerated() {
      guard bone.parent < i else { return nil }
      let name = bone.name
      let s: Float = bone.pivot.x >= 0 ? 1 : -1
      var angle = V.zero
      switch name {
      case "LEar1", "REar1":
        angle = V(-0.28 + 0.13 * cos(t), 0.13 * s, -s * (0.84 + 0.08 * sin(t)))
      case "LEar2", "REar2", "LEar3", "REar3", "LEar4", "REar4":
        let q = t - 0.36 * Float(name.last?.wholeNumberValue ?? 1)
        angle = V(-0.10 + 0.19 * stroke * sin(q), 0, 0.08 * s * cos(q))
      case "LFoot", "RFoot":
        angle.x = 0.72 + 0.45 * stroke * cos(t + s * 1.37)
      case "LForeArm", "RForeArm":
        angle.y = -s * (0.52 + 0.49 * stroke * sin(t - 0.75))
      case "Mask", "head": angle = V(-0.066 * cos(t), 0.034 * sin(t), 0.043 * sin(t))
      case "L_Ear", "R_Ear", "left_ear", "right_ear":
        angle = V(0.25 + 0.108 * cos(t - 0.6 * s), -s * 0.09, -s * (0.134 + 0.093 * sin(t)))
      case "L_Rim", "R_Rim": angle.x = 0.169 * sin(t - .pi / 2)
      case "L_Paddle", "R_Paddle", "left_arm_01", "right_arm_01":
        angle = V(0, -s * stroke * 0.53 * sin(t), -s * (0.94 + 0.31 * stroke * cos(t)))
      case "L_Paw", "R_Paw", "left_arm_02", "right_arm_02": angle.x = 0.46 * sin(t - 0.48)
      case "L_Pad", "R_Pad", "left_foot", "right_foot":
        angle.x = 0.67 + 0.36 * stroke * cos(t + s * 1.39)
      case "LArm", "RArm":
        if species == 184 {
          angle = V(0.17 * sin(t), -s * 0.74 * stroke * sin(t), -s * (0.71 + 0.31 * stroke * cos(t)))
        } else {
          angle = V(0.11 * sin(t), s * 0.18 * stroke * sin(t), -s * (0.198 + 0.167 * stroke * cos(t)))
        }
      case "Float": angle.z = 0.35 * sin(t * 0.91)
      default:
        if name.lowercased().hasPrefix("tail"), let joint = Int(name.filter(\.isNumber)) {
          // Raise the float clear of the wash. Delay the side kick by
          // one link at a time to send a travelling pulse down the tail.
          let q = t - Float(joint) * 0.34
          angle.x = (joint == 1 ? 0.37 : 0) + 0.047 * cos(q)
          angle.y = 0.103 * sin(q) * stroke
        }
      }
      let rx = simd_quatf(angle: angle.x, axis: V(1, 0, 0))
      let ry = simd_quatf(angle: angle.y, axis: V(0, 1, 0))
      let rz = simd_quatf(angle: angle.z, axis: V(0, 0, 1))
      let rotation = ry * rx * rz
      var local = simd_float4x4(rotation)
      local.columns.3 = SIMD4(bone.pivot - rotation.act(bone.pivot), 1)
      result.append(bone.parent < 0 ? local : result[bone.parent] * local)
    }
    return CurrentRide.banked(result, body: body)
  }
}

// The call supplies the first eighty ticks. The continuation occurs only
// inside the original warp. Both models pivot around the same saddle.
private struct DiveCrossing {
  let rider, mount: Pose
  let ascending: Bool
  var frame = 0

  private static func smooth(_ t: Float) -> Float {
    let u = min(1, max(0, t))
    return u * u * (3 - 2 * u)
  }
  private static func pivot(
    angle: Float, rise: Float, reach: Float, rider: inout Pose, mount: inout Pose
  ) {
    let forward = V2(sin(rider.yaw), cos(rider.yaw))
    let saddle = rider.lift + 0.64
    let center = rider.position
    let reachRider = rider.position + forward * (reach - 0.64 * sin(angle))
    let fore = dot(mount.position - center, forward)
    let below = mount.lift - saddle
    mount.position = center + forward * (reach + fore * cos(angle) + below * sin(angle))
    mount.lift = saddle + rise + below * cos(angle) - fore * sin(angle)
    rider.lift = saddle + rise - 0.64 * cos(angle)
    rider.position = reachRider
    rider.tilt += angle
    mount.tilt += angle
  }
  func stroke(_ tick: Float, rider: inout Pose, mount: inout Pose) {
    let load = Self.smooth((tick - 8) / 37) * (1 - Self.smooth((tick - 52) / 18))
    let launch = Self.smooth((tick - 61) / 25)
    let carry = Self.smooth((tick - 80) / 30)
    let cast = sin(.pi * Self.smooth((tick - 60) / 27))
    let arch = ascending ? -0.67 * launch : 0.55 * launch + 0.71 * carry - 0.33 * cast
    let rise = ascending ? 0.61 * launch + 3.14 * carry : 0.55 * cast - 2.36 * carry
    Self.pivot(angle: arch + 0.16 * load, rise: rise - 0.14 * load,
               reach: 0.41 * launch + 0.26 * carry, rider: &rider, mount: &mount)
    mount.phase += 1.23 * launch + 3.8 * carry
    mount.weight = max(mount.weight, launch)
  }
  static func arrive(_ deep: Bool, frame: Int, rider: inout Pose, mount: inout Pose) {
    let t = Float(frame)
    let settle = 1 - smooth(t / 32)
    let angle = deep ? 0.61 * settle : -0.37 * cos(0.16 * t) * settle
    let drop = deep ? 1.87 * settle : -1.06 * cos(0.204 * t) * settle * settle
    pivot(angle: angle, rise: drop, reach: -0.35 * settle, rider: &rider, mount: &mount)
  }
}

// On the surface the sub is object 8 in the harbor and object 4 in
// the hideout. Underwater the hull is four metatiles wide. The four
// invisible conversation targets on top of it remain cartridge-only.
private struct Submarine {
  private var last: V2?
  private var clock: Float = 0
  private var wash: Float = 0
  private(set) var visible = 0

  static func berth(poses: inout [Int32: Pose], field: Follow, clock: Float) {
    guard field.width == 14, field.height == 9, field.cells.count == 126,
      (0..<4).allSatisfy({ Int(field.cells[4 * 14 + 5 + $0] & 1023) == 0x2e0 + $0 }),
      HumanCatalog.url(for: SurfRide.berth, map: 0x1a18, live: 141) != nil
    else { return }
    // The hull's local centre is .54 tiles starboard of the anchor.
    var pose = Pose(position: V2(6.5, 3.46), graphic: 141, yaw: -.pi / 2)
    pose.scale = 0.84
    pose.weight = 1
    pose.phase = clock * 0.008
    pose.tilt = 0.009 * cos(clock * 0.027)
    pose.lift = 0.68 + 0.029 * sin(clock * 0.031)
    poses[SurfRide.berth] = pose
  }

  mutating func sail(
    _ id: Int32, poses: inout [Int32: Pose], field: Follow, wake: inout SurfWake
  ) {
    let harbor = id == 0x0909
    let slot: Int32 = harbor ? 1008 : 1004
    guard var boat = poses[slot], boat.graphic == 141 else {
      last = nil
      visible = max(0, visible - 1)
      return
    }
    visible = 44
    let water: Float = harbor ? -0.432 : 0
    let ship = boat.position
    let speed = distance(ship, last ?? ship)
    last = ship
    clock += 1
    // Both scripts remove the hull while it could still be inside the
    // expanded camera. Dip through the water over the final two tiles.
    let remaining = harbor ? 16 - ship.x : ship.x - 15
    let t = 1 - min(1, max(0, remaining / 2.25))
    let dive = t * t * (3 - 2 * t)
    boat.tilt = 0.013 * cos(clock * 0.029) + 0.23 * sin(.pi * dive)
    boat.lift = water + 0.038 * sin(clock * 0.042) - 2.08 * dive
    poses[slot] = boat

    let forward = V2(sin(boat.yaw), cos(boat.yaw))
    let hull = ship + V2(forward.y, -forward.x) * 0.54
    let stern = hull - forward * 1.83
    let energy = speed < 0.3 ? min(1, speed * 12) : 0
    wake.shore(field)
    if dive >= 0.42 && wash < 0.42 { wake.splash(hull, surface: water, landing: false) }
    if dive >= 0.85 && wash < 0.85 { wake.splash(stern, surface: water, landing: false) }
    wash = dive
    wake.sample(stern, forward: forward, level: water, amount: 1 - dive,
                power: energy, clock: clock)
  }
}
