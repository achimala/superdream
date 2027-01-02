import Combine
import PlatformKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The chosen look of the original picture, shared by every game.
/// Persisted in UserDefaults so Classic and Enhanced modes stay in sync.
@MainActor public final class PlayPreferences: ObservableObject {
  public static let shared = PlayPreferences()
  public static let didChangeNotification = Notification.Name("superdream.playPreferencesChanged")

  private enum Key {
    static let overlayID = "play.overlayID"
    static let overlayIntensity = "play.overlayIntensity"
  }

  private let defaults: UserDefaults
  private let overlayStore: RetroOverlayStore

  @Published public var overlayID: String {
    didSet {
      defaults.set(overlayID, forKey: Key.overlayID)
      notify()
    }
  }

  @Published public var overlayIntensity: Double {
    didSet {
      let clamped = max(0.25, min(1.0, overlayIntensity))
      if abs(clamped - overlayIntensity) > 0.0001 { overlayIntensity = clamped; return }
      defaults.set(overlayIntensity, forKey: Key.overlayIntensity)
      notify()
    }
  }

  @Published public private(set) var customOverlays: [RetroOverlay]

  public var allOverlays: [RetroOverlay] { RetroOverlay.builtIn + customOverlays }

  public var activeOverlay: RetroOverlay {
    allOverlays.first(where: { $0.id == overlayID }) ?? .clean
  }

  public init(defaults: UserDefaults = .standard, directory: URL = Library.directory) {
    self.defaults = defaults
    self.overlayStore = RetroOverlayStore(directory: directory)
    overlayID = defaults.string(forKey: Key.overlayID) ?? RetroOverlay.clean.id
    let storedIntensity = defaults.object(forKey: Key.overlayIntensity) as? Double ?? 0.75
    overlayIntensity = max(0.25, min(1.0, storedIntensity))
    customOverlays = overlayStore.listCustom()
  }

  @discardableResult
  public func importCustomOverlay(from url: URL) throws -> RetroOverlay {
    let item = try overlayStore.importPNG(from: url)
    customOverlays = overlayStore.listCustom()
    overlayID = item.id
    return item
  }

  public func removeCustomOverlay(id: String) throws {
    try overlayStore.remove(id: id)
    customOverlays = overlayStore.listCustom()
    if overlayID == id { overlayID = RetroOverlay.clean.id }
    notify()
  }

  private func notify() {
    NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
  }
}

/// What the pause menu needs from the running game. Classic and the enhanced
/// packages each supply their own, so this module depends on neither.
@MainActor public struct PauseActions {
  let slotKey: String
  let frame: GameFrame?
  let canUndoLoad: Bool
  let looks: Looks
  let capture: @MainActor () throws -> Data
  let restore: @MainActor (Data) throws -> Void
  let undoLoad: @MainActor () throws -> Void
  public let resume: @MainActor () -> Void

  /// How this view draws a screen look. A 3D view has none to offer. A package
  /// draws its picture in Metal, so the Game Boy look only tints it there.
  public enum Looks { case none, tinted, recolored }

  public init(
    slotKey: String, frame: GameFrame?, canUndoLoad: Bool, looks: Looks,
    capture: @escaping @MainActor () throws -> Data,
    restore: @escaping @MainActor (Data) throws -> Void,
    undoLoad: @escaping @MainActor () throws -> Void,
    resume: @escaping @MainActor () -> Void
  ) {
    self.slotKey = slotKey
    self.frame = frame
    self.canUndoLoad = canUndoLoad
    self.looks = looks
    self.capture = capture
    self.restore = restore
    self.undoLoad = undoLoad
    self.resume = resume
  }
}

/// Opens the pause menu. On a photographed case it is a photograph of its own round
/// key, with the mark printed on.
public final class PauseKey: UIButton {
  public var pause: (() -> Void)?
  /// False when the case has no room for the key, or its photographs are still loading.
  public private(set) var seated = false
  private var cap: KeyCap?
  private let photo = UIImageView(), mark = UIImageView()
  private let haptic = UIImpactFeedbackGenerator(style: .light)

  public init() {
    super.init(frame: .zero)
    isOpaque = false
    contentMode = .redraw
    mark.contentMode = .center
    for view in [photo, mark] { addSubview(view) }
    accessibilityIdentifier = "Pause"
    accessibilityLabel = "Pause"
    accessibilityHint = "Opens save states and screen looks"
    addAction(
      UIAction { [weak self] _ in self?.haptic.impactOccurred(intensity: 0.72) }, for: .touchDown)
    addAction(UIAction { [weak self] _ in self?.pause?() }, for: .touchUpInside)
  }
  required init?(coder: NSCoder) { fatalError() }

  /// `keys` holds the touch area of every other key on the case. With a `plan`, the key
  /// waits for the photographs of `shell`; arrange it again when they are ready.
  public func arrange(
    in bounds: CGRect, safe: UIEdgeInsets, screen: CGRect, division: CGRect?,
    keys: [String: CGRect], plan: DeckPlan? = nil, shell: DeckShell? = nil
  ) {
    cap = plan.flatMap { plan in shell.flatMap { KeyCap(plan, $0) } }
    seated = false
    isHidden = true
    if let plan, plan.form.patches["blank"] != nil, cap == nil { return }
    let usable = bounds.inset(by: safe)
    let taken = Array(keys.values) + [screen] + (division.map { [$0] } ?? [])
    let full = CGSize(width: 44, height: 44)
    // A landscape phone leaves a slightly narrower strip on each side of its screen.
    let slim = CGSize(width: 38, height: 44)
    var choices = [full, slim].map { ($0, Self.places($0, usable, screen, keys)) }
    if let plan, let cap {
      let whole = CGSize(width: max(44, cap.width), height: max(44, cap.width))
      choices.insert(
        (whole, Self.beside(plan, cap) + Self.places(whole, usable, screen, keys)), at: 0)
    }
    choices.append((full, Self.anywhere(full, usable)))
    for (size, places) in choices {
      let place = places.first { p in
        let box = CGRect(
          x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height)
        return usable.insetBy(dx: -0.5, dy: -0.5).contains(box)
          && !taken.contains { $0.insetBy(dx: 0.5, dy: 0.5).intersects(box) }
      }
      guard let place else { continue }
      self.bounds.size = size
      center = place
      seated = true
      isHidden = false
      refresh()
      return
    }
  }

  /// In line with the library and 3D keys, or else below the library key.
  private static func beside(_ plan: DeckPlan, _ cap: KeyCap) -> [CGPoint] {
    guard let library = plan.form.keys["library"]?.at, let flip = plan.form.keys["flip"]?.at,
      abs(library[1] - flip[1]) < 1
    else { return [] }
    // A third of the way leaves the same gap again for one more key.
    let step = min((flip[0] - library[0]) / 3, cap.width * 1.45)
    return [CGPoint(x: library[0] + step, y: library[1])]
      + [1.35, 1.2].map { CGPoint(x: library[0], y: library[1] + cap.width * $0) }
  }

  /// Best first: by the library key, by Select, then in the margins.
  private static func places(
    _ size: CGSize, _ usable: CGRect, _ screen: CGRect, _ keys: [String: CGRect]
  ) -> [CGPoint] {
    var places = [CGPoint]()
    if let library = keys["library"] {
      places.append(CGPoint(x: library.midX + 62, y: library.midY))
      if library.maxX < screen.minX {
        places.append(CGPoint(x: (library.maxX + screen.minX) / 2, y: library.midY))
      }
    }
    if let select = keys["select"] {
      places.append(CGPoint(x: select.midX, y: select.maxY + size.height / 2 + 2))
      places.append(CGPoint(x: select.midX, y: select.minY - size.height / 2 - 2))
    }
    places.append(CGPoint(x: screen.midX, y: (usable.minY + screen.minY) / 2))
    places.append(CGPoint(x: screen.midX, y: (screen.maxY + usable.maxY) / 2))
    return places
  }

  private static func anywhere(_ size: CGSize, _ usable: CGRect) -> [CGPoint] {
    let area = usable.insetBy(dx: size.width / 2, dy: size.height / 2)
    guard !area.isNull else { return [] }
    return stride(from: area.minY, through: area.maxY, by: 8).flatMap { y in
      stride(from: area.minX, through: area.maxX, by: 8).map { CGPoint(x: $0, y: y) }
    }
  }

  public override var isHighlighted: Bool {
    didSet { if isHighlighted != oldValue { refresh() } }
  }

  private func refresh() {
    photo.isHidden = cap == nil
    mark.isHidden = cap == nil
    setNeedsDisplay()
    guard let cap else { return }
    let side = isHighlighted ? cap.down : cap.rest
    let scale = min(1, (bounds.width < 44 ? bounds.width - 4 : bounds.width) / cap.width)
    photo.image = UIImage(cgImage: side.image)
    photo.frame = side.frame.applying(CGAffineTransform(scaleX: scale, y: scale))
      .offsetBy(dx: bounds.midX, dy: bounds.midY)
    mark.frame = photo.frame
    // The pale print of the other keys.
    mark.image = symbol(photo.frame.width * 0.17, 0xe0d4e5)
    mark.alpha = isHighlighted ? 0.87 : 1
  }

  private func symbol(_ size: CGFloat, _ rgb: Int) -> UIImage? {
    UIImage(
      systemName: "pause.fill",
      withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .bold))?
      .withTintColor(color(rgb), renderingMode: .alwaysOriginal)
  }

  private func color(_ rgb: Int, _ alpha: CGFloat = 1) -> UIColor {
    UIColor(
      red: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
      blue: CGFloat(rgb & 255) / 255, alpha: alpha)
  }

  /// A case without photographs draws its keys, and so this one as well.
  public override func draw(_ rect: CGRect) {
    guard cap == nil, let c = UIGraphicsGetCurrentContext() else { return }
    func disc(_ r: CGRect, _ stops: [Int]) {
      let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: stops.map { color($0).cgColor } as CFArray,
        locations: nil)!
      c.saveGState()
      c.addEllipse(in: r)
      c.clip()
      c.drawLinearGradient(
        gradient, start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY),
        options: [])
      c.restoreGState()
    }
    let side = min(36, bounds.width - 6)
    let socket = CGRect(
      x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
    disc(socket, [0x1a0b2e, 0x3c1a63, 0x8a4fc0])
    disc(socket.insetBy(dx: 2, dy: 2), [0x12081f, 0x241040])
    let cap = socket.insetBy(dx: 4, dy: 4).offsetBy(dx: 0, dy: isHighlighted ? 1 : -1)
    c.setFillColor(color(0x2c0f4c).cgColor)
    c.fillEllipse(in: cap.offsetBy(dx: 0, dy: isHighlighted ? 1 : 3))
    disc(cap, [0x8b4fc4, 0x6a33a2, 0x562687])
    c.setStrokeColor(color(0xe7caff, 0.35).cgColor)
    c.strokeEllipse(in: cap.insetBy(dx: 0.5, dy: 0.5))
    if let icon = symbol(11, 0xf5eaff) {
      icon.draw(
        at: CGPoint(x: cap.midX - icon.size.width / 2, y: cap.midY - icon.size.height / 2))
    }
  }
}

/// The case's own round key without its mark, at rest and held down. Each
/// photograph is centred on the mark and placed from the middle of the key.
private struct KeyCap {
  let rest, down: (image: CGImage, frame: CGRect)
  let width: CGFloat

  @MainActor init?(_ plan: DeckPlan, _ shell: DeckShell) {
    guard shell.name == plan.name, let at = plan.form.keys["library"]?.at else { return nil }
    func photo(_ name: String) -> (image: CGImage, frame: CGRect)? {
      guard let image = shell.photos[name], let r = plan.form.patches[name] else { return nil }
      return (image, CGRect(x: r[0] - at[0], y: r[1] - at[1], width: r[2], height: r[3]))
    }
    guard let rest = photo("blank"), let down = photo("blank-down") else { return nil }
    self.rest = rest
    self.down = down
    width = rest.frame.width * 0.82  // The rest is its shadow.
  }
}

/// Uses the same panes on a wide phone and on either side of a Duo fold.
@MainActor public final class PauseMenu: UIHostingController<PauseView>,
  UISheetPresentationControllerDelegate
{
  final class Layout: ObservableObject { @Published var fold: CGRect? }

  private let resume: @MainActor () -> Void
  private var resumed = false

  public init(_ actions: PauseActions) {
    let close = Close()
    resume = actions.resume
    super.init(
      rootView: PauseView(
        actions: actions, preferences: .shared, layout: Layout(), close: { close.action?() }))
    close.action = { [weak self] in
      guard let self else { return }
      dismiss(animated: true) { self.finish() }
    }
    overrideUserInterfaceStyle = .dark
    modalPresentationStyle = .pageSheet
    sheetPresentationController?.delegate = self
    sheetPresentationController?.prefersGrabberVisible = true
  }
  public required init?(coder: NSCoder) { fatalError() }

  private final class Close { var action: (@MainActor () -> Void)? }

  public override func viewDidLoad() {
    super.viewDidLoad()
    if #available(iOS 27.1, *) {
      view.addInteraction(UIHingeInteraction { [weak self] _, _ in self?.view.setNeedsLayout() })
    }
  }

  public override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    if #available(iOS 27.1, *) {
      let fold = view.reservedRegions(kind: .division).first.map { view.convert($0.frame, to: nil) }
      if rootView.layout.fold != fold { rootView.layout.fold = fold }
    }
  }

  public func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    finish()
  }

  /// The game checks that nothing is presented, so it resumes only after the
  /// dismissal. This covers one started from outside as well.
  public override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    if isBeingDismissed { DispatchQueue.main.async { self.finish() } }
  }

  private func finish() {
    guard !resumed else { return }
    resumed = true
    resume()
  }
}

public struct PauseView: View {
  let actions: PauseActions
  @ObservedObject var preferences: PlayPreferences
  @ObservedObject var layout: PauseMenu.Layout
  let close: @MainActor () -> Void

  private struct Failure {
    let title: String
    let detail: String
  }
  @State private var states = [SaveStateStore.Item]()
  @State private var pictures = [Int: UIImage]()
  @State private var importing = false
  @State private var deleting: SaveStateStore.Item?
  @State private var failure: Failure?
  @Environment(\.dynamicTypeSize) private var typeSize

  private let mint = Color(red: 0.49, green: 1, blue: 0.861)
  private let pearl = Color(red: 0.965, green: 0.943, blue: 1)
  private let silver = Color(red: 0.765, green: 0.746, blue: 0.86)

  private func store() throws -> SaveStateStore {
    try SaveStateStore(directory: Library.directory, slotKey: actions.slotKey)
  }

  public var body: some View {
    NavigationStack {
      GeometryReader { geo in
        let frame = geo.frame(in: .global)
        let fold = layout.fold.flatMap { frame.intersects($0) ? $0 : nil }
        let hasLooks = actions.looks != .none
        if let fold, fold.width > fold.height {
          VStack(spacing: fold.height + 16) {
            firstPane.frame(height: max(1, fold.minY - frame.minY - 8))
            secondPane
          }
        } else if fold != nil || (hasLooks && geo.size.width >= 590) {
          HStack(spacing: fold?.width ?? 0) {
            firstPane.frame(width: max(1, (fold?.minX ?? frame.midX) - frame.minX))
            secondPane
          }
        } else {
          pane {
            saves(strip: hasLooks)
            if hasLooks { looks }
          }
        }
      }
      .background {
        LinearGradient(
          colors: [
            Color(red: 0.21, green: 0.168, blue: 0.355),
            Color(red: 0.066, green: 0.058, blue: 0.117),
            Color(red: 0.041, green: 0.039, blue: 0.082),
          ], startPoint: .topTrailing, endPoint: .bottomLeading
        ).ignoresSafeArea()
      }
      .navigationTitle("Paused")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Resume") { close() }
        }
      }
    }
    .foregroundStyle(pearl)
    .tint(mint)
    .onAppear(perform: refresh)
    .fileImporter(isPresented: $importing, allowedContentTypes: [.png]) { result in
      attempt("Couldn’t import overlay") {
        try preferences.importCustomOverlay(from: result.get())
      }
    }
    .confirmationDialog(
      "Delete this save state?",
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
      titleVisibility: .visible, presenting: deleting
    ) { state in
      Button("Delete", role: .destructive) {
        attempt("Couldn’t delete save state") { try store().delete(slot: state.id) }
        refresh()
      }
      Button("Cancel", role: .cancel) {}
    } message: { state in
      Text("Saved \(Self.date(state.savedAt)). Progress saved inside the game stays.")
    }
    .alert(
      failure?.title ?? "",
      isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }),
      presenting: failure
    ) { _ in
      Button("OK", role: .cancel) {}
    } message: {
      Text($0.detail)
    }
  }

  /// Without looks to choose, the saved states take the other side of a fold.
  private var firstPane: some View {
    pane { if actions.looks == .none { saveButton } else { saves(strip: false) } }
  }

  private var secondPane: some View {
    pane { if actions.looks == .none { savedStates(strip: false) } else { looks } }
  }

  private func pane(@ViewBuilder _ content: () -> some View) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 28, content: content)
        .frame(maxWidth: 560, alignment: .leading)
        .padding(20)
        .frame(maxWidth: .infinity)
    }
    .scrollBounceBehavior(.basedOnSize)
  }

  // MARK: Save states

  private func saves(strip: Bool) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      saveButton
      savedStates(strip: strip)
    }
  }

  private var saveButton: some View {
    VStack(alignment: .leading, spacing: 16) {
      Button(action: save) {
        Text("Save state").font(.headline).frame(maxWidth: .infinity, minHeight: 24)
      }
      .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
      .foregroundStyle(Color(red: 0.04, green: 0.10, blue: 0.14))
      .accessibilityIdentifier("state.save")
      if states.isEmpty {
        Text("Save states return you to an exact moment. They’re separate from saving inside the game.")
          .font(.callout).foregroundStyle(silver)
      }
    }
  }

  @ViewBuilder private func savedStates(strip: Bool) -> some View {
    if !states.isEmpty {
      VStack(alignment: .leading, spacing: 16) {
        HStack {
          Text("Load").font(.headline).accessibilityAddTraits(.isHeader)
          Spacer()
          if actions.canUndoLoad {
            Button("Undo last load") {
              attempt("Couldn’t undo") {
                try actions.undoLoad()
                close()
              }
            }
            .foregroundStyle(mint)
            .frame(minHeight: 44)
            .accessibilityIdentifier("state.undo")
          }
        }
        .frame(minHeight: 44)
        if strip {
          // One row keeps the looks in reach however many states there are.
          ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
              ForEach(states) { tile($0).frame(width: 152) }
            }
          }
          .scrollIndicators(.hidden)
          .scrollClipDisabled()
        } else {
          LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 140), spacing: 14)], alignment: .leading, spacing: 18
          ) {
            ForEach(states) { tile($0) }
          }
        }
      }
    }
  }

  private func tile(_ state: SaveStateStore.Item) -> some View {
    let date = Self.date(state.savedAt)
    return Button {
      attempt("Couldn’t load save state") {
        try actions.restore(store().load(slot: state.id))
        close()
      }
    } label: {
      VStack(alignment: .leading, spacing: 7) {
        Group {
          if let picture = pictures[state.id] {
            Image(uiImage: picture).resizable().interpolation(.none).scaledToFit()
          } else {
            Color.black.opacity(0.4).aspectRatio(1.5, contentMode: .fit)
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        Text(date).font(.footnote).foregroundStyle(silver)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .contextMenu {
      Button("Delete", systemImage: "trash", role: .destructive) { deleting = state }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isButton)
    .accessibilityLabel("Load state from \(date)")
    .accessibilityAction(named: "Delete") { deleting = state }
    .accessibilityIdentifier("state.\(state.id)")
  }

  // MARK: Looks

  private var looks: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Screen").font(.headline).accessibilityAddTraits(.isHeader)
      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 130 : 76), spacing: 8)],
        alignment: .leading, spacing: 14
      ) {
        ForEach(preferences.allOverlays) { look($0) }
      }
      if preferences.activeOverlay.kind != .none {
        HStack(spacing: 16) {
          Text("Strength")
          Slider(value: $preferences.overlayIntensity, in: 0.25...1) { Text("Strength") }
        }
        .frame(minHeight: 44)
      }
      Button("Import transparent PNG…") { importing = true }
        .foregroundStyle(mint)
        .frame(minHeight: 44)
        .accessibilityIdentifier("look.import")
    }
  }

  private func look(_ item: RetroOverlay) -> some View {
    let chosen = preferences.activeOverlay.id == item.id
    return Button {
      preferences.overlayID = item.id
    } label: {
      VStack(spacing: 6) {
        LookSample(
          look: item, strength: preferences.overlayIntensity, frame: actions.frame,
          recolored: actions.looks == .recolored)
          .aspectRatio(1.5, contentMode: .fit)
          .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
          .padding(4)
          .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .strokeBorder(mint, lineWidth: chosen ? 2 : 0)
          }
        Text(item.name).font(.footnote.weight(chosen ? .semibold : .regular))
          .foregroundStyle(chosen ? pearl : silver).lineLimit(1).truncationMode(.middle)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .contextMenu {
      if item.isCustom {
        Button("Delete", systemImage: "trash", role: .destructive) {
          attempt("Couldn’t delete overlay") { try preferences.removeCustomOverlay(id: item.id) }
        }
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(item.name)
    .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
    .accessibilityIdentifier("look.\(item.id)")
  }

  // MARK: Actions

  private static func date(_ date: Date) -> String {
    let format = DateFormatter()
    format.dateStyle = .medium
    format.timeStyle = .short
    format.doesRelativeDateFormatting = true
    return format.string(from: date)
  }

  private func attempt(_ title: String, _ work: () throws -> Void) {
    do { try work() } catch {
      if (error as? CocoaError)?.code == .userCancelled { return }
      failure = Failure(title: title, detail: error.localizedDescription)
    }
  }

  private func refresh() {
    guard let store = try? store() else { return }
    states = store.list()
    pictures = states.reduce(into: [:]) { found, state in
      found[state.id] = store.thumbnailURL(for: state.id).flatMap { UIImage(contentsOfFile: $0.path) }
    }
  }

  private func save() {
    attempt("Couldn’t save state") {
      try store().save(actions.capture(), thumbnail: actions.frame?.image?.pngData())
      UIAccessibility.post(notification: .announcement, argument: "State saved")
    }
    withAnimation(.snappy(duration: 0.25)) { refresh() }
  }
}

/// A look over the middle of the paused picture, drawn by the same view as the game.
private struct LookSample: UIViewRepresentable {
  let look: RetroOverlay
  let strength: Double
  let frame: GameFrame?
  let recolored: Bool

  final class Sample: UIView {
    let picture = UIImageView(), overlay = RetroOverlayView()
    override init(frame: CGRect) {
      super.init(frame: frame)
      backgroundColor = .black
      isUserInteractionEnabled = false
      picture.contentMode = .scaleToFill
      picture.layer.magnificationFilter = .nearest
      addSubview(picture)
      addSubview(overlay)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
      super.layoutSubviews()
      picture.frame = bounds
      overlay.frame = bounds
    }
  }

  func makeUIView(context: Context) -> Sample { Sample() }
  func updateUIView(_ view: Sample, context: Context) {
    // An imported overlay covers the whole picture, so show all of it.
    var shown = look.isCustom ? frame : frame?.detail(60, 40)
    if recolored, look.look.monochromeDMG, let part = shown {
      shown = GameFrame(
        RetroOverlay.applyDMGPalette(to: part.pixels, intensity: strength),
        width: part.width, height: part.height)
    }
    view.picture.image = shown?.image
    view.overlay.sourceSize = CGSize(width: shown?.width ?? 60, height: shown?.height ?? 40)
    view.overlay.paletteApplied = recolored
    view.overlay.overlay = look
    view.overlay.intensity = strength
  }
}
