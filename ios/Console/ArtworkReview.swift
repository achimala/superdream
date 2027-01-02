import Foundation
import PlatformKit

/// A view of a single installed selection. The game decides which appearances
/// are personal in the final scene. A layer's index only identifies the source.
struct ArtworkReview: Identifiable, Sendable {
  struct Package: Identifiable, Sendable {
    let layer: ContentStore.ArtworkLayer
    var id: String { layer.id }
    let models: Set<String>
    let groups: [String: Int]
    let active: Int
    let title: String
  }

  let id: String
  let models: [InstalledModel]
  let packages: [Package]
  let owners: [String: Int]
  let personal: Int
  let standard: Int
  let standardTotal: Int
  let featured: InstalledModel?
  let adapter: (any PersonalArtwork)?

  func source(_ model: InstalledModel) -> Package? {
    guard let index = owners[model.id] else { return nil }
    return packages[index]
  }

  init(
    id: String, models: [InstalledModel], layers: [ContentStore.ArtworkLayer],
    adapter: (any PersonalArtwork)?
  ) throws {
    self.id = id
    self.models = models
    self.adapter = adapter
    let personal = models.filter(\.personal)
    self.personal = personal.count
    standard = personal.lazy.filter { !$0.variant }.count
    standardTotal = models.lazy.filter { !$0.variant }.count
    let installed = Set(personal.map(\.id))
    var owner = [String: Int]()
    var entries = [(Set<String>, [String: Int])]()
    for (index, layer) in layers.enumerated() {
      try Task.checkCancellation()
      var ids = Set<String>()
      var groups = [String: Int]()
      for file in layer.removed {
        if case .model(let key) = adapter?.component(for: file) { owner[key] = nil }
      }
      for file in layer.paths {
        switch adapter?.component(for: file) {
        case .model(let key):
          ids.insert(key)
          if installed.contains(key) { owner[key] = index }
        case .group(let name): groups[name, default: 0] += 1
        case nil: break
        }
      }
      entries.append((ids, groups))
    }
    owners = owner
    packages = layers.enumerated().map { index, layer in
      let (keys, groups) = entries[index]
      let title = layer.origin.map(artworkSourceName) ?? layer.label?.filename
        ?? I18n.format("Personal pack %@", String(index + 1))
      return Package(
        layer: layer, models: keys, groups: groups,
        active: keys.lazy.filter { owner[$0] == index }.count, title: title)
    }
    // Keep the hero on the newest visible replacement. An older pack may
    // contribute the active model after the last package is removed.
    let newest = owner.values.max()
    let recent = personal.filter { owner[$0.id] == newest }
    let examples = recent.isEmpty ? (personal.isEmpty ? models : personal) : recent
    featured =
      examples.first(where: \.featured) ?? examples.first(where: { !$0.variant }) ?? examples.first
  }

  @MainActor static func load(
    package: GamePackage.Type, rom: URL, revision: String, store: ContentStore,
    status: ContentStore.Status,
    mounted: URL?
  ) async throws -> ArtworkReview {
    let supportsModels = package.canImportModels
    let worker = Task.detached(priority: .userInitiated) { () throws -> ArtworkReview in
      let layers = try store.artworkLayers(for: revision, generation: status.generation)
      guard layers.map(\.id) == status.overlays else { throw ContentStore.Failure.selectionChanged }
      var adapter: (any PersonalArtwork)?
      var models = [InstalledModel]()
      if supportsModels, mounted != nil || status.isDisabled {
        let path = try InstalledContent.store(revision, storage: store.storage)
        let base = try InstalledContent.folder(status.base, in: path)
        let directory = try InstalledContent.folder(status.generation, in: path)
        if status.isDisabled {
          // A disabled selection is still installed, but has no validated mount.
          try package.validate(directory)
        } else {
          guard mounted?.resolvingSymlinksInPath() == directory.resolvingSymlinksInPath()
          else { throw ContentStore.Failure.selectionChanged }
        }
        adapter = try package.personalArtwork(rom: rom, root: base)
        models = try adapter?.installedModels(in: directory) ?? []
      }
      try Task.checkCancellation()
      guard let current = try store.status(for: revision), current.generation == status.generation,
        current.base == status.base, current.overlays == status.overlays,
        current.isDisabled == status.isDisabled
      else { throw ContentStore.Failure.selectionChanged }
      return try ArtworkReview(
        id: status.generation, models: models, layers: layers, adapter: adapter)
    }
    return try await withTaskCancellationHandler {
      try await worker.value
    } onCancel: {
      worker.cancel()
    }
  }
}
