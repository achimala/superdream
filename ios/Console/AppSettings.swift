import Combine
import PlatformKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The library owns this button. An update never presents itself over a game.
final class AppSettingsButton: UIButton {
  private var subscription: AnyCancellable?

  override init(frame: CGRect) {
    super.init(frame: frame)
    let dot = UIView(frame: CGRect(x: 32, y: 2, width: 12, height: 12))
    dot.backgroundColor = .systemMint
    dot.isUserInteractionEnabled = false
    dot.layer.cornerRadius = 6
    dot.layer.borderWidth = 1.5
    dot.layer.borderColor = UIColor(red: 0.14, green: 0.10, blue: 0.24, alpha: 1).cgColor
    addSubview(dot)
    accessibilityIdentifier = "Settings"
    subscription = AppUpdates.shared.$badge.sink { [weak self] offered in
      dot.isHidden = !offered
      self?.accessibilityValue = offered ? "App update available" : nil
    }
  }

  required init?(coder: NSCoder) { fatalError() }

  func open(from owner: UIViewController) {
    guard owner.presentedViewController == nil else { return }
    let sheet = UIHostingController(rootView: AppSettings(updates: AppUpdates.shared))
    sheet.overrideUserInterfaceStyle = .dark
    sheet.sheetPresentationController?.prefersGrabberVisible = true
    owner.present(sheet, animated: true)
  }
}

@MainActor private final class CloudSyncModel: ObservableObject {
  @Published var folderName: String?
  @Published var status: String?
  @Published var syncing = false
  @Published var isError = false
  private var cancellable: AnyCancellable?

  init() {
    refresh()
    cancellable = NotificationCenter.default
      .publisher(for: CloudSaveSync.didChangeNotification)
      .receive(on: RunLoop.main)
      .sink { [weak self] _ in self?.refresh() }
  }

  func refresh() {
    folderName = CloudSaveSync.shared.folderName
    status = CloudSaveSync.shared.lastSummary
  }

  func selectFolder(_ url: URL) {
    do {
      try CloudSaveSync.shared.configureFolder(url)
      isError = false
      syncNow()
    } catch {
      status = error.localizedDescription
      isError = true
    }
  }

  func syncNow() {
    guard !syncing else { return }
    syncing = true
    isError = false
    let dir = Library.directory
    Task.detached(priority: .userInitiated) {
      let summary = CloudSaveSync.shared.syncAll(localDir: dir)
      await MainActor.run {
        self.syncing = false
        self.folderName = CloudSaveSync.shared.folderName
        self.status = CloudSaveSync.shared.lastSummary ?? summary.message
      }
    }
  }

  func disconnect() {
    CloudSaveSync.shared.disconnect()
    folderName = nil
    status = nil
    isError = false
  }
}

private struct AppSettings: View {
  @ObservedObject var updates: AppUpdates
  @StateObject private var cloudSync = CloudSyncModel()
  @State private var showingSyncFolderPicker = false
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        Section {
          if let folder = cloudSync.folderName {
            LabeledContent("Sync folder", value: folder)
            Button {
              cloudSync.syncNow()
            } label: {
              HStack {
                Label("Sync now", systemImage: "arrow.triangle.2.circlepath.icloud")
                Spacer()
                if cloudSync.syncing { ProgressView() }
              }
            }
            .disabled(cloudSync.syncing)
            Button {
              showingSyncFolderPicker = true
            } label: {
              Label("Change sync folder", systemImage: "folder.badge.gearshape")
            }
            Button(role: .destructive) {
              cloudSync.disconnect()
            } label: {
              Label("Disconnect sync", systemImage: "icloud.slash")
            }
          } else {
            Button {
              showingSyncFolderPicker = true
            } label: {
              Label("Choose iCloud Drive folder", systemImage: "icloud.and.arrow.up")
            }
          }
          if let status = cloudSync.status {
            Text(status)
              .font(.footnote)
              .foregroundStyle(cloudSync.isError ? .red : .mint)
          }
        } header: {
          Text("Cloud Save Sync")
        } footer: {
          Text(
            "Pick the same iCloud Drive folder on your iPhone and iPad to automatically sync game saves and quick resume across devices (no paid developer account required)."
          )
        }
        if let release = updates.release {
          Section {
            Label(
              "Version \(release.version.description) available",
              systemImage: "arrow.up.circle.fill"
            )
            .font(.headline)
            .foregroundStyle(.mint)
            Text(verbatim: release.notes)
              .fixedSize(horizontal: false, vertical: true)
              .textSelection(.enabled)
            Link(destination: release.page) {
              Label("Get Update", systemImage: "arrow.up.right.square")
            }
            DisclosureGroup("Update instructions") {
              if updates.channel == .ipa {
                Text(
                  "Download the new IPA on your computer. Keep the app installed and sideload over it with the same Apple Account and bundle identifier to keep your games and saves."
                )
              } else {
                Text(
                  "Open the release on your Mac and unzip its source. Run ./setup, then open the project in Xcode."
                )
                Text(
                  "Keep the app installed. Choose the same team and bundle identifier, then run it on this iPhone to keep your games and saves."
                )
              }
            }
            if updates.badge {
              Button("Remind Me Later") {
                updates.remindLater()
                dismiss()
              }
            }
          } header: {
            Text("What’s new")
          } footer: {
            if !updates.badge {
              Text("These notes stay here. The badge will return for a newer version.")
            }
          }
        }
        if updates.canCheck {
          Section {
            Toggle(
              "Check automatically",
              isOn: Binding(
                get: { updates.automatic },
                set: { enabled in
                  updates.setAutomatic(enabled)
                  if enabled { Task { await updates.check() } }
                }))
            Button {
              Task { await updates.check(manual: true) }
            } label: {
              HStack {
                Text("Check for Updates")
                Spacer()
                if updates.status == .checking { ProgressView() }
              }
            }
            .disabled(updates.status == .checking)
            if updates.status == .unavailable {
              Text("Couldn’t check GitHub. Try again later.")
                .foregroundStyle(.secondary)
            } else if updates.status == .checked && updates.release == nil {
              Text("You have the latest compatible version.")
                .foregroundStyle(.secondary)
            }
          } header: {
            Text("App updates")
          } footer: {
            Text(
              "Check GitHub at launch up to once a day. A badge appears here when a stable release is available. You choose when to update."
            )
          }
        }
        Section(ConsoleBrand.title) {
          if let installed = updates.installed {
            LabeledContent("Version", value: installed.description)
          }
          LabeledContent("Build", value: updates.build)
          if updates.channel == .development {
            Text("Development build").foregroundStyle(.secondary)
          }
        }
      }
      .tint(.mint)
      .navigationTitle("Settings")
      .navigationBarTitleDisplayMode(.inline)
      .fileImporter(
        isPresented: $showingSyncFolderPicker,
        allowedContentTypes: [.folder],
        allowsMultipleSelection: false
      ) { result in
        if case .success(let urls) = result, let url = urls.first {
          cloudSync.selectFolder(url)
        }
      }
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
  }
}
