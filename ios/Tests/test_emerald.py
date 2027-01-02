"""Run Emerald's ROM-free package probes under the existing unittest discovery."""
from pathlib import Path
import subprocess
import tempfile
import unittest

IOS = Path(__file__).resolve().parents[1]
PACKAGE = IOS / "Packages" / "Emerald"


@unittest.skipUnless(PACKAGE.is_dir(), "Emerald is absent from this edition")
class EmeraldTests(unittest.TestCase):
    def probe(self, *command):
        with tempfile.TemporaryDirectory() as work:
            exe = Path(work) / "probe"
            if command[0] == "clang":
                command = (*command, "Sources/Edition.c")
            subprocess.run([*command, "-o", exe], cwd=PACKAGE, check=True)
            subprocess.run([exe], cwd=work, check=True)

    def test_ending(self):
        self.probe("clang", "-O2", "-ISources", "-I../../Platform/Core",
                   "Tests/Ending.c", "Sources/HallOfFame.c")

    def test_regional_text(self):
        self.probe("clang", "-O2", "-Wl,-dead_strip", "-ISources", "-I../../Platform/Core",
                   "Tests/RegionalText.c")

    def test_item_storage(self):
        self.probe("clang", "-ISources", "-I../../Platform/Core",
                   "Tests/ItemStorage.c", "Sources/Storage.c")

    def test_room_fixtures(self):
        self.probe("swiftc", "Sources/RoomFixtures.swift", "Tests/RoomFixturesProbe.swift")

    def test_battle_menus(self):
        for menu in ("TEST_BAG", "TEST_PARTY"):
            with self.subTest(menu=menu):
                self.probe("clang", "-O2", "-Wl,-dead_strip", "-D" + menu,
                           "-ISources", "-I../../Platform/Core", "Tests/BattleMenus.c")

    def test_caught(self):
        self.probe("clang", "-ISources", "-I../../Platform/Core",
                   "Tests/Caught.c", "Sources/IndexBook.c")

    def _run_horizon_probe(self, body):
        horizon = (PACKAGE / "Sources" / "Horizon.swift").read_text()
        horizon = "\n".join(line for line in horizon.splitlines() if not line.startswith("import "))
        program = r'''import Foundation
import Metal
import simd
typealias V2 = SIMD2<Float>

final class MTLDevice {}
final class MTLBuffer {
  let key: Int32
  init(key: Int32) { self.key = key }
}
final class ProbeGate: @unchecked Sendable {
  private let lock = NSLock()
  private var used = false
  let entered = DispatchSemaphore(value: 0)
  let release = DispatchSemaphore(value: 0)
  func block() {
    lock.lock()
    let first = !used
    if first { used = true }
    lock.unlock()
    if first { entered.signal(); release.wait() }
  }
}
enum ProbeState {
  nonisolated(unsafe) static var full: [Int32: Region] = [:]
  nonisolated(unsafe) static var far: [Int32: Region] = [:]
  nonisolated(unsafe) static var ground: [Int32: Region] = [:]
  nonisolated(unsafe) static var gates: [Int32: ProbeGate] = [:]
}
struct Region {
  static let town: Int32 = 0x900, route: Int32 = 0x1000
  static var farDirectory: URL { URL(fileURLWithPath: "/probe/far") }
  static func catalog(_ directory: URL, ground: Bool = false) -> [Int32: Region] {
    if directory.path.contains("base") || ground { return ProbeState.ground }
    return ProbeState.far
  }
  struct Link { let id: Int32; let x, z: Float }
  let id: Int32
  let width, height, bytes: Int
  let light: Bool?
  let ground: Bool?
  let links: [Link]
  init(id: Int32, width: Int = 20, height: Int = 20, bytes: Int = 0, light: Bool? = nil, ground: Bool? = nil, links: [Link] = []) {
    self.id = id; self.width = width; self.height = height; self.bytes = bytes
    self.light = light; self.ground = ground; self.links = links
  }
  var key: Int32 { ground == true ? id + (1 << 21) : light == true ? id + (1 << 20) : id }
  var file: URL { URL(fileURLWithPath: "/probe/\(key).bin") }
}
final class Packs {
  static func buffer(_ url: URL, _ bytes: Int, _ device: MTLDevice) -> MTLBuffer? {
    let key = Int32(url.deletingPathExtension().lastPathComponent)!
    if let gate = ProbeState.gates[key] { gate.block() }
    return MTLBuffer(key: key)
  }
}
final class RegionStream {
  struct Loaded { let map: Region; let vertices: MTLBuffer; let offset: V2 }
  var loaded: [Loaded] = []
  var townOffset: V2?
  init() {}
  static var catalog: [Int32: Region] = [:]
  static func links(_ id: Int32, read: (Int32) -> Region?) -> [Region.Link] {
    if id != Region.town { return read(id)?.links ?? [] }
    guard let route = read(Region.route) else { return [] }
    return [Region.Link(id: route.id, x: 0, z: -Float(route.height))]
  }
}
''' + horizon + r'''
let device = MTLDevice()
let horizon = Horizon()
let regions = RegionStream()
''' + body
        subprocess.run(["swift", "-"], input=program, text=True, timeout=60, check=True)

    def _horizon_fixture(self):
        return r'''
func makeFull(id: Int32, links: [Region.Link] = []) -> Region {
  Region(id: id, width: 20, height: 20, bytes: 0, light: nil, ground: nil, links: links)
}
func far(id: Int32, links: [Region.Link] = []) -> Region {
  Region(id: id, width: 20, height: 20, bytes: 0, light: true, ground: nil, links: links)
}
let fullA = makeFull(id: 1, links: [Region.Link(id: 2, x: 0, z: 68)])
let fullC = makeFull(id: 2, links: [Region.Link(id: 1, x: 0, z: -68), Region.Link(id: 3, x: 20, z: 0)])
let fullB = makeFull(id: 3, links: [Region.Link(id: 2, x: -20, z: 0), Region.Link(id: 4, x: 0, z: 20)])
let fullD = makeFull(id: 4, links: [Region.Link(id: 3, x: 0, z: -20)])
let farA = far(id: 1, links: [Region.Link(id: 2, x: 0, z: 68)])
let farB = far(id: 3, links: [Region.Link(id: 2, x: -20, z: 0), Region.Link(id: 4, x: 0, z: 20)])
let farC = far(id: 2, links: [Region.Link(id: 1, x: 0, z: -68), Region.Link(id: 3, x: 20, z: 0)])
let farD = far(id: 4, links: [Region.Link(id: 3, x: 0, z: -20)])
ProbeState.full = [1: fullA, 2: fullC, 3: fullB, 4: fullD]
ProbeState.far = [1: farA, 2: farC, 3: farB, 4: farD]
RegionStream.catalog = ProbeState.full
ProbeState.ground = [
  1: Region(id: 1, width: 20, height: 20, bytes: 0, light: nil, ground: true, links: []),
  2: Region(id: 2, width: 20, height: 20, bytes: 0, light: nil, ground: true, links: []),
]
'''

    def test_region_prefetch_retained_budget(self):
        region = (PACKAGE / "Sources" / "Region.swift").read_text()
        prefetch = region[region.index("private final class RegionPrefetch"):region.index("final class RegionStream {")]
        prefetch = prefetch.replace("private final class RegionPrefetch", "final class RegionPrefetch", 1)
        program = r'''import Foundation
struct Region {
  struct Link { let id: Int32 }
  let id: Int32
  let bytes: Int
}
enum RegionStream {
  nonisolated(unsafe) static var catalog: [Int32: Region] = [:]
}
final class MTLDevice {}
final class MTLBuffer {
  let id: Int32
  init(id: Int32) { self.id = id }
}
final class ProbeGate: @unchecked Sendable {
  private let lock = NSLock()
  private var used = false
  let entered = DispatchSemaphore(value: 0)
  let release = DispatchSemaphore(value: 0)
  func block() {
    lock.lock()
    let first = !used
    if first { used = true }
    lock.unlock()
    if first {
      entered.signal()
      release.wait()
    }
  }
}
enum ProbeState {
  nonisolated(unsafe) static var gates: [Int32: ProbeGate] = [:]
}
final class RegionMapping: @unchecked Sendable {
  static func length(_ bytes: Int) -> Int { max(4096, bytes) }
  let unpacked = false
  let mapID: Int32
  init?(_ map: Region) {
    mapID = map.id
    if let gate = ProbeState.gates[map.id] { gate.block() }
  }
  func readAhead() {}
  func buffer(_ device: MTLDevice) -> MTLBuffer? { MTLBuffer(id: mapID) }
  func keep(_ map: Region, then: @escaping @Sendable () -> Void) {}
}
''' + prefetch + r'''
func waitEntered(_ gate: ProbeGate) {
  precondition(gate.entered.wait(timeout: .now() + 5) == .success)
}
let device = MTLDevice()
let prefetch = RegionPrefetch(device)
// Retiring an in-flight target before its worker publishes must not leave it
// in the ready cache.
let idMap = Region(id: 7, bytes: 8192)
let idGate = ProbeGate()
ProbeState.gates[7] = idGate
_ = prefetch.retarget([idMap], slots: 5, bytes: 1 << 20)
waitEntered(idGate)
ProbeState.gates[7] = nil
_ = prefetch.retarget([], slots: 5, bytes: 1 << 20)
idGate.release.signal()
precondition(prefetch.drain().isEmpty)
let map = Region(id: 9, bytes: 8192)
let mapGate = ProbeGate()
ProbeState.gates[9] = mapGate
_ = prefetch.retarget([map], slots: 5, bytes: 1 << 20)
waitEntered(mapGate)
ProbeState.gates[9] = nil
_ = prefetch.retarget([], slots: 5, bytes: 1 << 20)
mapGate.release.signal()
precondition(prefetch.drain().isEmpty)
let current = Region(id: 11, bytes: 8192), next = Region(id: 12, bytes: 8192)
RegionStream.catalog[11] = current
RegionStream.catalog[12] = next
_ = prefetch.retarget([current], slots: 5, bytes: 1 << 20)
precondition(prefetch.drain().contains(11))
// A retarget with a smaller budget drops ready mappings that no longer fit.
_ = prefetch.retarget([current], slots: 0, bytes: 0)
precondition(prefetch.drain().isEmpty)
_ = prefetch.retarget([current, next], slots: 5, bytes: 1 << 20)
precondition(prefetch.drain() == Set([11, 12]))
_ = prefetch.retarget([current, next], slots: 1, bytes: 1 << 20)
precondition(prefetch.drain() == Set([11]))
_ = prefetch.retarget([current, next], slots: 5, bytes: 8192)
precondition(prefetch.drain() == Set([11]))
_ = prefetch.retarget([current, next], slots: 5, bytes: 4096)
precondition(prefetch.drain().isEmpty)
'''
        subprocess.run(["swift", "-DREGION_STREAM_TEST", "-"], input=program, text=True, timeout=60, check=True)

    def test_demand_model_above_spare_cache_budget(self):
        renderer = (PACKAGE / "Sources" / "Renderer.swift").read_text()
        loading = renderer[renderer.index("  private var spareModels:"):renderer.index("  // The warp target")]
        program = r'''import Foundation
final class MTLDevice {}
final class RenderDevice {
  struct Queue { let device: MTLDevice }
  let queue = Queue(device: MTLDevice())
}
enum ProbeError: Error { case missing }
struct GameReadPort {}
func gameReadFrame() -> UnsafePointer<GameReadPort>? { nil }
enum HumanCatalog {
  static func playerPitch(_ port: GameReadPort?) -> URL? { nil }
}
enum ProbeState {
  nonisolated(unsafe) private static var sizes: [URL: Int] = [:]
  nonisolated(unsafe) private static var loads: [URL: Int] = [:]
  private static let lock = NSLock()
  static func setSize(_ url: URL, _ bytes: Int) { lock.withLock { sizes[url] = bytes } }
  static func size(_ url: URL) -> Int? { lock.withLock { sizes[url] } }
  static func record(_ url: URL) { lock.withLock { loads[url, default: 0] += 1 } }
  static func loads(_ url: URL) -> Int { lock.withLock { loads[url] ?? 0 } }
}
final class TownAssets {
  struct Buffer {
    let length: Int
    var allocatedSize: Int { length }
  }
  struct Texture {
    let allocatedSize: Int
  }
  let vertices: Buffer
  let maps: [Texture]
  init(_ device: MTLDevice, root: URL = URL(fileURLWithPath: "/dev/null"), lighting: TownAssets? = nil, stays: Bool = false) throws {
    ProbeState.record(root)
    guard let bytes = ProbeState.size(root) else { throw ProbeError.missing }
    vertices = Buffer(length: bytes)
    maps = []
  }
  init(bytes: Int, maps: [Texture] = []) {
    vertices = Buffer(length: bytes)
    self.maps = maps
  }
  struct Scene {
    struct Chunk { let actor: Int32; let poses: Int }
    let grip: [[Int]]?
    let chunks: [Chunk]
  }
  var scene: Scene { Scene(grip: nil, chunks: []) }
}
final class Renderer {
  private let gpu = RenderDevice()
  private var people = [URL: TownAssets]()
  private var arriving = [URL: PreparedModel]()
  private var humanPoses = [ObjectIdentifier: [Int32]]()
  private var unavailable = Set<URL>()
''' + loading + r'''
}
extension Renderer {
  func demand(_ url: URL, town: TownAssets) -> TownAssets? { person(url, town: town) }
  func poll() { pollPeople() }
  func pending(_ url: URL) -> Bool { personPending(url) }
  func retire() { retirePeople() }
  func keepForTest(_ pack: TownAssets, at url: URL) { keep(pack, at: url) }
  func bind(_ url: URL, _ pack: TownAssets, pose: Int32) {
    people[url] = pack
    humanPoses[ObjectIdentifier(pack), default: []].append(pose)
  }
  func bound(_ url: URL) -> TownAssets? { people[url] }
  func spareCount() -> Int { spareModels.count }
  func spareBytes() -> Int { spareModels.reduce(0) { $0 + $1.bytes } }
  func spare(_ url: URL) -> Bool { spareModels.contains { $0.url == url } }
  func isUnavailable(_ url: URL) -> Bool { unavailable.contains(url) }
  func completedCount() -> Int { completedPeople.count }
}
func wait(_ done: () -> Bool) {
  let deadline = Date().addingTimeInterval(5)
  while !done() {
    precondition(Date() < deadline, "timed out waiting for model load")
    usleep(1000)
  }
}
let spareBudget = 16 * 1024 * 1024
let demandBytes = 20 * 1024 * 1024
precondition(demandBytes > spareBudget)
let town = TownAssets(bytes: 4096)
let renderer = Renderer()
let demand = URL(fileURLWithPath: "/models/demand-over-spare.bin")
ProbeState.setSize(demand, demandBytes)
// Frame 1: demand load starts, no main-thread upload.
precondition(renderer.demand(demand, town: town) == nil)
precondition(renderer.pending(demand))
wait { ProbeState.loads(demand) == 1 }
precondition(ProbeState.loads(demand) == 1)
// Between frames the worker finishes; pollPeople must hold the completed
// over-budget pack for person() instead of trying to fit it in spareModels.
var arrived: TownAssets?
wait {
  renderer.poll()
  if let pack = renderer.demand(demand, town: town) {
    arrived = pack
    return true
  }
  precondition(renderer.pending(demand))
  precondition(!renderer.isUnavailable(demand))
  precondition(ProbeState.loads(demand) == 1)
  return false
}
precondition(arrived != nil)
precondition(ProbeState.loads(demand) == 1)
precondition(!renderer.pending(demand))
precondition(!renderer.isUnavailable(demand))
precondition(!renderer.spare(demand))
// The actor stays in view and retires: the demand pack is kept by the live
// pose, never repeated or put in the 16 MiB warm reserve.
renderer.bind(demand, arrived!, pose: 1)
renderer.retire()
precondition(renderer.bound(demand) === arrived)
precondition(ProbeState.loads(demand) == 1)
// Completed but never consumed: retiring an over-budget model must drop it
// instead of breaking the spare-cache budget.
let stale = URL(fileURLWithPath: "/models/demand-unconsumed.bin")
ProbeState.setSize(stale, 24 * 1024 * 1024)
precondition(renderer.demand(stale, town: town) == nil)
wait {
  renderer.poll()
  return renderer.completedCount() == 1
}
precondition(renderer.pending(stale))
precondition(!renderer.isUnavailable(stale))
renderer.retire()
precondition(renderer.completedCount() == 0)
precondition(!renderer.spare(stale))
precondition(renderer.spareBytes() <= spareBudget)
// The warm reserve still keeps small packs within the same 16 MiB budget.
for i in 0..<6 {
  let url = URL(fileURLWithPath: "/models/small-\(i).bin")
  let pack = TownAssets(bytes: 6 * 1024 * 1024)
  renderer.keepForTest(pack, at: url)
  precondition(renderer.spareCount() <= 8)
  precondition(renderer.spareBytes() <= spareBudget)
}
precondition(renderer.spareBytes() <= spareBudget)
precondition(renderer.spareCount() == 2)
precondition(renderer.bound(demand) === arrived)
'''
        subprocess.run(["swift", "-"], input=program, text=True, timeout=60, check=True)

    def test_player_pitch_pending_does_not_mark_unavailable(self):
        renderer = (PACKAGE / "Sources" / "Renderer.swift").read_text()
        loading = renderer[renderer.index("  private var spareModels:"):renderer.index("  // The warp target")]
        self.assertIn("guard let pack = person(url, town: town) else { return nil }", loading)
        program = r'''import Foundation
final class MTLDevice {}
final class RenderDevice {
  struct Queue { let device: MTLDevice }
  let queue = Queue(device: MTLDevice())
}
struct GameReadPort {}
func gameReadFrame() -> UnsafePointer<GameReadPort>? { nil }
enum HumanCatalog {
  static let pitch = URL(fileURLWithPath: "/models/humans/0Pitch")
  static func playerPitch(_ port: GameReadPort?) -> URL? { pitch }
}
final class TownAssets {
  static let started = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
  struct Buffer {
    let length: Int
    var allocatedSize: Int { length }
  }
  struct Texture { let allocatedSize: Int }
  let vertices: Buffer
  let maps: [Texture]
  init() {
    vertices = Buffer(length: 4096)
    maps = []
  }
  init(_ device: MTLDevice, root: URL = URL(fileURLWithPath: "/dev/null"), lighting: TownAssets? = nil, stays: Bool = false) throws {
    Self.started.signal()
    precondition(Self.release.wait(timeout: .now() + 5) == .success)
    vertices = Buffer(length: 4096)
    maps = []
  }
  struct Scene {
    struct Chunk { let actor: Int32; let poses: Int }
    let grip: [[Int]]?
    let chunks: [Chunk]
  }
  var scene: Scene {
    Scene(
      grip: Array(repeating: [1, 2, 3], count: 13),
      chunks: [Scene.Chunk(actor: 410, poses: 13)])
  }
}
final class Renderer {
  private let gpu = RenderDevice()
  private var people = [URL: TownAssets]()
  private var arriving = [URL: PreparedModel]()
  private var humanPoses = [ObjectIdentifier: [Int32]]()
  private var unavailable = Set<URL>()
''' + loading + r'''
}
extension Renderer {
  func pitch(_ town: TownAssets) -> TownAssets? { playerPitch(town) }
  func poll() { pollPeople() }
  func pending(_ url: URL) -> Bool { personPending(url) }
  func isUnavailable(_ url: URL) -> Bool { unavailable.contains(url) }
  func bound(_ url: URL) -> TownAssets? { people[url] }
  func completedCount() -> Int { completedPeople.count }
}
func wait(_ done: () -> Bool) {
  let deadline = Date().addingTimeInterval(5)
  while !done() {
    precondition(Date() < deadline, "timed out waiting for pitch model")
    usleep(1000)
  }
}
let town = TownAssets()
let renderer = Renderer()
let url = HumanCatalog.pitch
// First demand frame starts the worker and falls back to the embedded throw
// without mislabeling the pitch costume as unavailable.
precondition(renderer.pitch(town) == nil)
precondition(renderer.pending(url))
precondition(!renderer.isUnavailable(url))
precondition(renderer.pitch(town) == nil)
precondition(!renderer.isUnavailable(url))
precondition(TownAssets.started.wait(timeout: .now() + 5) == .success)
TownAssets.release.signal()
wait {
  renderer.poll()
  return renderer.completedCount() == 1
}
let pack = renderer.pitch(town)
precondition(pack != nil)
precondition(renderer.bound(url) === pack)
precondition(!renderer.isUnavailable(url))
precondition(!renderer.pending(url))
'''
        subprocess.run(["swift", "-"], input=program, text=True, timeout=60, check=True)

    def test_live_only_pending_placeholder(self):
        renderer = (PACKAGE / "Sources" / "Renderer.swift").read_text()
        helper = renderer[renderer.index("  private func placeholderActor("):renderer.index("  private var replaced")]
        loop = renderer[renderer.index("        for id in poses.keys where !stage || id == 8135 || id == 8136 {"):renderer.index("      retirePeople()")]
        self.assertIn("placeholderActor(", loop)
        self.assertIn("placeholderAliases[fallback", loop)
        self.assertNotIn("actorAliases[fallback", loop)
        program = r'''import Foundation
struct Chunk {
  let actor: UInt32
  let skin: Int?
}
struct Scene { let chunks: [Chunk] }
final class TownAssets {
  let scene: Scene
  init(scene: Scene) { self.scene = scene }
}
struct Region { let actors: [String: Int32] }
final class Renderer {
''' + helper + r'''
}
extension Renderer {
  func placeholder(id: Int32, graphic: Int32?, map: Region?, town: TownAssets) -> UInt32? {
    placeholderActor(id: id, graphic: graphic, map: map, town: town)
  }
}
func town(_ actors: [UInt32: Int?]) -> TownAssets {
  TownAssets(scene: Scene(chunks: actors.map { Chunk(actor: $0.key, skin: $0.value) }))
}
let live = Region(actors: ["1": 0])
let renderer = Renderer()
// Alias zero live-only object: no stock cast alias, so pending needs a placeholder.
let fallbackTown = town([0: nil, 5: nil])
precondition(
  renderer.placeholder(id: 1001, graphic: 87, map: live, town: fallbackTown) == 5)
// Prefer the live graphic's own stock mesh when the town has it.
let graphicTown = town([0: nil, 5: nil, 87: nil])
precondition(
  renderer.placeholder(id: 1001, graphic: 87, map: live, town: graphicTown) == 87)
// A positive actor alias already draws the stock cast; do not add a placeholder.
let aliased = Region(actors: ["1": 2])
let aliasedTown = town([0: nil, 2: nil])
precondition(
  renderer.placeholder(id: 1001, graphic: 87, map: aliased, town: aliasedTown) == nil)
// Non-scripted town actors already have their own stock mesh.
precondition(
  renderer.placeholder(id: 5, graphic: 5, map: nil, town: fallbackTown) == nil)
// Without any usable stock mesh there is nothing to alias.
precondition(
  renderer.placeholder(id: 1001, graphic: 87, map: live, town: town([0: nil])) == nil)
// Negative particle pose IDs (BerryPlant watering/growth beads) must not
// trap when converted for stock-actor lookup and still borrow a placeholder.
precondition(
  renderer.placeholder(id: -16, graphic: nil, map: live, town: fallbackTown) == 5)
precondition(
  renderer.placeholder(id: -16, graphic: 87, map: live, town: graphicTown) == 87)
precondition(
  renderer.placeholder(id: -16, graphic: -4, map: live, town: fallbackTown) == 5)
precondition(
  renderer.placeholder(id: -16, graphic: nil, map: live, town: town([0: nil])) == nil)
'''
        subprocess.run(["swift", "-"], input=program, text=True, timeout=60, check=True)

    def test_placeholder_alias_keeps_fallback_live_pose(self):
        renderer = (PACKAGE / "Sources" / "Renderer.swift").read_text()
        helper = renderer[renderer.index("  private func actorDrawIDs("):renderer.index("  private var fighterPoses")]
        self.assertIn("ids = actorDrawIDs(", renderer)
        program = r'''import Foundation
final class Renderer {
  private var actorAliases = [UInt32: [Int32]]()
  private var placeholderAliases = [UInt32: [Int32]]()
  private var replaced = Set<Int32>()
''' + helper + r'''
}
extension Renderer {
  func reset() {
    actorAliases.removeAll()
    placeholderAliases.removeAll()
    replaced.removeAll()
  }
  func stagePlaceholder(_ actor: UInt32, _ ids: [Int32]) {
    placeholderAliases[actor, default: []].append(contentsOf: ids)
  }
  func stageAlias(_ actor: UInt32, _ ids: [Int32]) {
    actorAliases[actor, default: []].append(contentsOf: ids)
  }
  func stageReplaced(_ ids: Set<Int32>) { replaced = ids }
  func drawIDs(_ actor: UInt32, human: [Int32]? = nil, fighter: [Int32]? = nil) -> [Int32] {
    actorDrawIDs(actor: actor, human: human, fighter: fighter)
  }
}
let renderer = Renderer()
// Pending Strength boulder aliases stock actor 255 while 255's own live pose
// (the player, whose costume may also be pending) must still draw.
renderer.stagePlaceholder(255, [1001])
precondition(renderer.drawIDs(255) == [255, 1001])
renderer.stagePlaceholder(255, [1002])
precondition(renderer.drawIDs(255) == [255, 1001, 1002])
// Once 255's own pack is loaded, its stock chunk draws only placeholders.
renderer.stageReplaced([255])
precondition(renderer.drawIDs(255) == [1001, 1002])
renderer.reset()
// Authoritative actor aliases still replace the stock actor rather than
// adding its own live pose.
renderer.stageAlias(277, [700])
precondition(renderer.drawIDs(277) == [700])
// Human and fighter pose lists keep their precedence over stock aliases.
renderer.stagePlaceholder(255, [1001])
precondition(renderer.drawIDs(255, human: [9], fighter: nil) == [9])
precondition(renderer.drawIDs(255, human: nil, fighter: [10]) == [10])
'''
        subprocess.run(["swift", "-"], input=program, text=True, timeout=60, check=True)

    def test_nonblocking_assets(self):
        renderer = (PACKAGE / "Sources" / "Renderer.swift").read_text()
        person = renderer[renderer.index("private func person("):renderer.index("private func personPending")]
        self.assertIn("PreparedModel(", person)
        self.assertNotIn("try? TownAssets", person)
        self.assertIn("completedPeople.removeValue(forKey: url)", person)
        self.assertIn("loadingPeople[url] = PreparedModel", person)
        player_pitch = renderer[renderer.index("private func playerPitch"):renderer.index("private func keep(")]
        self.assertIn("guard let pack = person(url, town: town) else { return nil }", player_pitch)
        poll = renderer[renderer.index("private func pollPeople"):renderer.index("private func keep(")]
        self.assertIn("completedPeople[url] = pack", poll)
        self.assertNotIn("keep(pack", poll)
        still = renderer[renderer.index("fileprivate func stillKey"):renderer.index("fileprivate func fitShadow")]
        self.assertNotIn("Grove.named(", still)
        self.assertIn("Grove.loaded(", still)
        expect = renderer[renderer.index("private func expectPeople"):renderer.index("private var replaced")]
        self.assertNotIn("spareModels.removeAll()", expect)
        wood = renderer[renderer.index("func woodIndices"):renderer.index("private func requestWood")]
        self.assertNotIn("Self.filtered(", wood)
        self.assertIn("requestWood(", wood)
        grove = (PACKAGE / "Sources" / "Grove.swift").read_text()
        self.assertIn("static func loaded(", grove)
        self.assertNotIn("cache.plants.flatMap { Grove", grove)
        self.assertIn("schedule(key, cache, plants", grove)
        horizon = (PACKAGE / "Sources" / "Horizon.swift").read_text()
        fetch = horizon[horizon.index("func fetch("):horizon.index("private func load(")]
        self.assertIn("visibleMissing", fetch)
        self.assertIn("aheadMissing", fetch)
        self.assertIn("group.wait()", fetch)
        region = (PACKAGE / "Sources" / "Region.swift").read_text()
        prefetch = region[region.index("private final class RegionPrefetch"):region.index("final class RegionStream {")]
        self.assertIn("let slotLimit = max(0, slots)", prefetch)
        self.assertIn("let byteLimit = max(0, bytes)", prefetch)
        self.assertIn("ready = retained", prefetch)
        self.assertIn("slots: prefetchSlots, bytes: prefetchBytes", region)

    def test_horizon_visible_joins_ahead_prefetch(self):
        body = self._horizon_fixture() + r'''
let gate = ProbeGate()
ProbeState.gates = [4 + (1 << 20): gate]
regions.loaded = [
  RegionStream.Loaded(map: fullA, vertices: MTLBuffer(key: 1), offset: V2(0, 0)),
  RegionStream.Loaded(map: fullC, vertices: MTLBuffer(key: 2), offset: V2(0, 68)),
]
horizon.select(1, regions, before: [], device: device, time: 0, quiet: true)
precondition(gate.entered.wait(timeout: .now() + 5) == .success)
regions.loaded = [
  RegionStream.Loaded(map: fullC, vertices: MTLBuffer(key: 2), offset: V2(0, 0)),
  RegionStream.Loaded(map: fullA, vertices: MTLBuffer(key: 1), offset: V2(0, -68)),
  RegionStream.Loaded(map: fullB, vertices: MTLBuffer(key: 3), offset: V2(20, 0)),
]
let time = Date().timeIntervalSince1970
DispatchQueue.global().async {
  Thread.sleep(forTimeInterval: 0.05)
  gate.release.signal()
}
horizon.select(2, regions, before: [], device: device, time: time, quiet: true)
precondition(horizon.parts.contains { $0.map.id == 4 })
precondition(horizon.parts.first { $0.map.id == 4 }?.vertices.key == 4 + (1 << 20))
'''
        self._run_horizon_probe(body)

    def test_horizon_delayed_worker_blocks_visible_select(self):
        body = self._horizon_fixture() + r'''
let gate = ProbeGate()
ProbeState.gates = [4 + (1 << 20): gate]
regions.loaded = [
  RegionStream.Loaded(map: fullA, vertices: MTLBuffer(key: 1), offset: V2(0, 0)),
  RegionStream.Loaded(map: fullC, vertices: MTLBuffer(key: 2), offset: V2(0, 68)),
]
// First frame: the delayed pack is only lookahead, so select must not wait.
let beforeAhead = Date().timeIntervalSince1970
horizon.select(1, regions, before: [], device: device, time: 0, quiet: true)
let aheadMs = (Date().timeIntervalSince1970 - beforeAhead) * 1000
precondition(gate.entered.wait(timeout: .now() + 5) == .success)
precondition(aheadMs < 100, "lookahead blocked the current frame: \(aheadMs) ms")
regions.loaded = [
  RegionStream.Loaded(map: fullC, vertices: MTLBuffer(key: 2), offset: V2(0, 0)),
  RegionStream.Loaded(map: fullA, vertices: MTLBuffer(key: 1), offset: V2(0, -68)),
  RegionStream.Loaded(map: fullB, vertices: MTLBuffer(key: 3), offset: V2(20, 0)),
]
// Release the delayed worker after 200 ms so the second select can measure
// how long the main thread waits on an in-flight pack that became visible.
DispatchQueue.global().async {
  Thread.sleep(forTimeInterval: 0.20)
  gate.release.signal()
}
let beforeVisible = Date().timeIntervalSince1970
horizon.select(2, regions, before: [], device: device, time: 1, quiet: true)
let visibleMs = (Date().timeIntervalSince1970 - beforeVisible) * 1000
precondition(horizon.parts.contains { $0.map.id == 4 })
precondition(visibleMs >= 150, "visible in-flight pack was not awaited: \(visibleMs) ms")
precondition(visibleMs < 2000, "visible wait exceeded probe bound: \(visibleMs) ms")
print(String(format: "horizon select: lookahead %.1f ms, visible in-flight wait %.1f ms", aheadMs, visibleMs))
'''
        self._run_horizon_probe(body)
