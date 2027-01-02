import CryptoKit
import Foundation
import os
#if canImport(CartridgeUI)
  import CartridgeUI
#endif
#if canImport(simd)
  import simd
#endif
#if canImport(Compression)
import Compression
#endif
#if canImport(zlib)
import zlib
#endif

/// Structural check of one immutable, installed native generation. Materials
/// owns shader/layout compatibility and texture slot validation. No Metal,
/// session state, disk cache, or speculative allocation from a binary header.
nonisolated enum ArtworkCheck {
  nonisolated static func validate(_ root: URL) throws {
    try Generation(root).check()
  }

  private struct Invalid: LocalizedError, CustomStringConvertible {
    let description: String
    var errorDescription: String? { "Invalid artwork in " + description }
    init(_ path: String, _ reason: String) { description = "\(path.prefix(128)) • \(reason)" }
  }

  private static let mib = 1 << 20
  private static let rescueIDs: Set<Int> = [277, 280, 283, 288]
  private static func bounded(_ x: Float) -> Bool { abs(x) <= 65536 }
  private static func vector(_ v: [Float], _ n: Int = 3) -> Bool {
    v.count == n && v.allSatisfy(bounded)
  }

  /// Consume an exact, case-sensitive inventory. Paths derived from metadata
  /// must resolve here, even on case-insensitive volumes. Reject orphan files,
  /// empty directories and non-regular nodes, including hidden entries.
  private final class Generation {
    // An overlay reuses most of the preceding generation's compact meshes.
    // Retain only fingerprints of the last successful check, in this process.
    // Every call still verifies the full inventory, metadata and binary inputs.
    private static let verified = OSAllocatedUnfairLock(initialState: [String: Mesh.Proof]())
    private let previous = Generation.verified.withLock { $0 }
    private var accepted = [String: Mesh.Proof]()
    private var files = [String: (URL, Int)]()
    private var folders = Set<String>()
    private var checkedProps = Set<String>()
    private let decoder = JSONDecoder()
    private var scratch = Data()

    init(_ root: URL) throws {
      let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
      guard root.isFileURL else { throw Invalid(".", "expected file URL") }
      let properties = Set(keys)
      let info = try root.resourceValues(forKeys: properties)
      guard info.isDirectory == true, info.isSymbolicLink == false else { throw Invalid(".", "directory") }
      var failure: Error?
      guard let entries = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
        errorHandler: { _, error in failure = error; return false })
      else { throw Invalid(".", "cannot enumerate") }
      var total = 0, json = 0
      for case let url as URL in entries {
        try Task.checkCancellation()
        // /var and /private/var can refer to the same sandbox. The enumerator
        // can return canonicalized URLs even for a non-canonical root.
        let parts = url.pathComponents.suffix(entries.level)
        let path = parts.joined(separator: "/")
        let v = try url.resourceValues(forKeys: properties)
        guard (1...3).contains(parts.count), path.utf8.count <= 128, path.utf8.allSatisfy({ $0 < 128 }),
          v.isSymbolicLink == false, files.count + folders.count < 16384
        else { throw Invalid(path, "entry") }
        if v.isDirectory == true {
          guard parts.count < 3, folders.insert(path).inserted else { throw Invalid(path, "folder") }
        } else {
          guard v.isRegularFile == true, let size = v.fileSize, (1...256*mib).contains(size),
            files.updateValue((url, size), forKey: path) == nil else { throw Invalid(path, "file") }
          total += size
          if url.pathExtension == "json" { json += size }
          guard total <= 8192*mib, json <= 48*mib else { throw Invalid(path, "generation budget") }
        }
      }
      if let failure { throw failure }
      for path in files.keys {
        var part = ""
        for name in path.split(separator: "/").dropLast() {
          part = part.isEmpty ? String(name) : part + "/" + name
          folders.remove(part)
        }
      }
      if let extra = folders.first { throw Invalid(extra, "empty directory") }
    }

    private func file(_ path: String, limit: Int) throws -> Data {
      try Task.checkCancellation()
      guard let (url, size) = files.removeValue(forKey: path), size <= limit else {
        throw Invalid(path, "missing or incorrect length")
      }
      let bytes = try Data(contentsOf: url, options: .alwaysMapped)
      guard bytes.count == size else { throw Invalid(path, "changed length") }
      return bytes
    }

    private func data(_ path: String, limit: Int, exact: Int? = nil, mesh: Data? = nil) throws
      -> Data
    {
      var bytes = try mesh ?? file(path, limit: limit)
      if path.hasSuffix(".bin"), let compact = try CompactAsset(bytes, limit: min(limit, 256 * mib))
      {
        guard mesh != nil, compact.count == exact else {
          throw Invalid(path, "invalid compact mesh")
        }
        // Each mesh is consumed synchronously. Reuse the largest allocation
        // and expose exactly the decoded range to every check and digest.
        if scratch.count < compact.count { scratch = Data(count: compact.count) }
        try scratch.withUnsafeMutableBytes { (memory: UnsafeMutableRawBufferPointer) in
          try compact.write(into: UnsafeMutableRawBufferPointer(rebasing: memory[..<compact.count]))
        }
        bytes = scratch.prefix(compact.count)
      }
      guard exact == nil || bytes.count == exact else { throw Invalid(path, "incorrect length") }
      // Packs.data interprets this signature even in an otherwise raw mesh.
      // Never let an unvalidated LRPK header select an allocation or decoder.
      if path.hasSuffix(".bin"), bytes.starts(with: [76, 82, 80, 75]) {
        throw Invalid(path, "expected raw native data")
      }
      return bytes
    }

    private func read<T: Decodable>(_ path: String, limit: Int = 65536) throws -> T {
      let bytes = try data(path, limit: limit)
      do { return try decoder.decode(T.self, from: bytes) }
      catch { throw Invalid(path, "metadata") }
    }

    private func image(_ path: String) throws -> Size {
      try data(path, limit: 24*mib).withUnsafeBytes { try png($0, path) }
    }

    private func portrait(_ path: String) throws {
      let size = try image(path)
      guard size.w == size.h, size.w <= 1024 else { throw Invalid(path, "portrait size") }
    }

    func check() throws {
      // Validate required companions first. Extra maps and actors are discovered
      // by their canonical metadata paths, never by accepting arbitrary siblings.
      let sun = (384 * 384 + 100 * 100 * 34) * 4
      _ = try data("sun.bin", limit: sun, exact: sun)
      _ = try data("rescue/meadow.bin", limit: mib, exact: 80 * 80 * 16 * 4)
      for id in rescueIDs { try portrait("rescue/face\(id).png") }
      let town = try scene("", limit: 256, actors: Set(0...8).union([255]))
      _ = try scene("rescue/", limit: 128, actors: rescueIDs.union([0, 400, 401, 402, 403, 410]))
      let opening = try data(OpeningArt.file, limit: OpeningArt.byteLimit)
      do { _ = try OpeningArt.decode(opening) } catch {
        throw Invalid(OpeningArt.file, "invalid illustration")
      }
      for plate in PrintedArt.Plate.allCases {
        let bytes = try data(plate.path, limit: 12 * mib)
        let size = try bytes.withUnsafeBytes { try png($0, plate.path) }
        guard size.w == plate.side, size.h == plate.side, bytes[25] == 6, plate.hasInk(bytes)
        else {
          throw Invalid(plate.path, "expected a transparent \(plate.side)-pixel illustration")
        }
      }
      try actors()
      try dex()
      try moves()
      if files[Markings.file] != nil {
        do { _ = try Markings.decode(data(Markings.file, limit: Markings.byteLimit)) } catch {
          throw Invalid(Markings.file, "invalid surface artwork")
        }
      }
      if files[ChartArt.file] != nil {
        _ = try ChartArt.decode(data(ChartArt.file, limit: ChartArt.byteLimit))
      }
      if files["shelf/island.bin"] != nil {
        try data("shelf/island.bin", limit: 64*mib).withUnsafeBytes { try shelf($0) }
      }
      let maps = try regions()
      try grove(town.chunks.count, maps)
      if let extra = files.keys.first { throw Invalid(extra, "unexpected file") }
      Generation.verified.withLock { [accepted] in $0 = accepted }
    }

    private func actors() throws {
      for name in ["stone", "strand", "balance", "canopy", "cavern", "crown", "dojo", "ice",
                   "league", "onsen", "orbit", "quay", "rocket", "turbine"] {
        let dir = name + "Arena/"
        if ["stone", "strand", "balance"].contains(name) || files[dir + "scene.json"] != nil {
          let arena = try scene(dir, limit: 48, actors: [0])
          if name == "strand", arena.textures < 2 { throw Invalid(dir, "missing sea texture") }
        }
      }
      let branches: [[Float]] = try read("props/branches.json", limit: 8192)
      guard branches.count == 15, branches.allSatisfy({ vector($0, 4) }) else {
        throw Invalid("props/branches.json", "attachment points")
      }
      let props = ["boulder", "item", "lab-ball", "lab-cartons", "lab-table", "sapling", "smash"]
        + (0...5).map { "plot-\($0)" } + (1...4).map { "plot-\($0)-wet" }
        + (1...43).map { "fruit-\($0)" }
      let extras = ["dynamo-key", "launch", "gondola", "gondola-door", "liner", "fossil", "puzzle"] + (0...3).map { "league-door-\($0)" }
      for name in props + extras.filter({ files["props/\($0)/scene.json"] != nil }) {
        _ = try scene("props/\(name)/", limit: 8, actors: [450])
        checkedProps.insert(name)
      }
      for id in 0..<240 {
        let dir = "humans/\(id)/"
        if [0, 6, 89, 135].contains(id) || files[dir + "scene.json"] != nil {
          let model = try scene(dir, limit: 32, actors: nil)
          guard model.graphics == id, let actor = model.chunks.first?.actor,
            actor == 1 || actor == 400 + id, model.chunks.allSatisfy({ $0.actor == actor })
          else { throw Invalid(dir, "human identity") }
        }
      }
      // Legacy packs carry one pitcher in rescue. A player-specific
      // replacement must own both the throw poses and their palm sockets.
      for id in [0, 89] {
        let dir = "humans/\(id)Pitch/"
        if files[dir + "scene.json"] != nil {
          _ = try scene(dir, limit: 32, actors: [410], pitcher: id)
        }
      }
      let pitch = "humans/wallyPitch/"
      let model = try scene(pitch, limit: 32, actors: [8135])
      struct Track: Decodable { let frames, run: [Float], grip: [[Float]] }
      let keys: Track = try read(pitch + "grip.json", limit: 8192)
      guard model.graphics == nil || model.graphics == 135,
        keys.frames.count == 13, keys.run.count == 13, keys.grip.count == 13,
        keys.frames[1] == -25, keys.frames[7] == 3, keys.frames.allSatisfy(bounded),
        zip(keys.frames, keys.frames.dropFirst()).allSatisfy(<),
        keys.run.allSatisfy(bounded), keys.grip.allSatisfy({ vector($0) })
      else { throw Invalid(pitch, "throw track") }
    }

    private func scene(_ dir: String, limit: Int, actors: Set<Int>?, pack: Pack? = nil,
                       atlases: [Atlas]? = nil, pitcher: Int? = nil) throws -> Scene {
      let path = dir + "scene.json"
      let s: Scene = try read(path, limit: dir.isEmpty ? 512*1024 : 65536)
      guard (1...limit*mib).contains(s.bytes), (1...64).contains(s.textures),
        (1...(dir.isEmpty ? 4096 : 256)).contains(s.chunks.count),
        actors == nil || actors == Set(s.chunks.map(\.actor))
      else { throw Invalid(path, "scene dimensions or actors") }

      var rigSizes = [Int: Int]()
      if let pack {
        guard let rigs = s.rigs, s.grip == nil, let atlases, s.textures == atlases.count + 1,
          rigs.count == ((1...64).contains(pack.joints) ? 1 : 0)
        else { throw Invalid(path, "dex layout") }
        if pack.joints > 0 {
          if pack.joints <= 64 {
            try joints(rigs[String(pack.actor)], count: pack.joints, species: pack.species, path: path)
          }
          rigSizes[pack.actor] = pack.joints
        }
      } else if let pitcher {
        guard s.graphics == pitcher, s.rigs == nil, let grip = s.grip,
          grip.count == 13, grip.allSatisfy({ vector($0) })
        else { throw Invalid(path, "player throw track") }
      } else if dir == "rescue/" {
        guard let grip = s.grip, grip.count == 13, grip.allSatisfy({ vector($0) }),
          let rigs = s.rigs, rigs.count == rescueIDs.count else { throw Invalid(path, "rescue rig") }
        for id in rescueIDs {
          let rig = rigs[String(id)]
          try joints(rig, count: rig?.count ?? 0, species: id, path: path)
          rigSizes[id] = rig?.count
        }
      } else if s.rigs != nil || s.grip != nil { throw Invalid(path, "unexpected rig") }

      var pixels = 0
      for slot in 1..<s.textures {
        let file = "t\(slot).png"
        let size = try image(dir + file)
        pixels += size.w * size.h
        guard pixels <= (dir.isEmpty ? 32 : 24)*mib else { throw Invalid(path, "texture budget") }
        if let a = atlases?[slot - 1] {
          guard a.file == file, a.width == size.w, a.height == size.h, (0...4095).contains(a.source),
            a.materials.count <= 256 else { throw Invalid(dir + file, "atlas") }
        }
      }
      var mesh = Mesh(bytes: s.bytes)
      var skinned = Set<Int>(), unique = Set<Int>()
      for c in s.chunks {
        guard (0...65535).contains(c.actor), vector([c.left, c.right, c.near, c.far, c.top], 5),
          c.left <= c.right, c.near <= c.far,
          c.validPoses(dir, isModel: pack != nil)
        else { throw Invalid(path, "chunk bounds or poses") }
        // Evolution copies each part individually. For rigged actors and
        // dex models, each part owns exactly one pose followed by indices.
        if pack != nil || rigSizes[c.actor] != nil {
          guard c.vertex >= 0, c.start > c.vertex, c.start <= s.bytes,
            c.stride == c.start - c.vertex, unique.insert(c.vertex).inserted,
            (dir != "rescue/" && pack?.nativeRig != true) || c.skin != nil else { throw Invalid(path, "model part") }
        }
        if c.skin != nil { skinned.insert(c.actor) }
        try mesh.add(c.vertex, c.start, c.count, stride: c.stride, poses: c.poses,
                     skin: c.skin, joints: rigSizes[c.actor], path: path)
      }
      guard skinned == Set(rigSizes.keys) else { throw Invalid(path, "missing skin") }
      try checkMesh(mesh, dir + "scene.bin", geometry: pack?.geometry)
      return s
    }

    private func checkMesh(_ mesh: Mesh, _ path: String, geometry: String? = nil) throws {
      var source = try file(path, limit: mesh.bytes)
      if source.count < mesh.bytes, source.count <= 32 * mib {
        // A mapped file can change. Hash and decode the same owned snapshot.
        source = source.withUnsafeBytes { Data($0) }
        let proof = mesh.proof(source, geometry: geometry)
        accepted[path] = proof
        if previous[path] == proof { return }
      }
      let bytes = try data(path, limit: mesh.bytes, exact: mesh.bytes, mesh: source)
      try bytes.withUnsafeBytes { try mesh.check($0, path) }
      // The renderer shares geometry by this identity across requested costumes.
      if let geometry, SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() != geometry {
        throw Invalid(path, "geometry digest")
      }
    }

    private func dex() throws {
      let path = "dex/manifest.json"
      let index: Index = try read(path, limit: mib)
      guard index.version == 1, index.unownForms == "abcdefghijklmnopqrstuvwxyz!?",
        index.nationalToInternal.count == 387, index.nationalToInternal[0] == nil,
        index.internalToNational.count == 440, index.packs.count <= 1024,
        rescueIDs.allSatisfy({ index.packs[String($0)] != nil })
      else { throw Invalid(path, "catalog") }
      for (id, n) in index.internalToNational.enumerated() {
        switch id {
        case 0, 252...276, 412: if n != nil { throw Invalid(path, "reserved species") }
        case 413...439: if n != 201 { throw Invalid(path, "form mapping") }
        default:
          guard let n, (1...386).contains(n), index.nationalToInternal[n] == id,
            id > 251 || id == n else { throw Invalid(path, "species mapping") }
        }
      }
      // When a personal model replaces a standard appearance, remaining
      // public variants keep their own original, fully checked bind mesh.
      // The template is never selectable and cannot replace an active key.
      let inherited = Set(index.packs.values.compactMap { p -> String? in
        let root = String(p.species)
        guard p.nativeRig, p.key != root, index.packs[root]?.nativeRig == false else { return nil }
        return root
      })
      let templates = index.templates ?? [:]
      guard Set(templates.keys) == inherited else { throw Invalid(path, "variant templates") }
      func checkPack(_ key: String, _ entry: Pack, _ dir: String) throws {
        var p = entry
        guard (1...386).contains(p.national), index.nationalToInternal[p.national] == p.species,
          key == p.key, p.validIdentity(in: index), let b = p.bounds, b.count == 2, b.allSatisfy({ vector($0) }),
          zip(b[0], b[1]).allSatisfy(<=), b[1][1] > 0
        else { throw Invalid(path, "pack identity or bounds for " + String(key.prefix(48))) }
        p.bounds = nil
        try costume(dir, expected: p)
        try portrait(dir + "face.png")
      }
      for (key, p) in templates.sorted(by: { $0.key < $1.key }) {
        guard key == String(p.species), p.nativeRig else { throw Invalid(path, "variant base") }
        try checkPack(key, p, "dex/\(key)-template/")
      }
      for (key, p) in index.packs.sorted(by: { $0.key < $1.key }) {
        try checkPack(key, p, "dex/\(key)/")
      }
      for (i, form) in ["sun", "rain", "hail"].enumerated() {
        let dir = "forecast/\(form)/"
        guard files[dir + "manifest.json"] != nil else { continue }
        let bytes = try data(dir + "manifest.json", limit: 65536)
        let p = try decoder.decode(Pack.self, from: bytes)
        guard let base = index.packs["385"], !base.nativeRig, p.key == "385-" + form, p.form == form,
          p.species == 385, p.national == 351, p.actor == 385, !p.shiny,
          p.source == base.source + "+BPEE/\(i + 1)", p.joints == base.joints,
          p.baseGeometry == base.geometry, p.geometry != base.geometry, p.bounds == nil
        else { throw Invalid(dir, "forecast base") }
        try costume(dir, expected: p, bytes: bytes)
      }
    }

    private func costume(_ dir: String, expected: Pack, bytes supplied: Data? = nil) throws {
      let path = dir + "manifest.json"
      let bytes = try supplied ?? data(path, limit: 65536)
      let p = try decoder.decode(Pack.self, from: bytes)
      let detail = try decoder.decode(Detail.self, from: bytes)
      guard p == expected, (1...4096).contains(p.heightDm), (0...256).contains(p.joints),
        p.geometry.utf8.count == 64, p.geometry.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
      else { throw Invalid(path, "pack detail") }
      // The exporter retains oversized rigs in the manifest only. Their
      // meshes still carry skin bytes, but are rendered in the bind pose.
      if p.joints > 64 {
        try joints(detail.bufferRig, count: p.joints, species: nil, path: path)
      } else if detail.bufferRig != nil { throw Invalid(path, "unexpected buffer rig") }
      _ = try scene(dir, limit: 8, actors: [p.actor], pack: p, atlases: detail.atlases)
    }

    private func regions() throws -> [String: [Int]] {
      var maps = [String: [Int]]()
      var far = Set<String>()
      var base = Set<String>()
      for path in files.keys.sorted() where path.hasSuffix(".json") &&
        (path.hasPrefix("regions/") || path.hasPrefix("far/")) {
        let r: Region = try read(path, limit: mib)
        let key = "\(r.id & 255).\(r.id >> 8)"
        let light = path.hasPrefix("far/")
        let ground = path.hasPrefix("far/base/")
        let stem = (ground ? "far/base/" : light ? "far/" : "regions/") + key
        guard path == stem + ".json", (0..<(1 << 20)).contains(r.id),
          (r.light ?? false) == light, r.ground != true, !r.name.isEmpty, r.name.utf8.count <= 256,
          (1...1024).contains(r.width), (1...1024).contains(r.height),
          (r.width + 15) * (r.height + 14) <= 10240,
          (1...128*mib).contains(r.bytes), (1...8192).contains(r.chunks.count),
          r.at.map({ vector($0, 2) }) ?? true, r.buildings.count <= 1024,
          r.buildings.allSatisfy({ vector($0, 2) }), r.links.count <= 32,
          r.links.allSatisfy({ (0..<(1 << 20)).contains($0.id) && bounded($0.x) && bounded($0.z) }),
          Set(r.links.map(\.id)).count == r.links.count, light || r.graphics != nil,
          r.actors.allSatisfy({ event($0.key) && (0...65535).contains($0.value) }),
          (r.graphics ?? [:]).allSatisfy({ event($0.key) && (0...255).contains($0.value) }),
          r.berths == nil || r.fieldModels == true,
          (r.berths ?? [:]).allSatisfy({ event($0.key) && ($0.value == -1 || $0.value == 1)
            && r.graphics?[$0.key] == 140 && r.actors[$0.key] == 0 }),
          r.fieldModels != true || (r.graphics ?? [:]).allSatisfy({ id, graphic in
            guard r.actors[id] == 0 else { return true }
            switch graphic {
            case 140: return r.berths?[id] != nil && checkedProps.contains("liner")
            case 199: return checkedProps.contains("fossil")
            case 233: return checkedProps.contains("puzzle")
            default: return true
            }
          }),
          (r.propIDs ?? []).allSatisfy({ (1...64).contains($0) }),
          Set(r.propIDs ?? []).count == (r.propIDs?.count ?? 0)
        else { throw Invalid(path, "region metadata") }
        if let h = r.relief {
          guard (1...32).contains(h.rate), h.tiles.count <= r.width * r.height,
            Set(h.tiles).count == h.tiles.count, h.tiles.allSatisfy({ (0..<r.width*r.height).contains($0) }),
            h.heights.count == h.tiles.count * (h.rate + 1) * (h.rate + 1)
          else { throw Invalid(path, "ledge relief") }
        }
        if let c = r.circuit {
          guard r.id == 10, r.width == 10, r.height == 21, c.valid else { throw Invalid(path, "circuit") }
        }
        var mesh = Mesh(bytes: r.bytes, indexBudget: 128*mib)
        for c in r.chunks {
          guard vector([c.x, c.z, c.top, c.radius, c.yaw, c.scale, c.y ?? 0], 7),
            c.radius > 0, c.scale > 0, c.scale <= 128,
            c.vertex >= 0, c.start > c.vertex, c.start <= r.bytes else { throw Invalid(path, "map instance") }
          try mesh.add(c.vertex, c.start, c.count, stride: c.start - c.vertex, poses: 1,
                       skin: nil, joints: nil, path: path)
        }
        try checkMesh(mesh, stem + ".bin")
        if ground {
          base.insert(key)
        } else if light {
          far.insert(key)
        } else {
          maps[key] = r.chunks.map(\.material)
        }
      }
      guard maps["0.16"] != nil, maps["0.10"] != nil, maps["11.3"] != nil,
        !far.isEmpty, far.isSubset(of: base) else { throw Invalid("regions", "incomplete route or horizon") }
      return maps
    }

    private func event(_ key: String) -> Bool {
      guard let id = Int(key) else { return false }
      return (1...64).contains(id) && key == String(id)
    }

    private func moves() throws {
      for (name, layers) in [
        "above": 64, "column": 64, "lick": 24, "puff": 25, "cracks": 1, "stone": 1,
      ] {
        let path = "moves/blast/\(name).bin"
        try data(path, limit: 32*mib + 32).withUnsafeBytes { b in
          guard b.count > 32 else { throw Invalid(path, "texture header") }
          let w = word(b, 0), h = word(b, 4), small = word(b, 12), planar = word(b, 16)
          guard (1...2048).contains(w), (1...2048).contains(h), word(b, 8) == layers,
            small + planar <= 1 else { throw Invalid(path, "texture array") }
          let size = small == 1 ? ((w + 5) / 6) * ((h + 5) / 6) * 16 : w * h * 4
          guard b.count == 32 + size * layers else { throw Invalid(path, "layer size") }
        }
      }
      for path in ["moves/blast/plates.bin", "moves/outrage/dragon.bin"] {
        try data(path, limit: 8*mib).withUnsafeBytes { b in
          guard b.count > 16 else { throw Invalid(path, "header") }
          let a = word(b, 0), n = word(b, 4)
          guard a > 0, n > 0 else { throw Invalid(path, "empty geometry") }
          let dragon = path.hasSuffix("dragon.bin")
          let floatEnd = dragon ? 16 + a * 48 : b.count
          guard floatEnd <= b.count, floatEnd % 4 == 0 else { throw Invalid(path, "vertex length") }
          for offset in stride(from: 16, to: floatEnd, by: 4) {
            guard bounded(Float(bitPattern: UInt32(word(b, offset)))) else { throw Invalid(path, "vertex") }
          }
          if dragon {
            let start = 16 + a * 48
            guard n % 3 == 0, start + n * 4 == b.count, indices(b, start, n, a)
            else { throw Invalid(path, "dragon geometry") }
          } else {
            guard a % 3 == 0, 16 + (a + n) * 32 == b.count else { throw Invalid(path, "plate sizes") }
            for i in n..<(n + a) {
              let cell = Float(bitPattern: UInt32(word(b, 16 + i * 32 + 24)))
              guard cell >= 0, cell < Float(n), cell.rounded() == cell else { throw Invalid(path, "plate cell") }
            }
          }
        }
      }
    }

    private func grove(_ town: Int, _ maps: [String: [Int]]) throws {
      let keys: [String] = try read("grove/maps.json", limit: 8192)
      guard Set(keys).count == keys.count, Set(["town", "0.16", "0.10"]).isSubset(of: keys)
      else { throw Invalid("grove/maps.json", "map keys") }
      let kinds = try packet("plants", chunks: nil, kinds: 0)
      for key in keys {
        let materials = key == "town" ? nil : maps[key]
        guard let count = key == "town" ? town : materials?.count else {
          throw Invalid("grove", "unknown map")
        }
        _ = try packet(key, chunks: count, kinds: kinds, materials: materials)
      }
    }

    private func packet(
      _ key: String, chunks: Int?, kinds: Int, materials: [Int]? = nil
    ) throws -> Int {
      let path = "grove/\(key).bin"
      let bytes = try data(path, limit: 16*mib)
      guard bytes.count > 16, bytes.suffix(4).elementsEqual("bvx$".utf8), let n = bytes.withUnsafeBytes({
        Int(exactly: UInt64(littleEndian: $0.loadUnaligned(as: UInt64.self)))
      }), (1...mib).contains(n), n < bytes.count - 8 else { throw Invalid(path, "packet header") }
      let h = try decoder.decode(Grove.self, from: bytes[8..<8+n])
      guard (1...16*mib).contains(h.bytes) else { throw Invalid(path, "packet size") }
      var spans = [Range<Int>]()
      var orders = [(Int, Int, Int)]()
      @discardableResult
      func span(_ name: String, _ stride: Int, _ count: Int? = nil, vertices: Int? = nil) throws -> Int {
        guard let v = h.table[name], v.count == 2, (0...h.bytes).contains(v[0]), v[0] % 4 == 0,
          (0...((h.bytes - v[0]) / stride)).contains(v[1]), count == nil || count == v[1]
        else { throw Invalid(path, "table entry \(name)") }
        spans.append(v[0]..<(v[0] + stride*v[1]))
        if let vertices { orders.append((v[0], v[1], vertices)) }
        return v[1]
      }
      if let chunks {
        guard let w = h.w, let t = h.h, (1...4096).contains(w), (1...4096).contains(t),
          let x = h.x0, let z = h.z0, bounded(x), bounded(z),
          let cells = h.cells, let trees = h.place, trees.count <= 65536,
          let ground = h.ground, let gone = h.gone, let leafy = h.leafy,
          (ground + gone + leafy + (h.stones ?? [])).allSatisfy({ (0..<chunks).contains($0) })
        else { throw Invalid(path, "map packet") }
        // Scenery edits can move chunks without invalidating their indices.
        // Grove replaces trees and grass and paints every field surface.
        if let materials {
          let removed = Set(gone)
          guard ground == materials.indices.filter({ materials[$0] == 1 }),
            removed.count == gone.count,
            gone.allSatisfy({ [2, 5, 6].contains(materials[$0]) }),
            materials.indices.allSatisfy({
              ![2, 5].contains(materials[$0]) || removed.contains($0)
            })
          else { throw Invalid(path, "stale vegetation references") }
        }
        try span("land", 2, 2*w*t)
        try span("push", 2, 28*trees.count)
        for i in 0..<3 { try span("field\(i)", 1, 4*w*t) }
        let tufts = try span("tufts", 24)
        for row in cells {
          guard vector(row, 7), let kind = Int(exactly: row[0]), (0..<4).contains(kind),
            let first = Int(exactly: row[3]), let count = Int(exactly: row[4]),
            first >= 0, count > 0, first + count <= tufts else { throw Invalid(path, "tuft range") }
        }
        for row in trees {
          guard vector(row, 7), let kind = Int(exactly: row[0]), (0..<kinds).contains(kind),
            let color = Int(exactly: row[1]), (0..<5).contains(color), row[5] > 0
          else { throw Invalid(path, "tree") }
        }
      } else {
        guard let blades = h.blades, (7...9362).contains(blades), let plants = h.kinds,
          (1...32).contains(plants.count) else { throw Invalid(path, "plants") }
        for i in 0..<4 { try span("tv\(i)", 48, blades*7) }
        for (i, count) in [5, 3, 1].enumerated() {
          try span("ti\(i)", 2, blades*count*3, vertices: blades*7)
        }
        for (i, p) in plants.enumerated() {
          guard (0...65535).contains(p.base), (1...9362).contains(p.strokes),
            p.solid.count == 3, p.solid.allSatisfy({ (0...2_000_000).contains($0) && $0 % 3 == 0 }),
            p.clusters.count <= 7, p.clusters.allSatisfy({ vector($0, 4) }),
            p.base + p.strokes*7 <= 65536 else { throw Invalid(path, "plant geometry") }
          let vertices = p.base + p.strokes*7
          try span("lv\(i)", 16, vertices)
          for (level, count) in [5, 4, 2].enumerated() {
            try span("li\(i)" + ["a", "b", "c"][level], 2,
                     p.solid[level] + p.strokes*count*3, vertices: vertices)
          }
        }
      }
      var end = 0
      for s in spans.sorted(by: { $0.lowerBound < $1.lowerBound }) {
        guard s.lowerBound >= end else { throw Invalid(path, "overlapping tables") }
        end = s.upperBound
      }
      guard spans.count == h.table.count else { throw Invalid(path, "unexpected table") }
      #if canImport(Compression)
      // One extra destination byte detects oversized output. The header
      // and all table ranges have already passed the limits above.
      var decoded = Data(count: h.bytes + 1)
      let size = bytes.withUnsafeBytes { src in
        decoded.withUnsafeMutableBytes { dst -> Int in
          guard let from = src.bindMemory(to: UInt8.self).baseAddress,
            let to = dst.bindMemory(to: UInt8.self).baseAddress else { return 0 }
          return compression_decode_buffer(to, dst.count, from + 8 + n, src.count - 8 - n,
                                           nil, COMPRESSION_LZFSE)
        }
      }
      guard size == h.bytes else { throw Invalid(path, "LZFSE length") }
      try decoded.withUnsafeBytes { b in
        for (offset, count, vertices) in orders {
          for i in 0..<count {
            let v = b.loadUnaligned(fromByteOffset: offset + i*2, as: UInt16.self)
            guard UInt16(littleEndian: v) < vertices else { throw Invalid(path, "plant index") }
          }
        }
      }
      return h.kinds?.count ?? 0
      #else
      throw Invalid(path, "LZFSE unavailable")
      #endif
    }
  }

  private struct Grove: Decodable {
    struct Kind: Decodable { let base, strokes: Int, solid: [Int], clusters: [[Float]] }
    let bytes: Int, table: [String: [Int]]
    let kinds: [Kind]?, blades, w, h: Int?, x0, z0: Float?
    let ground, gone, leafy, stones: [Int]?, soil: Bool?, cells, place: [[Float]]?
  }
  private struct Region: Decodable {
    struct Link: Decodable { let id: Int, x, z: Float }
    struct Relief: Decodable { let rate: Int, tiles: [Int], heights: Data }
    struct Instance: Decodable {
      let vertex, start, count, material: Int
      let x, z, radius, top, yaw, scale: Float, y: Float?
    }
    let id, width, height, bytes: Int, name: String, indoor: Bool, light, ground: Bool?
    let fieldModels: Bool?
    let berths: [String: Int]?
    let actors: [String: Int], graphics: [String: Int]?, propIDs: [Int]?
    let links: [Link], buildings: [[Float]], at: [Float]?, chunks: [Instance]
    let relief: Relief?, circuit: Circuit?
  }
  private struct Circuit: Decodable {
    struct Socket: Decodable { let x, y, z: Float }
    struct Beam: Decodable { let x, z: Int, from, to: Socket, bank: String, on: UInt16 }
    struct Button: Decodable { let x, z: Int, y: Float, pressed: UInt16 }
    let beams: [Beam], switches: [Button]
    var valid: Bool {
      func tile(_ x: Int, _ z: Int) -> Bool { (0..<10).contains(x) && (0..<21).contains(z) }
      return beams.count <= 64 && switches.count <= 64 &&
        switches.allSatisfy { tile($0.x, $0.z) && bounded($0.y) && $0.pressed <= 1023 } &&
        beams.allSatisfy { b in
          tile(b.x, b.z) && b.on <= 1023 && [b.from, b.to].allSatisfy { vector([$0.x, $0.y, $0.z]) }
        }
    }
  }
  private struct Scene: Decodable {
    struct Chunk: Decodable {
      let vertex, start, count, stride, poses, actor: Int, skin: Int?
      let left, right, near, far, top: Float

      func validPoses(_ dir: String, isModel: Bool) -> Bool {
        // Both throw tracks address adjacent keys, including the last pair.
        if actor == 410 || actor == 8135 { return poses == 13 }
        if isModel || actor == 0 || actor == 450 || dir == "rescue/" { return poses == 1 }
        return !dir.hasPrefix("humans/") || poses == 13 || poses == 19
      }
    }
    let chunks: [Chunk], textures, bytes: Int, graphics: Int?
    let rigs: [String: [Joint]]?, grip: [[Float]]?
  }
  private struct Joint: Decodable { let name: String, parent: Int, pivot: [Float] }

  // These animators subscript a parent palette directly. Other exports can
  // have multiple independent roots, including the separate hips in rescue.
  static let singleRoot: Set<Int> = [
    32, 37, 41, 63, 66, 72, 73, 74, 76, 85, 97, 111, 120, 121, 195, 203, 217, 218, 227, 234, 240, 278, 279, 281,
    286, 287, 289, 290, 295, 305, 308, 309, 310, 314, 315, 316, 317, 318, 320, 322,
    329, 331, 332, 335, 336, 337, 338, 339, 340, 342, 343, 352, 355, 356, 358, 359, 363, 364, 365, 366,
    368, 369, 371, 372, 376, 380, 383, 384, 385, 397, 404, 408, 409
  ]
  static func requiresSingleRoot(_ species: Int, count: Int) -> Bool {
    singleRoot.contains(species) || species == 410 && count == 38
      || (species == 280 || species == 283) && count == 31
  }

  private static func joints(_ rig: [Joint]?, count: Int, species: Int?, path: String) throws {
    guard let rig, rig.count == count, (1...(species == nil ? 256 : 64)).contains(count)
    else { throw Invalid(path, "joint count") }
    var names = Set<String>()
    for (i, j) in rig.enumerated() {
      guard !j.name.isEmpty, j.name.utf8.count <= 128, names.insert(j.name).inserted,
        vector(j.pivot), j.parent >= -1, j.parent < i else { throw Invalid(path, "joint") }
      // The 26-joint Wurmple animation indexes an eight-ring array
      // directly with the foot parent, independently of the full palette.
      if species == 290 && count == 26 && i >= 16 && !(0..<8).contains(j.parent) {
        throw Invalid(path, "foot ring")
      }
      if let species, j.parent == -1 {
        if i > 0 && requiresSingleRoot(species, count: count) {
          throw Invalid(path, "missing parent")
        }
        if species == 320 && ["Head", "LArm", "RArm", "LFoot", "RFoot"].contains(j.name) {
          throw Invalid(path, "unparented limb")
        }
      }
    }
  }

  private struct Index: Decodable {
    let version: Int, unownForms: String, nationalToInternal, internalToNational: [Int?]
    let packs: [String: Pack]
    let templates: [String: Pack]?
  }
  private struct Detail: Decodable { let atlases: [Atlas], bufferRig: [Joint]? }
  private struct Atlas: Decodable {
    let file: String, width, height, source: Int, materials: [String], name: String?
  }
  private struct Pack: Decodable, Equatable {
    let key, form, source, geometry: String, baseGeometry: String?
    let species, national, actor, heightDm, joints: Int, shiny: Bool
    var bounds: [[Float]]?
    var nativeRig: Bool { source == "appearance-v4/\(species)" }
    func validIdentity(in index: Index) -> Bool {
      guard actor == ((277..<400).contains(species) ? species : 256) else { return false }
      let root = String(species)
      let standard = national == 386 ? "speed" : "normal"
      // The first full v4 roster predates form routing. Only its single
      // unmodified 410 packet calls the default stance "normal".
      if nativeRig, species == 410, national == 386, key == root, form == "normal" {
        return !shiny && baseGeometry == nil && (6...64).contains(joints)
          && !index.packs.values.contains(where: { $0.species == species && $0.key != root })
      }
      let tag = form == "!" ? "exclamation" : form == "?" ? "question" : form
      guard key == root + (form == standard ? "" : "-" + tag) + (shiny ? "-shiny" : "") else { return false }
      if nativeRig {
        guard (6...64).contains(joints) else { return false }
        if !shiny && form == standard { return baseGeometry == nil }
        if form != standard {
          switch national {
          case 201:
            guard form.utf8.count == 1, index.unownForms.contains(form) else { return false }
          case 351:
            guard ["sun", "rain", "hail"].contains(form) else { return false }
          case 386:
            guard ["normal", "attack", "defense"].contains(form) else { return false }
          default: return false
          }
        }
        guard let base = index.templates?[root] ?? index.packs[root] else { return false }
        return base.nativeRig && base.key == root && base.form == standard && !base.shiny &&
          base.species == species && base.national == national && base.actor == actor &&
          base.joints == joints && base.heightDm == heightDm && base.geometry == baseGeometry &&
          geometry != base.geometry
      }
      guard baseGeometry == nil else { return false }
      if national == 386 && form != "normal" {
        guard let i = ["normal", "attack", "defense", "speed"].firstIndex(of: form) else { return false }
        return source == (shiny ? "multiShinyForm/Deoxys_\(form.capitalized)_Form.glb" : "multiform/386-\(i).glb")
      }
      return form == (national == 201 ? (shiny ? "o" : "f") : "normal")
        && source == (shiny ? "shiny/" : "regular/") + "\(national).glb"
    }
  }


  // Tagged ranges let instances share a mesh and materials share a vertex
  // pool without permitting partial aliases, holes, or count amplification.
  private struct Mesh {
    private enum Kind: Equatable { case vertex(Int), index(Int), skin(Int) }
    private struct Span: Equatable { let length: Int, kind: Kind }
    private var spans = [Int: Span]()
    let bytes: Int
    private var indexBudget: Int
    init(bytes: Int, indexBudget: Int = 16*mib) {
      self.bytes = bytes
      self.indexBudget = indexBudget
    }

    private mutating func add(_ offset: Int, _ length: Int, _ kind: Kind, _ path: String) throws {
      let span = Span(length: length, kind: kind)
      if let prior = spans.updateValue(span, forKey: offset), prior != span {
        throw Invalid(path, "inconsistent shared range")
      }
    }
    mutating func add(_ vertex: Int, _ start: Int, _ count: Int, stride: Int, poses: Int,
                      skin: Int?, joints: Int?, path: String) throws {
      guard vertex >= 0, vertex % 4 == 0, start > vertex, start <= bytes, start % 4 == 0,
        (1...64).contains(poses), stride >= 60, stride % 20 == 0, stride <= (start - vertex) / poses,
        count > 0, count <= indexBudget, count % 3 == 0, count <= (bytes - start) / 4 else { throw Invalid(path, "draw range") }
      indexBudget -= count
      let n = stride / 20
      try add(vertex, stride * poses, .vertex(stride), path)
      try add(start, count * 4, .index(n), path)
      if let skin {
        guard let joints, poses == 1, skin >= 0, skin % 4 == 0, skin <= bytes - n * 8
        else { throw Invalid(path, "skin range") }
        try add(skin, n * 8, .skin(joints), path)
      }
    }
    struct Proof: Equatable, Sendable {
      let source, layout: SHA256.Digest
      let geometry: String?
    }

    // Every input to check() is either the compact file or this ordered
    // sequence of fixed-width records. The expected dex digest is independent.
    func proof(_ source: Data, geometry: String?) -> Proof {
      var layout = [bytes]
      layout.reserveCapacity(1 + spans.count * 4)
      for (start, span) in spans.sorted(by: { $0.key < $1.key }) {
        layout.append(start)
        layout.append(span.length)
        switch span.kind {
        case .vertex(let stride): layout.append(contentsOf: [0, stride])
        case .index(let vertices): layout.append(contentsOf: [1, vertices])
        case .skin(let joints): layout.append(contentsOf: [2, joints])
        }
      }
      return Proof(
        source: SHA256.hash(data: source),
        layout: layout.withUnsafeBytes { SHA256.hash(data: Data($0)) }, geometry: geometry)
    }

    func check(_ b: UnsafeRawBufferPointer, _ path: String) throws {
      var end = 0
      for (start, s) in spans.sorted(by: { $0.key < $1.key }) {
        guard start == end else { throw Invalid(path, "gap or overlap at \(start)") }
        end += s.length
        switch s.kind {
        case .vertex: break
        case .index(let n):
          guard indices(b, start, s.length / 4, n) else { throw Invalid(path, "triangle index at \(start)") }
        case .skin(let joints):
          for i in stride(from: start, to: end, by: 8) {
            let total = Int(b[i+4]) + Int(b[i+5]) + Int(b[i+6]) + Int(b[i+7])
            guard b[i] < joints, b[i+1] < joints, b[i+2] < joints, b[i+3] < joints,
              (254...256).contains(total) else { throw Invalid(path, "skin influence at \(i)") }
          }
        }
      }
      guard end == bytes else { throw Invalid(path, "unused tail") }
    }
  }

  private static func word(_ b: UnsafeRawBufferPointer, _ at: Int) -> Int {
    Int(UInt32(littleEndian: b.loadUnaligned(fromByteOffset: at, as: UInt32.self)))
  }
  private static func indices(_ b: UnsafeRawBufferPointer, _ at: Int, _ count: Int, _ vertices: Int) -> Bool {
    guard at >= 0, at <= b.count, count > 0, count <= (b.count - at) / 4 else { return false }
    // The largest entry must fit this draw's vertex range. Keep the same
    // unsigned comparison for unaligned tables and the final 1–3 entries.
    var first = 0
    var largest: UInt32 = 0
    #if canImport(simd) && _endian(little)
      var lanes = SIMD4<UInt32>.zero
      while first + 4 <= count {
        let group = b.loadUnaligned(fromByteOffset: at + first * 4, as: SIMD4<UInt32>.self)
        lanes = simd_max(lanes, group)
        first += 4
      }
      largest = simd_reduce_max(lanes)
    #endif
    for i in first..<count {
      let v = b.loadUnaligned(fromByteOffset: at + i * 4, as: UInt32.self)
      largest = max(largest, UInt32(littleEndian: v))
    }
    return largest < vertices
  }

  private struct Size { let w, h: Int }
  // Native RGB(A) PNGs. Check framing, dimensions and checksums without
  // allocating pixel buffers or asking ImageIO to inflate the whole dex.
  private static func png(_ b: UnsafeRawBufferPointer, _ path: String) throws -> Size {
    func u(_ at: Int) -> Int { Int(UInt32(bigEndian: b.loadUnaligned(fromByteOffset: at, as: UInt32.self))) }
    guard b.count >= 57, b.starts(with: [137,80,78,71,13,10,26,10]),
      u(8) == 13, u(12) == 0x49484452, b[24] == 8, b[25] == 2 || b[25] == 6,
      b[26] == 0, b[27] == 0, b[28] == 0,
      (1...4096).contains(u(16)), (1...4096).contains(u(20))
    else { throw Invalid(path, "PNG header") }
    var at = 8, payload = 0, chunks = 0, header = 0
    var colorSpace = false, imageData = false
    while at <= b.count - 12 {
      let n = u(at), type = u(at + 4)
      guard n <= b.count - at - 12, chunks < 8192 else { throw Invalid(path, "PNG chunk") }
      #if canImport(zlib)
      guard let base = b.bindMemory(to: UInt8.self).baseAddress,
        crc32(0, base + at + 4, UInt32(n + 4)) == u(at + 8 + n) else { throw Invalid(path, "PNG checksum") }
      #endif
      switch type {
      case 0x49484452 where at == 8: break
      case 0x73524742 where !colorSpace && !imageData && n == 1 && b[at + 8] <= 3: colorSpace = true
      case 0x49444154:
        imageData = true
        if payload < 2 {
          for i in 0..<min(n, 2 - payload) { header = header * 256 + Int(b[at + 8 + i]) }
        }
        payload += n
      case 0x49454e44 where n == 0 && payload >= 8 && at + 12 == b.count:
        guard header % 31 == 0, header >> 12 <= 7, header & 0x0f20 == 0x0800
        else { throw Invalid(path, "PNG compression header") }
        return Size(w: u(16), h: u(20))
      default: throw Invalid(path, "unexpected PNG chunk")
      }
      chunks += 1
      at += n + 12
    }
    throw Invalid(path, "incomplete PNG")
  }

  private static func shelf(_ b: UnsafeRawBufferPointer) throws {
    let bad = Invalid("shelf/island.bin", "projection archive")
    guard b.count >= 8, word(b, 0) == 0x4f4c4f48 else { throw bad }
    let count = word(b, 4)
    var end = 8 + count * 44, names = Set<String>(), textures = Set<String>()
    guard (1...256).contains(count), end <= b.count else { throw bad }
    for i in 0..<count {
      let at = 8 + 44*i
      let name = String(decoding: b[at..<at+16].prefix { $0 != 0 }, as: UTF8.self)
      let fmt = word(b, at+16), w = word(b, at+20), h = word(b, at+24)
      let layers = word(b, at+28), levels = word(b, at+32)
      let offset = word(b, at+36), length = word(b, at+40)
      guard names.insert(name).inserted, offset == (end + 15) / 16 * 16, length > 0,
        offset + length <= b.count, layers == 1 else { throw bad }
      end = offset + length
      let item = UnsafeRawBufferPointer(rebasing: b[offset..<end])
      if name == "town" || name == "feet" || name == "info" {
        guard fmt == 9, w == length, h == 1, levels == 1 else { throw bad }
        if name == "town" {
          guard length >= 12 else { throw bad }
          let nv = word(item, 0), ni = word(item, 4), runs = word(item, 8)
          let start = 12 + 16*runs + nv*24
          guard (1...2048).contains(runs), nv > 0, start + ni*4 == length,
            indices(item, start, ni, nv) else { throw bad }
          var cursor = 0
          for r in 0..<runs {
            let o = 12 + r*16, tex = word(item, o+4), n = word(item, o+12)
            guard word(item, o+8) == cursor, n > 0, n % 3 == 0 else { throw bad }
            cursor += n
            if tex > 0 { textures.insert("t\(tex)") }
          }
          guard cursor == ni else { throw bad }
        }
      } else if ["label", "label-town", "label-battle"].contains(name) {
        let size = try png(item, "shelf/" + name)
        guard fmt == 11, size.w == w, size.h == h, levels == 1 else { throw bad }
      } else {
        guard name == "light" || (name.first == "t" && Int(name.dropFirst()).map({ (1...255).contains($0) }) == true),
          [4,5,6,7,8,10].contains(fmt), (1...4096).contains(w), (1...4096).contains(h),
          (1...(Int.bitWidth - max(w,h).leadingZeroBitCount)).contains(levels) else { throw bad }
        let side = [5,8,10].contains(fmt) ? 8 : 4
        var size = 0
        for level in 0..<levels {
          let row = (max(1, w >> level) + side - 1) / side
          size += row * ((max(1, h >> level) + side - 1) / side) * 16
        }
        guard size == length else { throw bad }
      }
    }
    guard (end + 15) / 16 * 16 == b.count, b[end...].allSatisfy({ $0 == 0 }),
      names.contains("town"), textures.isSubset(of: names) else { throw bad }
  }
}
