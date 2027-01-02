import UIKit

func arcadeImage(_ data: Data, width: Int, height: Int, opaque: Bool = false) -> UIImage? {
  guard data.count == 4 * width * height, let provider = CGDataProvider(data: data as CFData),
    let image = CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(
        rawValue: (opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  else { return nil }
  return UIImage(cgImage: image)
}

extension SlotMachine.Page {
  fileprivate var centerSymbols: String {
    let names = ["Red seven", "Blue seven", "Marill", "Lotad", "Cherries", "Lightning", "Replay"]
    let center = (0..<15).filter { marks[2 * $0 + 1] == 76 }.map { names[Int(marks[2 * $0])] }
    return center.count == 3 ? center.joined(separator: ", ") : "Spinning"
  }
  fileprivate var prompt: String? {
    switch phase {
    case 6, 7: return cartridgeText(emeraldAddress(0x085e_f734))
    case 22: return cartridgeText(emeraldAddress(0x085e_f6e9))
    case 23, 24: return cartridgeText(emeraldAddress(0x085e_f6f8))
    case 25, 26: return cartridgeText(emeraldAddress(0x085e_f710))
    default: return nil
    }
  }
}

private final class Drums: UIView {
  var page: SlotMachine.Page?
  var sprites = [Int: UIImage]()
  private let drums = SlotDrums(
    ink: arcadeInk.cgColor, paper: arcadePaper.cgColor, mint: arcadeMint.cgColor,
    gold: arcadeGold.cgColor, pink: UIColor.systemPink.cgColor)
  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    contentMode = .redraw
    isAccessibilityElement = true
    accessibilityLabel = "Reels"
  }
  required init?(coder: NSCoder) { fatalError() }

  func show(_ p: SlotMachine.Page, art: [Int: Data]) {
    if page?.marks != p.marks || page?.bet != p.bet || page?.reel != p.reel
      || page?.phase != p.phase || page?.lamps != p.lamps
    {
      setNeedsDisplay()
    }
    for (key, image) in art where sprites[key] == nil {
      sprites[key] = arcadeImage(image, width: 32, height: 32)
      setNeedsDisplay()
    }
    if p.reel != page?.reel || p.phase != page?.phase {
      accessibilityValue = p.centerSymbols
    }
    page = p
  }
  override func draw(_ rect: CGRect) {
    guard let p = page, let c = UIGraphicsGetCurrentContext() else { return }
    drums.draw(p, in: c, size: bounds.size, reduceMotion: UIAccessibility.isReduceMotionEnabled) {
      sprites[$0]?.cgImage
    }
  }
}

private final class SlotMachineFallback: CornerBezel {
  private let board = Drums(), help = SlotGuide(), bonus = ReelTime()
  private let message = arcadeText(18, arcadeMint)
  private let buttons = (0..<5).map { _ in UIButton(type: .custom) }
  private weak var model: SlotMachine?
  private var page: SlotMachine.Page?

  override init(frame: CGRect) {
    super.init(frame: frame)
    title.text = "SLOTS"
    message.textAlignment = .center
    addSubview(board)
    addSubview(message)
    addSubview(help)
    addSubview(bonus)
    for (i, v) in buttons.enumerated() {
      v.layer.cornerRadius = 14
      v.layer.cornerCurve = .continuous
      v.layer.shadowColor = UIColor.black.cgColor
      v.layer.shadowOpacity = 0.5
      v.layer.shadowRadius = 2
      v.layer.shadowOffset = CGSize(width: 0, height: 3)
      v.titleLabel?.font =
        UIFont(name: "AvenirNextCondensed-HeavyItalic", size: 21) ?? .boldSystemFont(ofSize: 18)
      v.titleLabel?.adjustsFontSizeToFitWidth = true
      v.setTitleColor(arcadePaper, for: .normal)
      v.setTitleColor(arcadeGold, for: .highlighted)
      v.addAction(
        UIAction { [weak self] _ in
          guard let self, let page, page.commands.indices.contains(i) else { return }
          self.feedback.impactOccurred(intensity: 0.6)
          self.model?.select(page.commands[i])
        }, for: .touchDown)
      addSubview(v)
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let p = page, !area.isEmpty else { return }
    let height = min(58, max(45, area.height * 0.13))
    let gap = max(64, area.height - 72 - height)
    let d = min(min(300, gap), area.width * 0.66)
    board.frame = CGRect(
      x: area.midX - d * 0.75, y: area.minY + 37 + (gap - d) / 2, width: d * 1.5, height: d)
    bonus.frame = board.frame
    help.frame = CGRect(x: area.minX, y: area.minY + 37, width: area.width, height: gap)
    message.frame = CGRect(x: area.minX, y: area.maxY - height - 33, width: area.width, height: 29)
    let n = max(1, p.commands.count)
    let w = min(n == 1 ? 300 : 180, area.width / CGFloat(n))
    for (i, v) in buttons.enumerated() {
      v.frame = CGRect(
        x: area.midX + w * (CGFloat(i) - CGFloat(n) / 2) + 2, y: area.maxY - height, width: w - 4,
        height: height - 3)
    }
  }
  func update(_ current: SlotMachine?) {
    model = current
    guard let p = current?.page else {
      isHidden = true
      page = nil
      board.page = nil
      board.sprites.removeAll()
      if !bonus.isHidden { bonus.reset() }
      return
    }
    let old = page
    if p == old { return }
    page = p
    isHidden = false
    board.show(p, art: current?.art ?? [:])
    ledger.text = "\(p.credit) C    +\(p.payout)"
    ledger.accessibilityLabel = "Credit \(p.credit), payout \(p.payout)"
    if p.phase == 8 && old?.phase != 8 { help.show(board.sprites) }
    let showingBonus = p.showingBonus
    if showingBonus {
      bonus.show(p, art: current?.poses ?? [:])
      if ((p.stage == 8 && p.awarded) || p.stage == 14) && old?.stage != p.stage {
        feedback.impactOccurred(intensity: p.stage == 8 ? 1 : 0.67)
      }
    } else if !bonus.isHidden {
      bonus.reset()
    }
    bonus.isHidden = !showingBonus
    board.isHidden = p.phase == 8 || showingBonus
    help.isHidden = p.phase != 8
    title.text =
      p.phase == 10
      ? "REEL TIME" : p.turns > 0 ? "REEL TIME  ×\(p.turns)" : "SLOTS   ·   POWER   \(p.energy)/16"
    let stop = p.reel + 1
    switch p.phase {
    case 6, 7, 22...26: message.text = p.prompt
    case 8: message.text = "PAY TABLE"
    case 10:
      if (8...13).contains(p.stage) {
        message.text = "REEL TIME   ×\(p.dial)"
      } else if p.stage >= 14 {
        message.text = "REEL TIME   ×0"
      } else {
        message.text = "POWER   \(p.energy) / 16"
      }

    case 11...13: message.text = "BET  \(p.bet)    /    REEL  \(min(3,stop))"
    case 15: message.text = p.payoutText
    default: message.text = "BET  \(p.bet)    /    \([0,1,3,5][p.bet]) LINES"
    }
    if p.phase != old?.phase && p.phase == 15 { feedback.impactOccurred(intensity: 0.92) }
    guard
      old?.phase != p.phase || old?.commands != p.commands || p.choice != old?.choice
        || p.bet != old?.bet || p.ready != old?.ready || p.reel != old?.reel
    else { return }
    for (i, v) in buttons.enumerated() {
      v.isHidden = !p.commands.indices.contains(i)
      if v.isHidden { continue }
      let key = p.commands[i]
      let selected =
        key == .stop || key == .spin || key == .payout || (p.choice >= 0 && i == p.choice)
      v.backgroundColor =
        selected
        ? UIColor(red: 0.87, green: 0.06, blue: 0.21, alpha: 1)
        : UIColor(red: 0.12, green: 0.24, blue: 0.33, alpha: 1)
      v.setTitle("  " + key.title.uppercased() + "  ", for: .normal)
      v.accessibilityLabel = key.title
      v.isEnabled = p.enabled(key)
      v.alpha = v.isEnabled ? 1 : 0.45
    }
    if old?.commands != p.commands { setNeedsLayout() }
  }
}

/// The slot machine fills the screen and is its own interface. A finger presses the buttons it can
/// see: the three stops under the reels, the bets and the lever key on the desk, Info and Quit on the foot.
final class SlotMachineHUD: UIView {
  private var unavailable = false
  private let fallback = SlotMachineFallback()
  private let canvas = ArcadeCanvas(), help = SlotGuide(), note = ArcadeNote(),
    close = UIButton(type: .custom)
  private let anywhere = UIButton(type: .custom),
    stops = (0..<3).map { _ in UIButton(type: .custom) }
  private let keys: [(SlotMachine.Key, UIButton)] = [
    SlotMachine.Key.bet, .maxBet, .spin, .info, .quit,
  ].map { ($0, UIButton(type: .custom)) }
  private let feedback = UIImpactFeedbackGenerator(style: .rigid),
    soft = UIImpactFeedbackGenerator(style: .soft)
  private weak var model: SlotMachine?
  private var page: SlotMachine.Page?
  private var scene: ArcadeSlots?, seat: CGRect?, started = false, shown = 0
  private var area = CGRect.zero
  private var sprites = [Int: UIImage]()

  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    clipsToBounds = true
    backgroundColor = .black
    addSubview(canvas)
    addSubview(anywhere)
    anywhere.addAction(
      UIAction { [weak self] _ in self?.press(self?.page?.phase == 15 ? .payout : .stop) },
      for: .touchDown)
    for (i, b) in stops.enumerated() {
      b.accessibilityLabel = "Stop reel \(i + 1)"
      b.addAction(
        UIAction { [weak self] _ in self?.press(self?.page?.phase == 15 ? .payout : .stop) },
        for: .touchDown)
      addSubview(b)
    }
    for (key, b) in keys {
      b.accessibilityLabel = key.title
      b.addAction(UIAction { [weak self] _ in self?.press(key) }, for: .touchDown)
      addSubview(b)
    }
    help.backgroundColor = UIColor(red: 0.02, green: 0.03, blue: 0.07, alpha: 0.9)
    help.layer.cornerRadius = 22
    help.layer.cornerCurve = .continuous
    addSubview(help)
    close.setTitle("Back", for: .normal)
    close.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
    close.backgroundColor = UIColor(red: 0.78, green: 0.07, blue: 0.12, alpha: 1)
    close.layer.cornerRadius = 13
    close.accessibilityLabel = "Back"
    close.addAction(UIAction { [weak self] _ in self?.press(.close) }, for: .touchUpInside)
    addSubview(close)
    addSubview(note)
    addSubview(fallback)
  }
  required init?(coder: NSCoder) { fatalError() }

  private func press(_ key: SlotMachine.Key) {
    guard page?.enabled(key) == true else { return }
    feedback.impactOccurred(intensity: key == .stop || key == .spin ? 0.9 : 0.55)
    model?.select(key)
  }
  func arrange(_ layout: Layout, available: CGRect) {
    let whole =
      layout.mode == .book || layout.mode == .table
      ? layout.screen : superview?.bounds ?? layout.screen
    frame = whole
    fallback.arrange(layout, available: available)
    fallback.frame = fallback.frame.offsetBy(dx: -frame.minX, dy: -frame.minY)
    canvas.frame = bounds
    canvas.fit(traitCollection.displayScale)
    area = available.offsetBy(dx: -frame.minX, dy: -frame.minY)
    setNeedsLayout()
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    anywhere.frame = bounds
    let w = min(area.width - 16, 640)
    let h = min(area.height - 74, 430)
    help.frame = CGRect(x: area.midX - w / 2, y: area.midY - h / 2 - 28, width: w, height: h)
    close.frame = CGRect(x: area.midX - 80, y: help.frame.maxY + 10, width: 160, height: 46)
    note.place(in: area)
  }
  /// The buttons lie where the machine shows them.
  private func reach() {
    guard let scene else { return }
    func put(_ b: UIView, _ spot: (CGPoint, CGSize)) {
      let w = max(44, spot.1.width * bounds.width)
      let h = max(44, spot.1.height * bounds.height)
      b.frame = CGRect(
        x: spot.0.x * bounds.width - w / 2, y: spot.0.y * bounds.height - h / 2, width: w, height: h
      )
    }
    for (i, b) in stops.enumerated() { put(b, scene.spot(.stop, reel: i)) }
    for (key, b) in keys { put(b, scene.spot(key)) }
  }
  // On compact screens the expanded touch areas of Quit and Spin can overlap.
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    let hit = super.hitTest(point, with: event)
    guard let hit, keys.contains(where: { $0.1 === hit }) else { return hit }
    let targets = keys.map { $0.1 }.filter { !$0.isHidden && $0.frame.contains(point) }
    return targets.min {
      hypot($0.center.x - point.x, $0.center.y - point.y)
        < hypot($1.center.x - point.x, $1.center.y - point.y)
    } ?? hit
  }
  func update(_ current: SlotMachine?) {
    model = current
    guard let current, let p = current.page else {
      guard page != nil || started else { return }
      isHidden = true
      page = nil
      fallback.update(nil)
      unavailable = false
      started = false
      sprites = [:]
      scene = nil
      return
    }
    let old = page
    page = p
    isHidden = false
    // A checkpoint can begin directly at the controls.
    if old == nil { ArcadeStage.warm() }
    if !unavailable, !UIAccessibility.isReduceMotionEnabled, scene == nil,
      let stage = ArcadeStage.ready
    {
      canvas.surface.device = stage.device
      scene = ArcadeSlots(stage)
      if scene == nil {
        unavailable = true
        NSLog("Arcade: no machine")
      }
    }
    // Keep the current controls usable during warm-up or if Metal is unavailable.
    func useFallback() {
      if ArcadeSeat.waiting { ArcadeSeat.cancel() }
      for v in subviews where v !== fallback { v.isHidden = true }
      backgroundColor = .black
      started = false
      fallback.update(current)
    }
    if !unavailable, !UIAccessibility.isReduceMotionEnabled, !bounds.isEmpty, let scene,
      scene.prepare(current.art)
    {
      if !started {
        started = true
        seat = ArcadeSeat.claim(self)
        scene.begin(from: seat)
        shown = 0
        canvas.isHidden = seat != nil
        backgroundColor = seat == nil ? .black : .clear
      }
      scene.advance(p)
      let live = !p.commands.contains(.next) && ![6, 8, 9, 22, 23, 25].contains(p.phase)
      guard let drawable = canvas.surface.nextDrawable() else {
        useFallback()
        return
      }
      guard
        scene.draw(p, picture: gameVideo(), live: live, into: drawable.texture, showing: drawable)
      else {
        unavailable = true
        useFallback()
        return
      }
      #if targetEnvironment(macCatalyst)
        if MacTuning.interactive {
          MacTuning.secondary = { [weak self, weak scene] in
            guard let self, !self.isHidden, let scene, self.scene === scene,
              let buffer = self.canvas.surface.nextDrawable()
            else { return }
            _ = scene.draw(
              p, picture: gameVideo(), live: live, into: buffer.texture, showing: buffer)
          }
        }
      #endif
      if !fallback.isHidden { fallback.update(nil) }
      shown += 1
      if shown == 3 {
        // Its first pictures have reached the layer by now.
        canvas.isHidden = false
        backgroundColor = .black
        ArcadeSeat.open()
      }
      reach()
    } else {
      if ArcadeSeat.waiting, !unavailable, !UIAccessibility.isReduceMotionEnabled,
        scene != nil || ArcadeStage.preparing
      {
        backgroundColor = .clear
        for v in subviews { v.isHidden = true }
        return
      }
      useFallback()
      return
    }
    for (key, image) in current.art where sprites[key] == nil {
      sprites[key] = arcadeImage(image, width: 32, height: 32)
    }
    let free = p.phase == 5
    for (key, b) in keys {
      b.isHidden = !free
      b.isEnabled = p.enabled(key)
    }
    if p.showingBonus, (p.stage == 8 && p.awarded) || p.stage == 14, old?.stage != p.stage {
      feedback.impactOccurred(intensity: p.stage == 8 ? 1 : 0.67)
    }
    let playing = (11...15).contains(p.phase)
    anywhere.isHidden = !playing
    anywhere.isEnabled = p.enabled(p.phase == 15 ? .payout : .stop)
    anywhere.accessibilityLabel = p.phase == 15 ? "Collect" : "Stop"
    for (i, b) in stops.enumerated() { b.isHidden = !(p.phase == 12 && p.reel == i) }
    if p.phase == 8 && (old?.phase != 8 || shown == 1) { help.show(sprites) }
    help.isHidden = p.phase != 8
    close.isEnabled = p.enabled(.close)
    close.isHidden = p.phase != 8
    note.show(
      p.prompt, p.phase == 22 ? ["Yes", "No"] : p.commands.contains(.next) ? ["Continue"] : [],
      chosen: p.choice, enabled: p.ready
    ) { [weak self] i in
      self?.press(self?.page?.phase == 22 ? (i == 0 ? .yes : .no) : .next)
    }
    if p.phase == 15 && old?.phase != 15 { feedback.impactOccurred(intensity: 1) }
    if let old, old.reel != p.reel, p.phase >= 12 { soft.impactOccurred(intensity: 0.7) }
    if old?.payout != p.payout, p.payout > 0, p.payout % 3 == 0 {
      soft.impactOccurred(intensity: 0.3)
    }
    if shown == 1 || old?.credit != p.credit || old?.payout != p.payout || old?.bet != p.bet {
      canvas.isAccessibilityElement = true
      canvas.accessibilityLabel =
        "Slot machine. Credit \(p.credit), payout \(p.payout), bet \(p.bet)"
    }
    if p.phase == 10 {
      canvas.accessibilityValue =
        p.awarded ? "REEL TIME   ×\(p.dial)" : p.stage >= 14 ? "REEL TIME   ×0" : "REEL TIME"
    } else if p.phase == 15 || p.reel == 0 {
      let result = p.centerSymbols
      canvas.accessibilityValue = p.phase == 15 ? result + ", " + p.payoutText : result
    } else {
      canvas.accessibilityValue = "Spinning"
    }
  }
}
