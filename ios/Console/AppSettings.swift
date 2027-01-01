import Combine
import SwiftUI
import UIKit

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

private struct AppSettings: View {
  @ObservedObject var updates: AppUpdates
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        AppIconPicker()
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
              Text(
                "Open the release on your Mac and unzip its source. Run ./setup, then open the project in Xcode."
              )
              Text(
                "Keep the app installed. Choose the same team and bundle identifier, then run it on this iPhone to keep your games and saves."
              )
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
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
  }
}

private struct AppIconPicker: View {
  private enum Icon: String, CaseIterable {
    case original = "AppIcon", sunset = "Sunset", midnight = "Midnight"

    var title: String { self == .original ? "Original" : rawValue }
  }

  // Read the compiled catalog so custom and independent builds never offer
  // an icon they don't contain. iOS represents the primary icon with nil.
  private static let primary: Icon? = {
    guard let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any],
      let base = icons["CFBundlePrimaryIcon"] as? [String: Any],
      let name = base["CFBundleIconName"] as? String, let primary = Icon(rawValue: name),
      let alternates = icons["CFBundleAlternateIcons"] as? [String: Any],
      Icon.allCases.allSatisfy({ $0 == primary || alternates[$0.rawValue] != nil })
    else { return nil }
    return primary
  }()

  @Environment(\.scenePhase) private var phase
  @Environment(\.dynamicTypeSize) private var textSize
  @State private var alternate = UIApplication.shared.alternateIconName
  @State private var pending: Icon?
  @State private var failure: String?

  var body: some View {
    if let primary = Self.primary, UIApplication.shared.supportsAlternateIcons {
      Section("App Icon") {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        layout {
          ForEach(Icon.allCases, id: \.self) { icon in
            let selected = (alternate ?? primary.rawValue) == icon.rawValue
            Button {
              guard !selected, pending == nil else { return }
              pending = icon
              Task { @MainActor in
                defer {
                  alternate = UIApplication.shared.alternateIconName
                  pending = nil
                }
                do {
                  try await UIApplication.shared.setAlternateIconName(icon == primary ? nil : icon.rawValue)
                } catch {
                  failure = error.localizedDescription
                }
              }
            } label: {
              VStack(spacing: 8) {
                Image("Preview" + icon.rawValue)
                  .resizable()
                  .frame(width: 56, height: 56)
                  .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                  .accessibilityHidden(true)
                Text(icon.title).font(.subheadline)
                if pending == icon {
                  ProgressView().controlSize(.small)
                } else {
                  Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
                }
              }
              .frame(maxWidth: .infinity)
              .padding(.vertical, 6)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(pending != nil)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("AppIcon." + icon.rawValue)
          }
        }
        .onChange(of: phase, initial: true) { _, value in
          if value == .active { alternate = UIApplication.shared.alternateIconName }
        }
        .alert("Couldn’t Change App Icon", isPresented: Binding(
          get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) {
          Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
      }
    }
  }
}
