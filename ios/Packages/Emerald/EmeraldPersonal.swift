import CartridgeUI
import Foundation
import UIKit

/// Turn the mounted game's roster and cartridge names into editable choices.
/// The shared importer never needs a list of species, a ROM offset or a rig.
nonisolated struct EmeraldPersonal: PersonalArtwork {
  private typealias Row = [String: Any]
  private typealias Failure = PersonalGLB.Failure
  private let root: URL
  private let entries: [String: Entry]
  private let assignments: PersonalModelNames
  private let roster: [String: String]
  let slots: [PersonalSlot]
  let version = "personal-5"

  private struct Entry: Decodable, Sendable {
    let key: String
    let species, national, actor, heightDm: Int
    let form: String
    let shiny: Bool

    var source: String? {
      if national == 386, form != "normal" {
        guard let i = ["normal", "attack", "defense", "speed"].firstIndex(of: form) else {
          return nil
        }
        return shiny
          ? "multiShinyForm/Deoxys_\(form.capitalized)_Form.glb" : "multiform/386-\(i).glb"
      }
      guard form == (national == 201 ? (shiny ? "o" : "f") : "normal") else { return nil }
      return (shiny ? "shiny/" : "regular/") + "\(national).glb"
    }

    func row() throws -> Row {
      guard let source else {
        throw Failure("This form needs a prepared personal pack.")
      }
      return [
        "key": key, "species": species, "national": national, "actor": actor, "heightDm": heightDm,
        "form": form, "shiny": shiny, "source": source,
      ]
    }
  }

  private struct Catalog: Decodable { let packs: [String: Entry] }

  init(rom: URL, root: URL) throws {
    let data = try Data(contentsOf: rom, options: .mappedIfSafe)
    guard let layout = try? EmeraldLayout.identify(data), EmeraldLayout.supported[layout.code] != nil else {
      throw Failure("This artwork needs the matching game cartridge.")
    }
    let path = root.appendingPathComponent("dex/manifest.json")
    let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: path))
    var roster = [String: String]()
    var names = PersonalModelNames()
    var slots = [PersonalSlot]()
    let entries = catalog.packs.filter { $0.value.source != nil }
    for entry in catalog.packs.values.sorted(by: {
      ($0.national, $0.shiny ? 1 : 0, $0.key) < ($1.national, $1.shiny ? 1 : 0, $1.key)
    }) {
      try Task.checkCancellation()
      let name = try Self.readName(data, table: layout.speciesNames, id: entry.species)
      roster[entry.key] = name
      guard entries[entry.key] != nil else { continue }
      names.add(
        key: entry.key, name: name, national: entry.national, form: entry.form, shiny: entry.shiny)
      let number = String(entry.national)
      var parts = ["#" + number]
      if entry.form != "normal" || entry.national == 386 { parts.append(entry.form.capitalized) }
      if entry.shiny { parts.append("Shiny") }
      slots.append(PersonalSlot(id: entry.key, name: name, detail: parts.joined(separator: " · ")))
    }
    self.roster = roster
    self.entries = entries
    self.slots = slots
    self.assignments = names
    self.root = root
  }

  func component(for path: String) -> ArtworkComponent? {
    let parts = path.split(separator: "/")
    switch parts.first {
    case "dex":
      guard parts.count == 3, parts.last == "manifest.json" else { return nil }
      let id = String(parts[1])
      return roster[id] != nil ? .model(id) : nil
    case "humans": return .group("Characters")
    case "opening.json", "paper": return .group("Titles and illustrations")
    case "rescue": return .group("Opening encounter")
    case "moves": return .group("Battle effects")
    case "regions", "props", "grove": return .group("Scenery")
    default: return .group("Other artwork")
    }
  }

  func installedModels(in directory: URL) throws -> [InstalledModel] {
    // Read the same resolved index the renderer uses. Source GLB names are
    // conversion hints, never proof of which appearance won.
    struct Live: Decodable { let packs: [String: SpeciesAppearance.Pack] }
    let path = directory.appendingPathComponent("dex/manifest.json")
    let packs = try JSONDecoder().decode(Live.self, from: Data(contentsOf: path)).packs
    return try packs.values.sorted {
      ($0.national, $0.shiny ? 1 : 0, $0.key) < ($1.national, $1.shiny ? 1 : 0, $1.key)
    }.compactMap { pack in
      try Task.checkCancellation()
      let key = pack.key
      guard let name = roster[key], packs[key]?.key == key, !key.isEmpty,
        key.utf8.allSatisfy({ (48...57).contains($0) || $0 == 45 || (97...122).contains($0) })
      else { return nil }
      var tags = ["#\(pack.national)"]
      if pack.form != "normal" || pack.national == 386 { tags.append(pack.form.capitalized) }
      if pack.shiny { tags.append("Shiny") }
      let slot = PersonalSlot(id: key, name: name, detail: tags.joined(separator: " · "))
      let folder = directory.appendingPathComponent("dex/\(key)", isDirectory: true)
      let personal = !pack.usesPackRig
      let report: MotionReport?
      if personal && pack.joints == 0 {
        report = MotionReport(.staticPose, note: "Uses your model in its original pose.")
      } else if personal && PersonalMotion.expected[pack.species] == pack.joints {
        report = MotionReport(
          .partial, note: "Battle motion is supported. Expressions and painted details can vary.")
      } else {
        report = nil
      }
      return InstalledModel(
        slot: slot, variant: key != String(pack.species), personal: personal,
        original: root.appendingPathComponent("dex/\(key)/face.png"),
        portrait: folder.appendingPathComponent("face.png"),
        preview: report != nil && entries[key] != nil ? folder : nil,
        motion: report, featured: pack.national == 25 && !pack.shiny)
    }
  }

  private static func readName(_ data: Data, table: Int, id: Int) throws -> String {
    guard (1...411).contains(id) else { throw Failure("Unsupported roster number.") }
    let offset = table + 11 * id
    let other: [UInt8: String] = [
      0: " ", 0x06: "É", 0xf1: "Ä", 0xf2: "Ö", 0xf3: "Ü", 0xA3: "2", 0xAD: ".", 0xAE: "-", 0xB4: "'", 0xB5: "♂", 0xB6: "♀",
    ]
    var name = ""
    for byte in data[offset..<(offset + 11)] {
      if byte == 255 { break }
      if (0xBB...0xD4).contains(byte) {
        name.append(Character(UnicodeScalar(byte - 0xBB + 65)))
      } else if let mark = other[byte] {
        name.append(mark)
      } else {
        throw Failure("Couldn’t read this game’s character list.")
      }
    }
    return name.capitalized
  }

  func propose(_ path: String) -> [String] {
    assignments.propose(path)
  }

  func convert(_ bytes: Data, slot: String, to folder: URL) throws -> MotionReport {
    guard let entry = entries[slot] else { throw Failure("Unknown model slot.") }
    let identity = try entry.row()
    let row = try PersonalGLB.convert(
      bytes, entry: identity, directory: folder,
      prepare: { try PersonalRescue.prepare(&$0, entry: identity, root: root) },
      motion: { rig, parts in
        PersonalMotion.supports(Int32(entry.species), rig: rig, parts: parts)
      })
    if PersonalRescue.ids.contains(entry.species), !entry.shiny {
      guard (row["joints"] as? Int ?? 0) > 0 else { throw PersonalRescue.incompatible }
      let eye = try PersonalRescue.Layout(entry.species).eye
      let pixels = try PersonalRescue.read(
        folder.appendingPathComponent("t\(eye).png"), limit: 24 << 20)
      try PersonalRescue.checkEyes(pixels, id: entry.species)
    }
    // Save only this actor's catalog entry. The installer consumes this
    // sidecar when it builds the combined roster on the destination.
    try PersonalLayers.save(row, at: folder.appendingPathComponent("selection.json"))
    if (row["joints"] as? Int ?? 0) > 0 {
      return MotionReport(
        .partial, note: "The battle rig moves. Facial expressions and painted details may differ.")
    }
    return MotionReport(
      .staticPose, note: "No matching animation rig. The model keeps its original pose.")
  }

  func validate(_ folder: URL) throws { try EmeraldPackage.validate(folder) }

  @MainActor func preview(_ slot: String, in folder: URL) -> UIViewController? {
    guard let entry = entries[slot] else { return nil }
    return PersonalPreview.controller(species: Int32(entry.species), in: folder)
  }

  func assemble(_ models: [String: URL], to folder: URL) throws {
    guard Set(models.keys).isSubset(of: entries.keys) else { throw Failure("Unknown model.") }
    try PersonalLayers.archive(models, to: folder)
  }
}
