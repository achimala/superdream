#if DEBUG
  import Foundation

  // Only isolated -UITest study sessions can opt into these private fixtures.
  // Input is applied to the real core before sampling the live presentation.
  // Skips analog reconciliation and accelerated battle timing for exact frame identity.
  final class Journey {
    struct Stop: Decodable {
      let name: String
      let steps: [[Int32]]
      let area, x, z, callback: Int32
      var starter: StarterCheck? = nil
    }
    struct StarterCheck: Decodable {
      let index, ally, hp, foe, foeHP, pp: Int32
      let locked: Bool
      func matches() -> Bool {
        guard gameLocked() == locked else { return false }
        if ally == 0 { return rescueMode() == 2 && starterIndex() == index }
        let a = rescueCombatant(0), b = rescueCombatant(1)
        return a.species == ally && a.hp == hp && a.pp1 == pp && b.species == foe && b.hp == foeHP
      }
    }
    static let folder = fixtureRoot.appendingPathComponent("Journey")
    // All post-Rustboro chapters use the same clock for Match Call events.
    private static func chapter(_ name: String) -> String? {
      let tapes = [
        ("dew", "dewford"), ("letter", "letter"), ("mau", "mauville"),
        ("fall", "fallarbor"), ("lava", "lavaridge"), ("norm", "petalburg"),
        ("surf", "surf"), ("fort", "fortree"), ("wind", "winona"),
        ("pyre", "pyre"), ("magma", "magma"), ("aqua", "aqua"), ("mind", "mind"),
        ("deep", "deep"), ("floor", "seafloor"), ("tide", "sootopolis"), ("sky", "juan"),
        ("climb", "evergrande"), ("road", "victoryroad"), ("stock", "supplies"),
        ("elite", "elite"), ("champ", "champion"), ("frontier", "frontier"),
        ("summit", "summit"), ("tower", "tower"),
      ]
      return tapes.first { name.hasPrefix($0.0) }?.1
    }
    static func requested() throws -> Journey? {
      let args = ProcessInfo.processInfo.arguments
      guard args.contains("-UITest"), let i = args.firstIndex(of: "-Journey"),
        i + 1 < args.count
      else { return nil }
      let name = args[i + 1]
      // A failed badge attempt from the same first-turn snapshot. Select
      // Pound, then play through both loss pages and wait for the heal.
      if name == "roxanneLoss" {
        let attacks: [[Int32]] = Array(repeating: [[1, 4], [0, 10]], count: 230).flatMap { $0 }
        let white = Stop(name: "whiteOut", steps: [[64, 7], [0, 21]] + attacks,
                         area: 0x030b, x: 5, z: 3, callback: 0x08038421)
        let outside = Stop(name: "returnToCenter", steps: [[1, 4], [0, 285]],
                           area: 0x0300, x: 16, z: 39, callback: 0x08085E5D)
        return Journey([white, outside], "geodude", args.contains("-Replay"), args.contains("-FastReplay"))
      }
      // Optional paths have disjoint names, e.g. torchicChoice or mudkipWild.
      // "torchic" by itself still means the rival on the main Treecko route.
      if Encounter.names.contains(where: { name.hasPrefix($0.lowercased()) && name.count > $0.count }) {
        let file = folder.appendingPathComponent("starterPaths.json")
        if FileManager.default.fileExists(atPath: file.path) {
          let paths = try JSONDecoder().decode([[Stop]].self, from: Data(contentsOf: file))
          if let path = paths.first(where: { $0.contains(where: { $0.name == name }) }) {
            return Journey(path, name, args.contains("-Replay"), args.contains("-FastReplay"))
          }
        }
      }
      // Each new chapter starts from a copy of the previous final checkpoint.
      // Keep cold-boot runs and their stop totals unchanged.
      let file = (chapter(name) ?? "tape") + ".json"
      let tape = try JSONDecoder().decode(
        [Stop].self, from: Data(contentsOf: folder.appendingPathComponent(file)))
      // Short wild encounter branches. Validate the lead, actual PP cost and
      // field callback, including the poison/level-up case in Petalburg Woods.
      let wild: [String: (Int32, Int32, Int32, Int32, Int32, Int32, Int32)] = [
        "old2": (155, 4096, 13, 11, 7, 7, 28),
        "catcher": (285, 2840, 20, 18, 11, 16, 15),
        "ww2": (285, 2840, 6, 19, 11, 20, 15),
      ]
      if let (count, area, x, z, level, hp, pp) = wild[name] {
        let end = Stop(name: name + "Return",
          steps: Array(repeating: [[1, 4], [0, 10]], count: Int(count)).flatMap { $0 },
          area: area, x: x, z: z, callback: 0x08085E5D)
        let branch = Journey([end], name, args.contains("-Replay"), args.contains("-FastReplay"))
        branch.expectedLead = (level, hp, pp)
        return branch
      }
      guard name == "boot" || name == "spawn" || tape.contains(where: { $0.name == name }) else {
        throw Session.Failure.checkpoint
      }
      return Journey(tape, name, args.contains("-Replay"), args.contains("-FastReplay"))
    }
    let start: URL?
    let tape: [Stop]
    let batch: Int
    private let recordedClock: Bool
    private let campaignClock: Int64?
    private let stopAtStats = ProcessInfo.processInfo.arguments.contains("-StopAtStats")
    var expectedLead: (Int32, Int32, Int32)?
    var enabled: Bool
    var index: Int
    var step = 0, count: Int32 = 0
    var native = 0, menus = 0, total = 0
    private var heldOverlay: Bool?
    init(_ tape: [Stop], _ name: String, _ replay: Bool, _ fast: Bool) {
      self.tape = tape
      index = (tape.firstIndex { $0.name == (name == "spawn" ? "outside" : name) } ?? -1) + 1
      start =
        name == "boot"
        ? nil : (name == "spawn" ? fixtureRoot : Self.folder).appendingPathComponent(name + ".state")
      enabled = replay && index < tape.count
      batch = fast ? 60 : 1
      recordedClock = Self.chapter(name) != nil
      // A fresh cartridge Save carries a real RTC latch. The campaign harness
      // advances the emulated date between boots so Match Call can ring.
      let args = ProcessInfo.processInfo.arguments
      if name == "boot", replay, let i = args.firstIndex(of: "-JourneyClockMS"), i + 1 < args.count {
        campaignClock = Int64(args[i + 1])
      } else {
        campaignClock = nil
      }
    }
    func tick(_ profile: GameProfile, trace: ((Stop, Int, Int32, Int) -> Void)? = nil,
      waiting: (() -> Bool)? = nil, showingStage: (() -> Bool)? = nil, hasOverlay: () -> Bool
    ) {
      if let campaignClock { gameSetClock(true, campaignClock) }
      else if recordedClock { journeyClock(true) }
      defer { if recordedClock || campaignClock != nil { journeyClock(false) } }
      for _ in 0..<batch where enabled {
        let stop = tape[index]
        let pair = stop.steps[step]
        // A blocked frame is already emulated. Do not consume a second
        // input or advance its animations before the first can be shown.
        let overlay: Bool
        if let heldOverlay {
          overlay = heldOverlay
        } else {
          gameStep(pair[0])
          profile.sample()
          overlay = hasOverlay()
        }
        if waiting?() == true {
          heldOverlay = overlay
          return
        }
        heldOverlay = nil
        // Hand control back to real input at a cartridge wait. The exact
        // route otherwise taps A every 14 frames and dismisses both pages.
        if stopAtStats, let scene = profile as? EmeraldProfile,
          scene.encounter.duel.active, scene.encounter.duel.growth != nil {
          enabled = false
          return
        }
        total += 1
        let nativeFrame: Bool
        if let showingStage { nativeFrame = showingStage() }
        else if case .town = profile.presentation { nativeFrame = true }
        else { nativeFrame = false }
        let overlayFrame = !nativeFrame && overlay
        if nativeFrame { native += 1 }
        else if overlayFrame { menus += 1 }
        trace?(stop, total, pair[0], nativeFrame ? 0 : overlayFrame ? 1 : 2)
        count += 1
        if count < pair[1] { continue }
        count = 0
        step += 1
        if step != stop.steps.count { continue }
        var ok = journeyAt(stop.area, stop.x, stop.z, Int32(emeraldAddress(UInt32(stop.callback))))
        if stop.name == "whiteOut" {
          var f = BattleFrame()
          ok = ok && battleRead(&f) && f.outcome == BattleLost && f.waiting
            && f.battlers.1.stringID == 32 && f.battlers.0.mon.hp == 0
        }
        if stop.name == "returnToCenter" { ok = ok && !gameLocked() }
        if let starter = stop.starter { ok = ok && starter.matches() }
        if let (level, hp, pp) = expectedLead {
          let lead = rescueCombatant(0)
          ok = ok && lead.level == level && lead.hp == hp && lead.pp1 == pp
          NSLog("Journey lead Lv %d HP %d PP %d", lead.level, lead.hp, lead.pp1)
        }
        NSLog("Journey %@ %@ enhanced %d/%d menus %d", stop.name, ok ? "pass" : "DIVERGED", native, total, menus)
        step = 0
        native = 0
        menus = 0
        total = 0
        index += 1
        enabled = ok && index < tape.count
      }
    }
  }
#endif
