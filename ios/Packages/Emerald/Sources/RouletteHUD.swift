import UIKit

private let rowColor = [
  UIColor(white: 0.84, alpha: 1), arcadeGold, arcadeMint,
  UIColor(red: 1, green: 0.46, blue: 0.66, alpha: 1),
]
private let rowNames = ["All", "Yellow", "Green", "Pink"]

// A single transparent enamel finish sits behind every live symbol. Leave
// the original row colour, selection border and occupied state visible.
private enum RoulettePaint {
  static func draw(_ c: CGContext, frame: CGRect) {
    let r = frame.insetBy(dx: 1, dy: 1)
    let depth = min(4, r.height * 0.085)
    let radius = min(10, r.height / 3)
    func face(_ rect: CGRect) -> CGPath {
      CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
    c.saveGState()
    defer { c.restoreGState() }
    c.addPath(face(r))
    c.clip()
    c.addRect(r)
    c.addPath(face(r.offsetBy(dx: -0.5, dy: -depth)))
    c.setFillColor(CGColor(red: 0.05, green: 0.02, blue: 0.14, alpha: 0.38))
    c.fillPath(using: .evenOdd)
    c.addRect(r)
    c.addPath(face(r.offsetBy(dx: 0.5, dy: depth / 2)))
    c.setFillColor(CGColor(gray: 1, alpha: 0.36))
    c.fillPath(using: .evenOdd)
    // Two tapered bristles along the upper left, clear of the stamp.
    for i: CGFloat in [0, 1] where i == 0 || r.width >= 42 {
      let x = r.minX + 3 + i * 4
      let y = r.minY + depth * (1 + 0.65 * i)
      c.move(to: CGPoint(x: x, y: y + depth * 1.8))
      c.addQuadCurve(
        to: CGPoint(x: x + depth * (5 - i), y: y), control: CGPoint(x: x + 1, y: y - 1))
      c.addQuadCurve(to: CGPoint(x: x, y: y + depth * 1.8), control: CGPoint(x: x + 4, y: y + 1))
      c.setFillColor(CGColor(gray: 1, alpha: i == 0 ? 0.38 : 0.18))
      c.fillPath()
    }
  }
}

// Cache the engraved wheel at display scale and rotate its backing layer.
private final class SpinWheel: UIView {
  private let surface = UIView(), guest = UIImageView(), shadow = UIView()
  private var guestFrames = [Int: UIImage]()
  private let rim = UIImageView()
  private let balls = (0..<6).map { _ in UIImageView() }
  private var symbols = [UIImage]()
  private var sample: Roulette.Page?
  private var lastSize = CGSize.zero
  override init(frame: CGRect) {
    super.init(frame: frame)
    rim.layer.shadowOpacity = 0.5
    rim.layer.shadowOffset = CGSize(width: 0, height: 4)
    rim.layer.shadowRadius = 6
    addSubview(surface)
    surface.addSubview(rim)
    shadow.backgroundColor = arcadeInk.withAlphaComponent(0.42)
    shadow.isHidden = true
    surface.addSubview(shadow)
    for ball in balls {
      ball.layer.shadowOpacity = 0.63
      ball.layer.shadowOffset = CGSize(width: 0, height: 2)
      ball.layer.shadowRadius = 2
      surface.addSubview(ball)
    }
    guest.layer.magnificationFilter = .nearest
    surface.addSubview(guest)
  }
  required init?(coder: NSCoder) { fatalError() }
  private func makeWheel(_ diameter: CGFloat) -> UIImage {
    UIGraphicsImageRenderer(size: CGSize(width: diameter, height: diameter)).image { renderer in
      let context = renderer.cgContext
      RouletteDial.draw(
        context, diameter: diameter, symbols: symbols.compactMap { $0.cgImage },
        rows: rowColor.map { $0.cgColor }, ink: arcadeInk.cgColor, paper: arcadePaper.cgColor)
    }
  }
  private func makeBall(_ d: CGFloat) -> UIImage {
    UIGraphicsImageRenderer(size: CGSize(width: d, height: d)).image { renderer in
      let context = renderer.cgContext
      context.addEllipse(in: CGRect(x: 0, y: 0, width: d, height: d))
      context.clip()
      let color = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
          UIColor.white.cgColor, arcadePaper.cgColor, UIColor.lightGray.cgColor, arcadeInk.cgColor,
        ] as CFArray,
        locations: [0, 0.26, 0.73, 1])!
      let center = CGPoint(x: d * 0.36, y: d * 0.3)
      context.drawRadialGradient(
        color, startCenter: center, startRadius: 0, endCenter: center, endRadius: d * 0.78,
        options: .drawsAfterEndLocation)
    }
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    guard bounds.size != lastSize, !bounds.isEmpty, symbols.count == 4 else { return }
    lastSize = bounds.size
    surface.bounds = bounds
    surface.center = CGPoint(x: bounds.midX, y: bounds.midY)
    rim.bounds = bounds
    rim.center = CGPoint(x: bounds.midX, y: bounds.midY)
    rim.image = makeWheel(bounds.width)
    rim.layer.shadowPath = UIBezierPath(ovalIn: bounds).cgPath
    let d = bounds.width * 0.091
    let size = bounds.width * 32 / 140
    guest.bounds = CGRect(x: 0, y: 0, width: size, height: size)
    shadow.bounds = CGRect(x: 0, y: 0, width: size * 0.7, height: size * 0.28)
    shadow.layer.cornerRadius = size * 0.14
    let ball = makeBall(d)
    for chip in balls {
      chip.bounds = CGRect(x: 0, y: 0, width: d, height: d)
      chip.image = ball
    }
    if let sample { move(sample) }
  }
  func show(_ p: Roulette.Page, icons: [UIImage], guests: [Int: Data]) {
    if symbols.isEmpty && icons.count == 4 {
      symbols = icons
      setNeedsLayout()
    }
    if let tile = p.guest?.tile, guestFrames[tile] == nil, let frame = guests[tile] {
      guestFrames[tile] = arcadeImage(frame, width: 32, height: 32)
    }
    if (sample?.guest == nil) != (p.guest == nil) {
      clipsToBounds = p.guest != nil
      let scale: CGFloat = p.guest == nil ? 1 : 0.71
      UIView.animate(
        withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.26,
        delay: 0, options: [.beginFromCurrentState, .curveEaseInOut]
      ) {
        self.surface.transform = CGAffineTransform(scaleX: scale, y: scale)
      }
    }
    sample = p
    move(p)
  }
  func reset() {
    sample = nil
    symbols.removeAll()
    lastSize = .zero
    surface.layer.removeAllAnimations()
    surface.transform = .identity
    clipsToBounds = false
    guestFrames.removeAll()
    guest.image = nil
    shadow.isHidden = true
    rim.image = nil
    for chip in balls { chip.image = nil }
  }
  private func move(_ p: Roulette.Page) {
    rim.transform = CGAffineTransform(rotationAngle: p.angle)
    let scale = bounds.width / 140
    for (i, chip) in balls.enumerated() {
      let point = p.ball(i, in: bounds)
      chip.isHidden = point == nil
      if let point { chip.center = point }
    }
    guest.isHidden = p.guest == nil
    shadow.isHidden = p.guest?.shadow != true
    if let g = p.guest {
      guest.image = guestFrames[g.tile]
      guest.transform = CGAffineTransform(scaleX: g.flip ? -1 : 1, y: 1)
      guest.center = CGPoint(
        x: bounds.midX + scale * CGFloat(g.x), y: bounds.midY + scale * CGFloat(g.y))
      shadow.center = CGPoint(
        x: bounds.midX + scale * CGFloat(g.shadowX), y: bounds.midY + scale * CGFloat(g.shadowY))
    }
  }
}

private final class RouletteFallback: CornerBezel {
  private let wheel = SpinWheel()
  private var columnNames = [String]()
  private let cells = (0..<20).map { _ in UIButton(type: .custom) }
  private var keySize = CGSize.zero
  private let action = StartRow(), quit = StartRow()
  private let text = arcadeText(19, arcadeMint)
  private var symbols = [UIImage]()
  private weak var menu: Roulette?
  private var page: Roulette.Page?
  override init(frame: CGRect) {
    super.init(frame: frame)
    title.text = "ROULETTE"
    text.textAlignment = .center
    addSubview(wheel)
    for (i, cell) in cells.enumerated() {
      cell.layer.cornerRadius = 11
      cell.layer.cornerCurve = .continuous
      cell.layer.shadowOffset = CGSize(width: 0, height: 2)
      cell.layer.shadowOpacity = 0.45
      cell.layer.shadowRadius = 1
      cell.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 15, weight: .black)
      cell.tintColor = arcadePaper
      cell.setTitleColor(arcadeGold, for: .normal)
      cell.imageView?.layer.magnificationFilter = .nearest
      cell.imageView?.contentMode = .scaleAspectFit
      cell.addAction(UIAction { [weak self] _ in self?.send(.move(i)) }, for: .touchUpInside)
      addSubview(cell)
    }
    addSubview(text)
    addSubview(action)
    addSubview(quit)
    action.addAction(
      UIAction { [weak self] _ in
        guard let self, let p = page else { return }
        send(p.footer.action)
      }, for: .touchUpInside)
    quit.addAction(UIAction { [weak self] _ in self?.send(.quit) }, for: .touchUpInside)
  }
  required init?(coder: NSCoder) { fatalError() }
  private func send(_ action: Roulette.Action) {
    guard menu?.select(action) == true else { return }
    feedback.impactOccurred(intensity: action == .wager ? 0.86 : 0.42)
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    guard let p = page, !area.isEmpty else { return }
    let board = RouletteBoard(area)
    let (w, h) = (board.width, board.height)
    let origin = board.origin
    let footer = board.footer
    wheel.frame = board.dial
    let size = CGSize(width: w - 4, height: h - 4)
    if keySize != size, size.width > 4, size.height > 4 {
      keySize = size
      let image = UIGraphicsImageRenderer(size: size).image { renderer in
        RoulettePaint.draw(renderer.cgContext, frame: CGRect(origin: .zero, size: size))
      }
      for key in cells { key.setBackgroundImage(image, for: .normal) }
    }
    for (i, v) in cells.enumerated() {
      v.frame = CGRect(
        x: origin.x + CGFloat(i % 5) * w + 2, y: origin.y + CGFloat(i / 5) * h + 2,
        width: w - 4, height: h - 4)
    }
    let compact = footer < 80 && !action.isHidden
    let x = compact ? area.minX + area.width * (p.phase == WheelReplay ? 0.33 : 0.5) : area.minX
    let count: CGFloat = p.phase == WheelReplay ? 2 : 1
    let cw = min(230, (area.maxX - x) / count)
    let start = (x + area.maxX - count * cw) / 2
    text.frame = CGRect(
      x: area.minX, y: area.maxY - footer, width: compact ? x - area.minX : area.width,
      height: compact || action.isHidden ? footer : 30)
    action.frame = CGRect(x: start, y: area.maxY - 49, width: cw, height: 49)
    quit.frame = action.frame.offsetBy(dx: cw, dy: 0)
  }
  func update(_ current: Roulette?) {
    menu = current
    guard let current, let p = current.page else {
      if page != nil {
        wheel.reset()
        symbols.removeAll()
      }
      page = nil
      isHidden = true
      return
    }
    let old = page
    page = p
    isHidden = false
    if old == nil { columnNames = ["row"] + current.symbolNames }
    let refresh = symbols.count != 4
    if refresh, current.art.count == 4 {
      symbols = (0..<4).compactMap { index in
        guard let data = current.art[index],
          let image = arcadeImage(data, width: 16, height: 16)?.cgImage
        else {
          return nil
        }
        return UIImage(cgImage: image, scale: 0.64, orientation: .up)
      }
    }
    wheel.show(p, icons: symbols, guests: current.guests)
    guard
      refresh || old?.phase != p.phase || old?.cell != p.cell || old?.choice != p.choice
        || old?.credit != p.credit || old?.occupied != p.occupied || old?.multiplier != p.multiplier
        || old?.balls != p.balls || old?.ready != p.ready
    else { return }
    ledger.text = "\(p.balls)/6    ·    \(p.credit.formatted()) C"
    ledger.accessibilityLabel = "\(p.balls) of 6 balls, \(p.credit) coins"
    for (i, v) in cells.enumerated() {
      let row = i / 5
      let col = i % 5
      let spent = p.occupied & (1 << i) != 0
      let lit = i > 0 && p.selected(i)
      let highlighted = i == p.landed && spent && p.phase != WheelBet
      v.backgroundColor =
        i == 0 ? arcadeInk : rowColor[row].withAlphaComponent(spent ? 0.32 : lit ? 1 : 0.80)
      v.layer.borderWidth = highlighted || lit ? 3 : 1
      v.layer.borderColor = (highlighted ? arcadeGold : lit ? arcadePaper : arcadeInk).cgColor
      let icon: UIImage?
      if i == 0 {
        icon = nil
      } else if spent {
        icon = UIImage(systemName: "circle.inset.filled")
      } else if col == 0 {
        icon = UIImage(systemName: "arrow.right.to.line.compact")
      } else {
        icon = symbols.count == 4 ? symbols[col - 1] : nil
      }
      v.tintColor = spent ? arcadePaper : arcadeInk
      v.setImage(icon, for: .normal)
      v.setTitle(i == 0 ? "×\(p.multiplier)" : nil, for: .normal)
      v.isUserInteractionEnabled = p.enabled(.move(i))
      v.accessibilityLabel =
        i == 0 ? "Multiplier \(p.multiplier)" : "\(rowNames[row]) \(columnNames[col])"
      v.accessibilityValue = spent ? "Occupied" : lit ? "Selected" : nil
    }
    let (message, key) = p.footer
    text.text = message
    if p.phase == WheelLand && old?.phase != WheelLand { feedback.impactOccurred(intensity: 0.83) }
    let yes = key == .play
    let bet = key == .wager
    action.isHidden = !yes && !bet && !p.enabled(.next)
    quit.isHidden = !yes
    action.configure(
      title: yes ? "Yes" : bet ? "Bet \(p.wager)" : "Continue",
      symbol: yes ? "checkmark" : bet ? "circle.circle.fill" : "chevron.right",
      selected: p.choice <= 0)
    action.isEnabled = p.enabled(key)
    action.alpha = action.isEnabled ? 1 : 0.44
    quit.configure(title: "No", symbol: "arrow.uturn.backward", selected: p.choice == 1)
    quit.isEnabled = p.enabled(.quit)
    setNeedsLayout()
  }
}

/// The roulette table fills the screen and is its own interface. A tap on a field of the board moves
/// the cartridge's cursor there; the red key on the cloth places the wager and spins.
final class RouletteHUD: UIView {
  private var unavailable = false
  private let fallback = RouletteFallback()
  private let canvas = ArcadeCanvas(), note = ArcadeNote(), spin = UIButton(type: .custom)
  private let cells = (0..<20).map { _ in UIButton(type: .custom) }
  private let guest = UIImageView(), shadow = UIView()
  private var guests = [Int: UIImage]()
  private let feedback = UIImpactFeedbackGenerator(style: .rigid),
    soft = UIImpactFeedbackGenerator(style: .soft)
  private weak var menu: Roulette?
  private var page: Roulette.Page?
  private var scene: ArcadeWheel?, started = false, shown = 0, seat: CGRect?
  private var area = CGRect.zero

  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    clipsToBounds = true
    backgroundColor = .black
    addSubview(canvas)
    shadow.backgroundColor = UIColor(white: 0, alpha: 0.4)
    shadow.isUserInteractionEnabled = false
    addSubview(shadow)
    guest.layer.magnificationFilter = .nearest
    addSubview(guest)
    for (i, cell) in cells.enumerated() where i > 0 {
      cell.addAction(UIAction { [weak self] _ in self?.send(.move(i)) }, for: .touchDown)
      addSubview(cell)
    }
    spin.accessibilityLabel = "Spin"
    spin.addAction(UIAction { [weak self] _ in self?.send(.wager) }, for: .touchDown)
    addSubview(spin)
    addSubview(note)
    addSubview(fallback)
  }
  required init?(coder: NSCoder) { fatalError() }
  private func send(_ action: Roulette.Action) {
    guard menu?.select(action) == true else { return }
    feedback.impactOccurred(intensity: action == .wager ? 0.9 : 0.42)
  }
  func arrange(_ layout: Layout, available: CGRect) {
    frame =
      layout.mode == .book || layout.mode == .table
      ? layout.screen : superview?.bounds ?? layout.screen
    fallback.arrange(layout, available: available)
    fallback.frame = fallback.frame.offsetBy(dx: -frame.minX, dy: -frame.minY)
    canvas.frame = bounds
    canvas.fit(traitCollection.displayScale)
    area = available.offsetBy(dx: -frame.minX, dy: -frame.minY)
    setNeedsLayout()
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    note.place(in: area)
  }
  private func put(_ v: UIView, _ spot: (CGPoint, CGSize), least: CGFloat = 0) {
    let w = max(least, spot.1.width * bounds.width)
    let h = max(least, spot.1.height * bounds.height)
    v.frame = CGRect(
      x: spot.0.x * bounds.width - w / 2, y: spot.0.y * bounds.height - h / 2, width: w, height: h)
  }
  func update(_ current: Roulette?) {
    menu = current
    guard let current, let p = current.page else {
      guard page != nil || started else { return }
      isHidden = true
      page = nil
      fallback.update(nil)
      unavailable = false
      started = false
      scene = nil
      guests = [:]
      return
    }
    let old = page
    if old == nil {
      let names = ["row"] + current.symbolNames
      for (i, cell) in cells.enumerated() where i > 0 {
        cell.accessibilityLabel = "\(rowNames[i / 5]) \(names[i % 5])"
      }
    }
    page = p
    isHidden = false
    // A checkpoint can begin directly at the controls.
    if old == nil { ArcadeStage.warm() }
    if !unavailable, !UIAccessibility.isReduceMotionEnabled, scene == nil,
      let stage = ArcadeStage.ready
    {
      canvas.surface.device = stage.device
      scene = ArcadeWheel(stage)
      if scene == nil {
        unavailable = true
        NSLog("Arcade: no table")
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
      guard let drawable = canvas.surface.nextDrawable() else {
        useFallback()
        return
      }
      guard scene.draw(p, picture: gameVideo(), into: drawable.texture, showing: drawable) else {
        unavailable = true
        useFallback()
        return
      }
      #if targetEnvironment(macCatalyst) && !EMERALD_PACKAGE
        if MacTuning.interactive {
          MacTuning.secondary = { [weak self, weak scene] in
            guard let self, !self.isHidden, let scene, self.scene === scene,
              let buffer = self.canvas.surface.nextDrawable()
            else { return }
            _ = scene.draw(p, picture: gameVideo(), into: buffer.texture, showing: buffer)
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
      for (i, cell) in cells.enumerated() where i > 0 { put(cell, scene.spot(.cell(i))) }
      put(spin, scene.spot(.spin), least: 44)
      if let g = p.guest {
        // A rare visitor to the wheel, in the cartridge's own drawing.
        if guests[g.tile] == nil, let data = current.guests[g.tile] {
          guests[g.tile] = arcadeImage(data, width: 32, height: 32)
        }
        guest.image = guests[g.tile]
        guest.transform = .identity
        put(guest, scene.spot(.wheel(Float(g.x), Float(g.y))))
        guest.transform = CGAffineTransform(scaleX: g.flip ? -1 : 1, y: 1)
        put(shadow, scene.spot(.wheel(Float(g.shadowX), Float(g.shadowY))))
        shadow.frame = shadow.frame.insetBy(
          dx: shadow.frame.width * 0.15, dy: shadow.frame.height * 0.36)
        shadow.layer.cornerRadius = shadow.frame.height / 2
      }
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
    guest.isHidden = p.guest == nil
    shadow.isHidden = p.guest?.shadow != true
    for (i, cell) in cells.enumerated() where i > 0 {
      cell.isEnabled = p.enabled(.move(i))
      cell.isHidden = p.phase != WheelBet
      cell.accessibilityValue =
        p.occupied & (1 << i) != 0 ? "Occupied" : p.selected(i) ? "Selected" : nil
    }
    spin.isEnabled = p.enabled(.wager)
    spin.isHidden = p.phase != WheelBet
    spin.accessibilityValue = "\(p.wager) coins, times \(p.multiplier)"
    let text: String?
    switch p.phase {
    case WheelReplay, WheelGuide, WheelHit, WheelMiss, WheelReset, WheelPay, WheelEmpty:
      text = p.footer.message
    default: text = nil
    }
    let asks = p.phase == WheelReplay
    note.show(
      text, asks ? ["Yes", "No"] : text != nil && p.enabled(.next) ? ["Continue"] : [],
      chosen: p.choice, enabled: p.ready
    ) { [weak self] i in
      self?.send(asks ? (i == 0 ? .play : .quit) : .next)
    }
    if p.phase == WheelLand && old?.phase != WheelLand { soft.impactOccurred(intensity: 0.9) }
    if shown == 1 || old?.credit != p.credit || old?.balls != p.balls || old == nil {
      canvas.isAccessibilityElement = true
      canvas.accessibilityLabel = "Roulette. \(p.balls) of 6 balls, \(p.credit) coins"
    }
  }
}
