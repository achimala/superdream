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
      self?.accessibilityValue = offered ? I18n.ui("App update available") : nil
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

@MainActor private final class LanguageSettingsModel: ObservableObject {
  @Published var selectedCode: String
  @Published var packs: [I18n.PackInfo]
  @Published var statusMessage: String?
  @Published var isError = false
  private var cancellable: AnyCancellable?

  init() {
    selectedCode = I18n.shared.selectedCode
    packs = I18n.shared.availablePacks
    cancellable = NotificationCenter.default
      .publisher(for: I18n.didChangeNotification)
      .receive(on: RunLoop.main)
      .sink { [weak self] _ in
        self?.selectedCode = I18n.shared.selectedCode
        self?.packs = I18n.shared.availablePacks
      }
  }

  func select(_ code: String) {
    I18n.shared.setLanguage(code)
    selectedCode = I18n.shared.selectedCode
    packs = I18n.shared.availablePacks
    statusMessage = nil
    isError = false
  }

  func importFile(_ url: URL) {
    do {
      let info = try I18n.shared.importPack(from: url)
      selectedCode = I18n.shared.selectedCode
      packs = I18n.shared.availablePacks
      statusMessage = "\(I18n.ui("Imported language pack")): \(info.nativeName) (\(info.code))"
      isError = false
    } catch {
      statusMessage = error.localizedDescription
      isError = true
    }
  }

  func removePack(_ code: String) {
    I18n.shared.removeExternalPack(code)
    selectedCode = I18n.shared.selectedCode
    packs = I18n.shared.availablePacks
    statusMessage = nil
    isError = false
  }
}

private struct AppSettings: View {
  @ObservedObject var updates: AppUpdates
  @StateObject private var language = LanguageSettingsModel()
  @State private var showingImporter = false
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker(
            I18n.ui("Display language"),
            selection: Binding(
              get: { language.selectedCode },
              set: { language.select($0) })
          ) {
            Text(I18n.ui("Follow System")).tag("auto")
            ForEach(language.packs) { pack in
              Text(pack.isExternal ? "\(pack.nativeName) (\(I18n.ui("Custom")))" : pack.nativeName)
                .tag(pack.code)
            }
          }
          Button {
            showingImporter = true
          } label: {
            Label(I18n.ui("Import language pack (.json)"), systemImage: "globe.badge.chevron.backward")
          }
          let external = language.packs.filter(\.isExternal)
          ForEach(external) { pack in
            HStack {
              VStack(alignment: .leading, spacing: 2) {
                Text(pack.nativeName)
                Text(pack.code).font(.caption).foregroundStyle(.secondary)
              }
              Spacer()
              Button(role: .destructive) {
                language.removePack(pack.code)
              } label: {
                Text(I18n.ui("Remove"))
              }
              .buttonStyle(.borderless)
            }
          }
          if let msg = language.statusMessage {
            Text(msg)
              .font(.footnote)
              .foregroundStyle(language.isError ? .red : .mint)
          }
        } header: {
          Text(I18n.ui("Language"))
        } footer: {
          Text(
            I18n.ui(
              "Applies external .json language packs to the console interface and subscribing game packages without modifying cartridges."
            )
          )
        }
        if let release = updates.release {
          Section {
            Label(
              "\(I18n.ui("Version")) \(release.version.description) \(I18n.ui("available"))",
              systemImage: "arrow.up.circle.fill"
            )
            .font(.headline)
            .foregroundStyle(.mint)
            Text(verbatim: release.notes)
              .fixedSize(horizontal: false, vertical: true)
              .textSelection(.enabled)
            Link(destination: release.page) {
              Label(I18n.ui("Get Update"), systemImage: "arrow.up.right.square")
            }
            DisclosureGroup(I18n.ui("Update instructions")) {
              if updates.channel == .ipa {
                Text(
                  I18n.ui(
                    "Download the new IPA on your computer. Keep the app installed and sideload over it with the same Apple Account and bundle identifier to keep your games and saves."
                  )
                )
              } else {
                Text(
                  I18n.ui(
                    "Open the release on your Mac and unzip its source. Run ./setup, then open the project in Xcode."
                  )
                )
                Text(
                  I18n.ui(
                    "Keep the app installed. Choose the same team and bundle identifier, then run it on this iPhone to keep your games and saves."
                  )
                )
              }
            }
            if updates.badge {
              Button(I18n.ui("Remind Me Later")) {
                updates.remindLater()
                dismiss()
              }
            }
          } header: {
            Text(I18n.ui("What’s new"))
          } footer: {
            if !updates.badge {
              Text(I18n.ui("These notes stay here. The badge will return for a newer version."))
            }
          }
        }
        if updates.canCheck {
          Section {
            Toggle(
              I18n.ui("Check automatically"),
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
                Text(I18n.ui("Check for Updates"))
                Spacer()
                if updates.status == .checking { ProgressView() }
              }
            }
            .disabled(updates.status == .checking)
            if updates.status == .unavailable {
              Text(I18n.ui("Couldn’t check GitHub. Try again later."))
                .foregroundStyle(.secondary)
            } else if updates.status == .checked && updates.release == nil {
              Text(I18n.ui("You have the latest compatible version."))
                .foregroundStyle(.secondary)
            }
          } header: {
            Text(I18n.ui("App updates"))
          } footer: {
            Text(
              I18n.ui(
                "Check GitHub at launch up to once a day. A badge appears here when a stable release is available. You choose when to update."
              )
            )
          }
        }
        Section(ConsoleBrand.title) {
          if let installed = updates.installed {
            LabeledContent(I18n.ui("Version"), value: installed.description)
          }
          LabeledContent(I18n.ui("Build"), value: updates.build)
          if updates.channel == .development {
            Text(I18n.ui("Development build")).foregroundStyle(.secondary)
          }
        }
      }
      .tint(.mint)
      .navigationTitle(I18n.ui("Settings"))
      .navigationBarTitleDisplayMode(.inline)
      .fileImporter(
        isPresented: $showingImporter,
        allowedContentTypes: [.json],
        allowsMultipleSelection: false
      ) { result in
        if case .success(let urls) = result, let url = urls.first {
          language.importFile(url)
        }
      }
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button(I18n.ui("Done")) { dismiss() }
        }
      }
    }
  }
}
