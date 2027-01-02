"""Exercise connected region handoffs with an intentionally blocked disk worker."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[1] / "Packages/Emerald/Sources"

# A buffer owns its mapping as Metal would. No GPU or game data is needed.
BUFFERS = """
enum Storage { case storageModeShared }
final class MTLBuffer {
  let cleanup: () -> Void
  init(_ cleanup: @escaping () -> Void = {}) { self.cleanup = cleanup }
  deinit { cleanup() }
}
final class MTLDevice: Sendable {
  func makeBuffer(bytesNoCopy p: UnsafeMutableRawPointer, length: Int, options: Storage,
                  deallocator: @escaping (UnsafeMutableRawPointer, Int) -> Void) -> MTLBuffer? {
    MTLBuffer { deallocator(p, length) }
  }
  func makeBuffer(bytes: UnsafeRawPointer, length: Int, options: Storage) -> MTLBuffer? { MTLBuffer() }
}
enum Packs {
  static func buffer(_ file: URL, _ bytes: Int, _ device: MTLDevice) -> MTLBuffer? { MTLBuffer() }
}
let device = MTLDevice()
"""

PROBE = r"""
typealias V2 = SIMD2<Float>
struct Pose { var position: V2 }
struct Circuit { struct Layout: Decodable {} }
struct LedgeRelief: Decodable {}
class MappingLifetime {}
let content = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
final class GenerationValue<T> {
  let stored: T
  init(_ read: (URL) -> T) { stored = read(content) }
  func value(at: URL) -> T { stored }
}

enum Probe: Region.Unpacking {
  static let started = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
  static func kept(_ file: URL, _ bytes: Int) -> URL? { nil }
  static func pages(_ file: URL, _ bytes: Int, _ length: Int) -> UnsafeMutableRawPointer? {
    if file.lastPathComponent == "0.4.bin" {
      precondition(!Thread.isMainThread, "crossing tried to read the cold neighbor")
      started.signal()
      precondition(release.wait(timeout: .now() + 5) == .success)
    }
    return nil
  }
  static func keep(_ file: URL, _ pages: UnsafeRawPointer, _ bytes: Int) -> Bool { false }
}

// A leading stick can hit the wall six ticks before the cartridge
// finishes the last tile. Keep moving until the handoff in either direction.
for frames: Float in [8, 16] {
  for sign: Float in [-1, 1] {
    let edge: Float = sign < 0 ? 0 : 19
    var x = edge + sign * 0.19
    let step = sign / frames
    for tick in (0...6).reversed() {
      let actor = edge - Float(tick) * step
      let movement = Walk.edgeStep(step, x, actor, 20, frames, false)
      let next = x + movement
      precondition((next - x) * sign > 0 && abs(movement) <= abs(step))
      precondition((next - edge) * sign < 0.5 - FieldScale.radius)
      x = next
    }
    precondition(Walk.edgeStep(-step, x, edge, 20, frames, false) == -step)
    precondition(Walk.edgeStep(step, 10, 10, 20, frames, false) == step)
    x = edge
    for _ in 0..<8 {
      let movement = Walk.edgeStep(step, x, edge, 20, frames, true)
      precondition(movement * sign > 0)
      x += movement
    }
    precondition((x - edge) * sign < 0.5 - FieldScale.radius)
  }
}
for (key, step, edge) in [(32, V2(-0.1, 0), V2(0, 5)), (16, V2(0.1, 0), V2(19, 5)),
                          (64, V2(0, -0.1), V2(5, 0)), (128, V2(0, 0.1), V2(5, 19))] {
  var walk = Walk(walking: Int32(key), position: edge, requestedStep: step)
  var pace = V2.zero
  walk.finishExit(&pace)
  precondition(pace == step && walk.position == edge + step)
  walk.position = V2(5, 5)
  pace = .zero
  walk.finishExit(&pace)
  precondition(pace == .zero && walk.position == V2(5, 5))
}

let a: Int32 = 256, b: Int32 = 512, c: Int32 = 768, d: Int32 = 1024
let stream = RegionStream(), horizon = Horizon()
Region.packs = Probe.self
func visit(_ id: Int32, _ time: Double) {
  let before = stream.loaded
  stream.select(id, device: device)
  horizon.select(id, stream, before: before, device: device, time: time, quiet: false)
  precondition(stream.loaded.first?.map.id == id && stream.loaded.first?.offset == .zero)
}
// A side exit can also have a vertical offset. Both maps must place
// the edge at zero, even while the player is between tile centers.
let city = RegionStream.catalog[b]!, route = RegionStream.catalog[d]!
precondition(RegionStream.approach(city, at: V2(19, 13))?.distance == 0)
precondition(RegionStream.approach(city, at: V2(15, 13))?.distance == 4)
precondition(RegionStream.approach(route, at: V2(-0.75, 8))?.distance == 0)
precondition(RegionStream.approach(route, at: V2(3, 8))?.distance == 3)
visit(a, 0)
precondition(Probe.started.wait(timeout: .now() + 5) == .success)
visit(b, 1)
precondition(stream.loaded.contains { $0.map.id == c })
precondition(!stream.loaded.contains { $0.map.id == d })
precondition(horizon.parts.contains { $0.map.id == d && $0.map.light == true && $0.offset == V2(20, 5) })
// Reverse direction while the read is still blocked, then trim the cache.
visit(a, 1.1)
visit(b, 1.2)
stream.trim()
visit(b, 1.3)
Probe.release.signal()
_ = stream.drainPrefetch()
visit(b, 1.4)
precondition(stream.loaded.filter { $0.map.id == d && $0.offset == V2(20, 5) }.count == 1)
precondition(horizon.veil(d, 1.4) < 0)
visit(b, 2.2)
precondition(!horizon.parts.contains { $0.map.id == d } && horizon.veil(d, 2.2) == 0)
visit(d, 3)
precondition(stream.loaded.contains { $0.map.id == b && $0.offset == V2(-20, -5) })

let player = Pose(position: V2(10, 0)), camera = V2(10, 1)
let frame = Presentation.town(camera, [255: player, 7: player])
for shift in [V2(0, -60), V2(0, 20), V2(40, 0), V2(-20, -5)] {
  guard case let .town(point, poses)? = frame.crossing(from: a, origin: (a, shift)) else { fatalError() }
  precondition(point == camera - shift && poses[255]?.position == player.position - shift)
  precondition(poses.count == 1)
}
precondition(frame.crossing(from: a, origin: nil) == nil)
precondition(frame.crossing(from: a, origin: (b, .zero)) == nil)
"""


@unittest.skipUnless(SOURCE.exists(), "Emerald is absent from this edition")
class RegionStreamTest(unittest.TestCase):
    def test_field_models(self):
        renderer = (SOURCE / "Renderer.swift").read_text()

        def extract(first, after):
            start = renderer.index(first)
            return renderer[start:renderer.index(after, start)]

        program = """
import Foundation
final class MTLDevice {}
final class GPU { var queue: GPU { self }; let device = MTLDevice() }
final class TownAssets {
  static let started = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
  init() {}
  init(_ device: MTLDevice, root: URL, lighting: TownAssets) throws {
    precondition(!Thread.isMainThread, "NPC decompressed on the drawing thread")
    Self.started.signal()
    precondition(Self.release.wait(timeout: .now() + 5) == .success)
  }
}
final class TestRenderer {
  let gpu = GPU()
""" + extract("  private var people =", "  private func playerPitch(") + extract(
            "  private final class PreparedModel", "  // The warp target"
        ) + """
  func test() {
    let town = TownAssets(), url = URL(fileURLWithPath: "/synthetic")
    let hint = PreparedModel(url, device: gpu.device, lighting: town)
    edgePeople[url] = hint
    precondition(TownAssets.started.wait(timeout: .now() + 5) == .success)
    for _ in 0..<4 {
      precondition(person(url, town: town, streaming: true) == nil)
      precondition(edgePeople.isEmpty && pendingPeople[url] === hint)
    }
    TownAssets.release.signal()
    precondition(hint.finished.wait(timeout: .now() + 5) == .success)
    precondition(person(url, town: town, streaming: true) === hint.model && hint.model != nil)
    precondition(pendingPeople.isEmpty)
    let cold = url.appendingPathComponent("cold")
    precondition(person(cold, town: town, streaming: true) == nil)
    precondition(TownAssets.started.wait(timeout: .now() + 5) == .success)
    TownAssets.release.signal()
    precondition(pendingPeople[cold]!.finished.wait(timeout: .now() + 5) == .success)
    precondition(person(cold, town: town, streaming: true) != nil)
  }
}
TestRenderer().test()
"""
        subprocess.run(["swift", "-"], input=program, text=True, timeout=60, check=True)

    def test_required_neighbors_reserved_before_reverse(self):
        region = (SOURCE / "Region.swift").read_text()
        prelude = r"""
typealias V2 = SIMD2<Float>
struct Circuit { struct Layout: Decodable {} }
struct LedgeRelief: Decodable {}
class MappingLifetime {}
let content = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
final class GenerationValue<T> {
  let stored: T
  init(_ read: (URL) -> T) { stored = read(content) }
  func value(at: URL) -> T { stored }
}
enum Probe: Region.Unpacking {
  static func kept(_ file: URL, _ bytes: Int) -> URL? { nil }
  static func pages(_ file: URL, _ bytes: Int, _ length: Int) -> UnsafeMutableRawPointer? { nil }
  static func keep(_ file: URL, _ pages: UnsafeRawPointer, _ bytes: Int) -> Bool { false }
}
"""
        body = r"""
let h1: Int32 = 256, h2: Int32 = 512
let l1: Int32 = 768, l2: Int32 = 1024, l3: Int32 = 1280
let r1: Int32 = 1536, r2: Int32 = 1792, r3: Int32 = 2048
let stream = RegionStream()
stream.select(h1, device: device)
precondition(Set(stream.loaded.map { $0.map.id }) == Set([h1, h2, l1, l2, l3]))
// Trimming clears reverse buffers while the loaded maps remain available.
stream.trim()
_ = stream.drainPrefetch()
// Crossing between two four-way hubs retains three reverse maps for the
// U-turn. The three cold required neighbors must still be scheduled first.
stream.select(h2, device: device)
precondition(!stream.loaded.contains { $0.map.id == r1 || $0.map.id == r2 || $0.map.id == r3 })
_ = stream.drainPrefetch()
stream.select(h2, device: device)
let ids = Set(stream.loaded.map { $0.map.id })
precondition(ids.contains(h2) && ids.contains(h1))
for required in [r1, r2, r3] {
  precondition(ids.contains(required), "missing required neighbor \(required)")
}
"""
        program = region + prelude + BUFFERS + body
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "regions").mkdir()
            (root / "far").mkdir()
            links = {
                1: [(2, 0, 20), (3, 20, 0), (4, -20, 0), (5, 0, -20)],
                2: [(1, 0, -20), (6, 20, 0), (7, -20, 0), (8, 0, 20)],
                3: [(1, -20, 0)],
                4: [(1, 20, 0)],
                5: [(1, 0, 20)],
                6: [(2, -20, 0)],
                7: [(2, 20, 0)],
                8: [(2, 0, -20)],
            }
            for n, exits in links.items():
                data = dict(id=n * 256, name=str(n), width=20, height=20, bytes=32,
                            indoor=False, actors={}, buildings=[], light=False,
                            links=[dict(id=k * 256, x=x, z=z) for k, x, z in exits],
                            chunks=[dict(start=20, count=3, vertex=0, material=0, tex=0,
                                         x=0, z=0, top=1, radius=1, yaw=0, scale=1)])
                (root / "regions" / f"0.{n}.json").write_text(json.dumps(data))
                (root / "regions" / f"0.{n}.bin").write_bytes(bytes(32))
            subprocess.run(["swift", "-DREGION_STREAM_TEST", "-DEMERALD_PACKAGE", "-"],
                           cwd=tmp, input=program, text=True, timeout=60, check=True)

    def test_crossing(self):
        session = (SOURCE / "Session.swift").read_text()
        presentation = session[session.index("enum Presentation {"):session.index("protocol GameProfile")]
        profile = (SOURCE / "EmeraldProfile.swift").read_text()
        exit_step = profile[profile.index("  mutating func finishExit"):profile.index("  mutating func command(_ a:")]
        scale = profile[profile.index("private enum FieldScale"):profile.index("struct Pose {")]
        edge_step = profile[profile.index("  static func edgeStep"):profile.index("  mutating func stride(_ d:")]
        walk = scale + """
struct Walk {
  let width = 20, height = 20, walking: Int32
  var position: V2, requestedStep: V2
""" + edge_step + exit_step + "}\n"
        sources = "".join((SOURCE / name).read_text() for name in ("Region.swift", "Horizon.swift"))
        program = sources.replace("import Metal\n", "") + presentation + walk + BUFFERS + PROBE
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for folder in ("regions", "far"):
                (root / folder).mkdir()
                for n, exits in {
                    1: [(2, 0, -20)],
                    2: [(1, 0, 20), (3, 0, -20), (4, 20, 5)],
                    3: [(2, 0, 20)],
                    4: [(2, -20, -5)],
                }.items():
                    data = dict(id=n * 256, name=str(n), width=20, height=20, bytes=32,
                                indoor=False, actors={}, buildings=[], light=folder == "far",
                                links=[dict(id=k * 256, x=x, z=z) for k, x, z in exits],
                                chunks=[dict(start=20, count=3, vertex=0, material=0, tex=0,
                                             x=0, z=0, top=1, radius=1, yaw=0, scale=1)])
                    (root / folder / f"0.{n}.json").write_text(json.dumps(data))
                    (root / folder / f"0.{n}.bin").write_bytes(bytes(32))
            subprocess.run(["swift", "-DREGION_STREAM_TEST", "-DEMERALD_PACKAGE", "-"],
                           cwd=tmp, input=program, text=True, timeout=60, check=True)
