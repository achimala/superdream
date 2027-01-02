#if os(iOS)
  import PlatformKit
  import SwiftUI
  import UIKit

  private let optionsMint = Color(red: 0.49, green: 1, blue: 0.861)
  private let optionsPearl = Color(red: 0.965, green: 0.943, blue: 1)
  private let optionsSilver = Color(red: 0.765, green: 0.746, blue: 0.86)

  /// Unified per-game settings sheet for Fast Forward and Cheats.
  /// Used both from the Library game options menu and mid-game over a paused session.
  public struct GameOptionsSheet: View {
    public let title: String
    public let platform: CheatPlatform
    public let store: CheatStore?
    public let isLive: Bool
    public let onClose: (() -> Void)?

    @ObservedObject private var playback = GamePlaybackSettings.shared
    @Environment(\.dismiss) private var dismiss
    @State private var library = CheatLibrary()
    @State private var loaded = false
    @State private var loadError: String?
    @State private var saveError: String?
    @State private var failedApplyIDs = Set<UUID>()
    @State private var editor: EditorTarget?
    @State private var editMode: EditMode = .inactive

    private struct EditorTarget: Identifiable {
      let id = UUID()
      let entry: CheatEntry?
    }

    public init(
      title: String, platform: CheatPlatform, store: CheatStore?, isLive: Bool,
      onClose: (() -> Void)? = nil
    ) {
      self.title = title
      self.platform = platform
      self.store = store
      self.isLive = isLive
      self.onClose = onClose
    }

    public var body: some View {
      NavigationStack {
        ZStack {
          backdrop
          List {
            headerSection
            speedSection
            if store != nil {
              cheatsSection
            }
          }
          .listStyle(.insetGrouped)
          .scrollContentBackground(.hidden)
          .environment(\.editMode, $editMode)
        }
        .navigationTitle("Game Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          if store != nil {
            ToolbarItemGroup(placement: .topBarLeading) {
              Button {
                editor = EditorTarget(entry: nil)
              } label: {
                Image(systemName: "plus")
              }
              .accessibilityLabel("Add Cheat")
              .accessibilityIdentifier("cheats.add")
              if library.entries.count > 1 {
                Button(editMode == .active ? "Done Reordering" : "Reorder") {
                  withAnimation {
                    editMode = editMode == .active ? .inactive : .active
                  }
                }
                .font(.subheadline)
              }
            }
          }
          ToolbarItem(placement: .confirmationAction) {
            Button("Done") { finish() }
              .accessibilityIdentifier("options.done")
          }
        }
      }
      .foregroundStyle(optionsPearl)
      .tint(optionsMint)
      .preferredColorScheme(.dark)
      .onAppear {
        guard !loaded else { return }
        loaded = true
        reloadCheats()
      }
      .sheet(item: $editor) { target in
        CheatEditorSheet(
          platform: platform,
          existing: target.entry,
          fallbackNumber: library.entries.count + 1,
          priorEntries: priorEntries(before: target.entry),
          onSave: { updated in
            upsertCheat(updated)
          },
          onDelete: target.entry.map { existing in
            { deleteCheat(id: existing.id) }
          }
        )
      }
      .alert(
        "Couldn’t Save Cheats",
        isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })
      ) {
        Button("OK") {}
      } message: {
        Text(saveError ?? "")
      }
    }

    private var backdrop: some View {
      LinearGradient(
        colors: [
          Color(red: 0.21, green: 0.168, blue: 0.355),
          Color(red: 0.066, green: 0.058, blue: 0.117),
          Color(red: 0.041, green: 0.039, blue: 0.082),
        ],
        startPoint: .topTrailing,
        endPoint: .bottomLeading
      )
      .ignoresSafeArea()
    }

    private var rowSurface: Color { Color.white.opacity(0.075) }

    private var statusSummary: String {
      var parts = [platform.displayName, playback.speed.badge]
      if store != nil {
        if library.entries.isEmpty {
          parts.append("No cheats")
        } else if !library.enabled {
          parts.append("Cheats paused")
        } else if library.activeCount == 0 {
          parts.append("Cheats off")
        } else {
          parts.append("\(library.activeCount) cheat" + (library.activeCount == 1 ? "" : "s") + " on")
        }
      }
      return parts.joined(separator: " · ")
    }

    private var headerSection: some View {
      Section {
        HStack(spacing: 14) {
          Image(systemName: "slider.horizontal.3")
            .font(.title2.weight(.semibold))
            .foregroundStyle(optionsMint)
            .frame(width: 48, height: 48)
            .background(optionsMint.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 3) {
            Text(title)
              .font(.headline)
              .lineLimit(2)
              .accessibilityAddTraits(.isHeader)
            Text(statusSummary)
              .font(.footnote)
              .foregroundStyle(optionsSilver)
              .monospacedDigit()
          }
        }
        .padding(.vertical, 4)
        .listRowBackground(rowSurface)
      }
    }

    private var speedSection: some View {
      Section {
        Toggle(
          isOn: Binding(
            get: { playback.isFastForward },
            set: { playback.setFastForwardEnabled($0) }
          )
        ) {
          Label("Fast Forward", systemImage: "forward.fill")
        }
        .accessibilityIdentifier("options.fastForward")
        .listRowBackground(rowSurface)

        VStack(alignment: .leading, spacing: 8) {
          Text("Playback Speed")
            .font(.subheadline)
            .foregroundStyle(optionsSilver)
          Picker(
            "Playback Speed",
            selection: Binding(
              get: { playback.speed },
              set: { playback.setSpeed($0) }
            )
          ) {
            ForEach(PlaybackSpeed.allCases) { speed in
              Text(speed.badge).tag(speed)
            }
          }
          .pickerStyle(.segmented)
          .accessibilityIdentifier("options.speedPicker")
        }
        .padding(.vertical, 4)
        .listRowBackground(rowSurface)
      } header: {
        Text("Speed")
      } footer: {
        Text(
          "Choose 1× for normal speed or up to 4× for fast forward. Preferred fast-forward speed is \(playback.fastForwardSpeed.badge)."
        )
        .foregroundStyle(optionsSilver)
      }
    }

    private var masterCheatSubtitle: String {
      if library.entries.isEmpty {
        return "Add a cheat code below to get started."
      }
      if !library.enabled {
        return "All cheats paused. Individual toggles stay saved."
      }
      let active = library.activeCount
      if active == 0 {
        return "No cheats turned on."
      }
      return "\(active) of \(library.entries.count) active"
    }

    @ViewBuilder
    private var cheatsSection: some View {
      Section {
        Toggle(
          isOn: Binding(
            get: { library.enabled },
            set: { enabled in
              library.enabled = enabled
              persistCheats()
            }
          )
        ) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Enable Cheats")
            Text(masterCheatSubtitle)
              .font(.footnote)
              .foregroundStyle(optionsSilver)
          }
        }
        .accessibilityIdentifier("cheats.master")
        .listRowBackground(rowSurface)

        if let loadError {
          VStack(alignment: .leading, spacing: 10) {
            Label(loadError, systemImage: "exclamationmark.triangle")
              .font(.subheadline)
              .foregroundStyle(.orange)
            HStack(spacing: 12) {
              Button("Retry") { reloadCheats() }
              Button("Reset Cheats", role: .destructive) {
                self.loadError = nil
                library = CheatLibrary()
                persistCheats()
              }
            }
            .buttonStyle(.borderless)
            .font(.subheadline.weight(.semibold))
          }
          .padding(.vertical, 4)
          .listRowBackground(rowSurface)
        } else if library.entries.isEmpty {
          VStack(alignment: .leading, spacing: 10) {
            Text("No cheat codes yet")
              .font(.subheadline.weight(.semibold))
            Text(
              platform.isGBA
                ? "Add GameShark, Action Replay, CodeBreaker, or Raw codes for this cartridge."
                : "Add GameShark or Game Genie codes for this cartridge."
            )
            .font(.footnote)
            .foregroundStyle(optionsSilver)
            Button {
              editor = EditorTarget(entry: nil)
            } label: {
              Label("Add Cheat", systemImage: "plus.circle.fill")
                .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderless)
            .padding(.top, 2)
          }
          .padding(.vertical, 6)
          .listRowBackground(rowSurface)
        } else {
          if !library.enabled && library.enabledEntryCount > 0 {
            Label(
              "Cheats are paused. Turn on Enable Cheats above to apply them.",
              systemImage: "pause.circle.fill"
            )
            .font(.footnote)
            .foregroundStyle(optionsSilver)
            .listRowBackground(rowSurface)
          }

          if isLive && !failedApplyIDs.isEmpty {
            let names = library.entries
              .filter { failedApplyIDs.contains($0.id) }
              .map(\.name)
              .joined(separator: ", ")
            Label(
              names.isEmpty
                ? "Some cheats couldn’t be applied to the running game. Check the code or try Auto format."
                : "Couldn’t apply \(names) to the running game. Check the code or try Auto format.",
              systemImage: "exclamationmark.triangle.fill"
            )
            .font(.footnote)
            .foregroundStyle(.orange)
            .listRowBackground(rowSurface)
          }

          if library.entries.count >= 2 {
            let anyEnabled = library.enabledEntryCount > 0
            Button {
              for index in library.entries.indices {
                library.entries[index].enabled = !anyEnabled
              }
              persistCheats()
            } label: {
              Label(
                anyEnabled ? "Turn All Cheats Off" : "Turn All Cheats On",
                systemImage: anyEnabled ? "slash.circle" : "checkmark.circle"
              )
              .font(.subheadline.weight(.medium))
            }
            .listRowBackground(rowSurface)
          }

          ForEach(library.entries) { entry in
            cheatRow(entry)
              .listRowBackground(rowSurface)
          }
          .onDelete(perform: deleteCheats)
          .onMove(perform: moveCheats)

          Button {
            editor = EditorTarget(entry: nil)
          } label: {
            Label("Add Cheat", systemImage: "plus.circle.fill")
              .font(.subheadline.weight(.semibold))
          }
          .listRowBackground(rowSurface)
        }
      } header: {
        Text("Cheats")
      } footer: {
        Text(
          isLive
            ? (library.activeCount > 0
              ? "\(library.activeCount) cheat" + (library.activeCount == 1 ? "" : "s")
                + " active live on this game. Changes apply immediately when you return."
              : "Changes apply immediately when you return to the game. Back up your save before experimenting.")
            : "Enabled cheats load automatically when you launch this game. Back up your save before experimenting."
        )
        .foregroundStyle(optionsSilver)
      }
    }

    private func cheatRow(_ entry: CheatEntry) -> some View {
      let lines = entry.lines
      let firstLine = lines.first ?? ""
      let extra = lines.count > 1 ? " · +\(lines.count - 1)" : ""
      let effectivelyOn = library.enabled && entry.enabled
      let applyFailed = isLive && failedApplyIDs.contains(entry.id)

      return HStack(spacing: 12) {
        Button {
          editor = EditorTarget(entry: entry)
        } label: {
          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
              Text(entry.name)
                .font(.body.weight(.medium))
                .foregroundStyle(
                  applyFailed ? .orange : (effectivelyOn ? optionsPearl : optionsSilver)
                )
                .lineLimit(2)
              if applyFailed {
                Image(systemName: "exclamationmark.triangle.fill")
                  .font(.caption2)
                  .foregroundStyle(.orange)
              }
            }
            Text("\(entry.format.title(for: platform)) · \(firstLine)\(extra)")
              .font(.caption.monospaced())
              .foregroundStyle(optionsSilver.opacity(0.85))
              .lineLimit(1)
              .truncationMode(.tail)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Edit \(entry.name)")

        Toggle(
          entry.name,
          isOn: Binding(
            get: { entry.enabled },
            set: { enabled in
              guard let idx = library.entries.firstIndex(where: { $0.id == entry.id }) else {
                return
              }
              library.entries[idx].enabled = enabled
              persistCheats()
            }
          )
        )
        .labelsHidden()
        .opacity(library.enabled ? 1 : 0.45)
        .accessibilityIdentifier("cheat.toggle.\(entry.id.uuidString)")
      }
      .padding(.vertical, 2)
    }

    private func priorEntries(before target: CheatEntry?) -> [CheatEntry] {
      guard let target, let index = library.entries.firstIndex(where: { $0.id == target.id }) else {
        return library.entries
      }
      return Array(library.entries.prefix(index))
    }

    private func reloadCheats() {
      guard let store else { return }
      do {
        library = try store.load()
        loadError = nil
      } catch {
        loadError = error.localizedDescription
      }
    }

    private func upsertCheat(_ entry: CheatEntry) {
      let wasEmpty = library.entries.isEmpty
      if let index = library.entries.firstIndex(where: { $0.id == entry.id }) {
        library.entries[index] = entry
      } else {
        library.entries.append(entry)
        if wasEmpty && entry.enabled {
          library.enabled = true
        }
      }
      persistCheats()
    }

    private func deleteCheat(id: UUID) {
      library.entries.removeAll { $0.id == id }
      persistCheats()
    }

    private func deleteCheats(at offsets: IndexSet) {
      library.entries.remove(atOffsets: offsets)
      persistCheats()
    }

    private func moveCheats(from source: IndexSet, to destination: Int) {
      library.entries.move(fromOffsets: source, toOffset: destination)
      persistCheats()
    }

    private func persistCheats() {
      guard let store else { return }
      do {
        try store.save(library)
        if isLive {
          let report = CheatStore.applyToActiveCoreDetailed(library)
          failedApplyIDs = Set(report.failedIDs)
        } else {
          failedApplyIDs = []
        }
      } catch {
        saveError = error.localizedDescription
      }
    }

    private func finish() {
      if let onClose {
        onClose()
      } else {
        dismiss()
      }
    }
  }

  private struct CheatEditorSheet: View {
    let platform: CheatPlatform
    let existing: CheatEntry?
    let fallbackNumber: Int
    let priorEntries: [CheatEntry]
    let onSave: (CheatEntry) -> Void
    let onDelete: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var format: CheatFormat
    @State private var code: String
    @State private var enabled: Bool
    @State private var validationError: String?

    init(
      platform: CheatPlatform,
      existing: CheatEntry?,
      fallbackNumber: Int,
      priorEntries: [CheatEntry],
      onSave: @escaping (CheatEntry) -> Void,
      onDelete: (() -> Void)?
    ) {
      self.platform = platform
      self.existing = existing
      self.fallbackNumber = fallbackNumber
      self.priorEntries = priorEntries
      self.onSave = onSave
      self.onDelete = onDelete
      _name = State(initialValue: existing?.name ?? "")
      let initialFormat = existing?.format ?? .auto
      _format = State(
        initialValue: platform.supportedFormats.contains(initialFormat) ? initialFormat : .auto)
      _code = State(initialValue: existing?.code ?? "")
      _enabled = State(initialValue: existing?.enabled ?? true)
    }

    private var rowSurface: Color { Color.white.opacity(0.075) }

    var body: some View {
      NavigationStack {
        ZStack {
          LinearGradient(
            colors: [
              Color(red: 0.21, green: 0.168, blue: 0.355),
              Color(red: 0.066, green: 0.058, blue: 0.117),
              Color(red: 0.041, green: 0.039, blue: 0.082),
            ],
            startPoint: .topTrailing,
            endPoint: .bottomLeading
          )
          .ignoresSafeArea()

          Form {
            Section {
              TextField("e.g. Infinite Rare Candies", text: $name)
                .textInputAutocapitalization(.words)
                .accessibilityIdentifier("cheat.editor.name")
                .listRowBackground(rowSurface)

              Picker("Format", selection: $format) {
                ForEach(platform.supportedFormats) { option in
                  Text(option.title(for: platform)).tag(option)
                }
              }
              .onChange(of: format) { _, _ in validationError = nil }
              .accessibilityIdentifier("cheat.editor.format")
              .listRowBackground(rowSurface)

              Toggle("Enabled", isOn: $enabled)
                .accessibilityIdentifier("cheat.editor.enabled")
                .listRowBackground(rowSurface)
            } header: {
              Text("Details")
            }

            Section {
              ZStack(alignment: .topLeading) {
                if code.isEmpty {
                  Text(format.example(for: platform))
                    .font(.system(size: 15, design: .monospaced))
                    .foregroundStyle(optionsSilver.opacity(0.45))
                    .padding(.top, 8)
                    .padding(.leading, 5)
                    .allowsHitTesting(false)
                }
                TextEditor(text: $code)
                  .font(.system(size: 15, design: .monospaced))
                  .textInputAutocapitalization(.characters)
                  .autocorrectionDisabled()
                  .scrollContentBackground(.hidden)
                  .frame(minHeight: 120)
                  .onChange(of: code) { _, _ in validationError = nil }
                  .accessibilityLabel("Cheat code")
                  .accessibilityIdentifier("cheat.editor.code")
              }
              .listRowBackground(rowSurface)

              if let validationError {
                Label(validationError, systemImage: "exclamationmark.circle")
                  .font(.footnote)
                  .foregroundStyle(.orange)
                  .listRowBackground(rowSurface)
              }
            } header: {
              HStack {
                Text("Code")
                Spacer()
                Button("Paste") {
                  if let pasted = UIPasteboard.general.string, !pasted.isEmpty {
                    code = pasted
                    validationError = nil
                  }
                }
                .font(.caption.weight(.semibold))
                .textCase(nil)
              }
            } footer: {
              Text(
                platform.isGBA
                  ? "Enter one code per line. Supports GameShark / Action Replay (XXXXXXXX YYYYYYYY), CodeBreaker (XXXXXXXX YYYY), and Raw (XXXXXXXX:YYYY)."
                  : "Enter one code per line. Supports GameShark (XXXXXXXX) and Game Genie (XXX-XXX-XXX)."
              )
              .foregroundStyle(optionsSilver)
            }

            if let onDelete {
              Section {
                Button("Delete Cheat", role: .destructive) {
                  onDelete()
                  dismiss()
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .listRowBackground(rowSurface)
              }
            }
          }
          .scrollContentBackground(.hidden)
        }
        .navigationTitle(existing == nil ? "New Cheat" : "Edit Cheat")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") { dismiss() }
          }
          ToolbarItem(placement: .confirmationAction) {
            Button("Save") { save() }
              .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
              .accessibilityIdentifier("cheat.editor.save")
          }
        }
      }
      .foregroundStyle(optionsPearl)
      .tint(optionsMint)
      .preferredColorScheme(.dark)
    }

    private func save() {
      do {
        let normalized = try CheatStore.validate(
          rawCode: code, platform: platform, format: format, priorEntries: priorEntries)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "Cheat \(fallbackNumber)" : trimmed
        let entry = CheatEntry(
          id: existing?.id ?? UUID(),
          name: finalName,
          format: format,
          code: normalized.joined(separator: "\n"),
          enabled: enabled
        )
        onSave(entry)
        dismiss()
      } catch {
        validationError = error.localizedDescription
      }
    }
  }

  public extension UIViewController {
    /// Presents the unified Game Settings sheet (Fast Forward + Cheats) for a cartridge.
    func presentGameOptions(
      for game: Cartridge, isLive: Bool,
      delegate: UIAdaptivePresentationControllerDelegate? = nil,
      onDismiss: (() -> Void)? = nil
    ) {
      guard presentedViewController == nil else { return }
      let store: CheatStore? =
        (!game.study && !game.rescuePreview)
        ? (try? CheatStore(directory: Library.directory, digest: game.digest))
        : nil
      let platform = CheatPlatform(fileExtension: game.url.pathExtension)
      let view = GameOptionsSheet(
        title: game.title,
        platform: platform,
        store: store,
        isLive: isLive,
        onClose: onDismiss.map { callback in
          { [weak self] in
            self?.dismiss(animated: true, completion: callback)
          }
        }
      )
      let controller = UIHostingController(rootView: view)
      controller.modalPresentationStyle = .pageSheet
      controller.overrideUserInterfaceStyle = .dark
      controller.sheetPresentationController?.prefersGrabberVisible = true
      controller.presentationController?.delegate = delegate
      present(controller, animated: true)
    }
  }
#endif
