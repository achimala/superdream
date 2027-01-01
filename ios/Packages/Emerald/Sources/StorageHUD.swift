import UIKit

private enum PCInk {
  static let paper = UIColor(red: 1, green: 0.979, blue: 0.904, alpha: 1)
  static let night = UIColor(red: 0.035, green: 0.076, blue: 0.147, alpha: 1)
  static let mint = UIColor(red: 0.49, green: 1, blue: 0.86, alpha: 1)
  static let gold = UIColor(red: 1, green: 0.81, blue: 0.27, alpha: 1)
  static let vermilion = UIColor(red: 0.92, green: 0.095, blue: 0.24, alpha: 1)
  static let blue = UIColor(red: 0.046, green: 0.217, blue: 0.28, alpha: 1)
  static func font(_ size: CGFloat) -> UIFont {
    UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size) ?? .boldSystemFont(ofSize: size)
  }
  static func stationery(_ style: Int, onDark: Bool = false) -> UIColor {
    let hues: [CGFloat] = [
      0.077, 0.633, 0.936, 0.358, 0.486, 0.152, 0.032, 0.797, 0.462, 0.573, 0.019, 0.701,
    ]
    return UIColor(hue: hues[style], saturation: onDark ? 0.45 : 0.76,
      brightness: onDark ? 1 : 0.81, alpha: 1)
  }
  @MainActor static func label(_ size: CGFloat, color: UIColor = paper) -> UILabel {
    let l = UILabel()
    l.font = font(size)
    l.textColor = color
    l.adjustsFontSizeToFitWidth = true
    l.minimumScaleFactor = 0.57
    return l
  }
}

private final class PCRow: UIControl {
  let title = PCInk.label(22)
  private let number = PCInk.label(15, color: PCInk.mint)
  private let pointer = PCInk.label(29, color: PCInk.gold)
  private let badge = UIImageView()

  override init(frame: CGRect) {
    super.init(frame: frame)
    isAccessibilityElement = true
    contentMode = .redraw
    backgroundColor = .clear
    pointer.text = "›"
    badge.contentMode = .scaleAspectFit
    for view in [number, title, pointer, badge] { addSubview(view) }
  }
  required init?(coder: NSCoder) { fatalError() }

  func set(_ label: String, index: Int, page: StoragePage) {
    let selected = page.cursor == index
    number.text = String(format: "%02d", index + 1)
    number.textColor = selected ? PCInk.gold : PCInk.mint
    title.text = label
    pointer.isHidden = !selected
    isSelected = selected
    accessibilityLabel = label
    accessibilityIdentifier = "PC " + label
    accessibilityTraits = selected ? [.selected, .button] : .button
    accessibilityValue = nil
    badge.image = nil
    isEnabled = !page.isEgg(index)
    if page.mode == StorageInbox, page.rowIDs.indices.contains(index), index < page.labels.count - 1 {
      let paper = page.rowIDs[index] - 121
      badge.image = UIImage(systemName: selected ? "envelope.open.fill" : "envelope.fill")
      badge.tintColor = PCInk.stationery(paper, onDark: true)
    } else if page.mode == StorageRecipient, page.rowIDs.indices.contains(index),
      page.rowIDs[index] == StorageRecipientHeld {
      badge.image = UIImage(systemName: "bag.fill")
      badge.tintColor = PCInk.gold
      accessibilityValue = "Holding an item"
    } else if !isEnabled {
      accessibilityTraits.insert(.notEnabled)
      badge.image = UIImage(systemName: "nosign")
      badge.tintColor = PCInk.paper
    } else if page.cancelsMail(.row(index)) {
      badge.image = UIImage(systemName: "arrow.uturn.backward")
      badge.tintColor = selected ? PCInk.gold : PCInk.mint
    }
    number.isHidden = badge.image != nil
    setNeedsLayout()
    setNeedsDisplay()
  }

  override var isHighlighted: Bool {
    didSet {
      transform = isHighlighted ? CGAffineTransform(scaleX: 0.971, y: 0.971) : .identity
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let w = bounds.width
    let h = bounds.height
    number.frame = CGRect(x: 21, y: 0, width: 27, height: h)
    let compact = w < 235
    let inset: CGFloat = compact ? 36 : 54
    badge.frame = CGRect(x: compact ? 12 : 19, y: h/2 - 10,
      width: compact ? 17 : 23, height: 19)
    title.frame = CGRect(x: inset, y: 0, width: w - inset - (compact ? 25 : 39), height: h)
    pointer.frame = CGRect(x: w - (compact ? 23 : 35), y: -2, width: 22, height: h)
    title.font = PCInk.font(min(25, h * 0.53))
  }

  override func draw(_ rect: CGRect) {
    let w = bounds.width
    let h = bounds.height
    let p = UIBezierPath()
    p.move(to: .init(x: 10, y: 4))
    p.addLine(to: .init(x: w - 1, y: 1))
    p.addLine(to: .init(x: w - 12, y: h - 6))
    p.addQuadCurve(to: .init(x: 0, y: h - 3), controlPoint: .init(x: w * 0.68, y: h - 3))
    p.addLine(to: .init(x: 6, y: h * 0.51))
    p.addLine(to: .init(x: 2, y: h * 0.58))
    p.close()
    (isSelected ? PCInk.vermilion : PCInk.blue).setFill()
    p.fill()
    let rim = UIBezierPath()
    rim.move(to: .init(x: 4, y: h - 3))
    rim.addLine(to: .init(x: w * 0.73, y: h - 6))
    rim.addLine(to: .init(x: 5, y: h - 1))
    rim.close()
    (isSelected ? PCInk.gold : PCInk.mint.withAlphaComponent(0.29)).setFill()
    rim.fill()
  }
}

// A thirty-position box or six-position party tray. The selection follows
// the cartridge including wraparound and the flight of a carried Pokémon.
private final class PCSlot: UIControl {
  private let well = UIView(), face = UIImageView()
  let rangeHold = UILongPressGestureRecognizer()
  private let moving = UIImageView()
  private let item = UIImageView(image: UIImage(systemName: "bag.fill"))
  private let marksLabel = PCInk.label(11, color: PCInk.gold)
  private let text = PCInk.label(15)

  override init(frame: CGRect) {
    super.init(frame: frame)
    isAccessibilityElement = true
    well.layer.cornerCurve = .continuous
    face.contentMode = .scaleAspectFit
    item.contentMode = .scaleAspectFit
    item.tintColor = PCInk.gold
    item.layer.shadowColor = UIColor.black.cgColor
    item.layer.shadowRadius = 1.4
    item.layer.shadowOpacity = 0.8
    item.layer.shadowOffset = .init(width: 0, height: 1)
    marksLabel.textAlignment = .right
    marksLabel.font = .systemFont(ofSize: 10, weight: .black)
    marksLabel.layer.shadowColor = UIColor.black.cgColor
    marksLabel.layer.shadowRadius = 1
    marksLabel.layer.shadowOpacity = 1
    marksLabel.layer.shadowOffset = .init(width: 0, height: 0.5)
    text.textAlignment = .center
    rangeHold.minimumPressDuration = 0.32
    addGestureRecognizer(rangeHold)
    moving.contentMode = .scaleAspectFit
    moving.backgroundColor = PCInk.blue
    moving.layer.borderColor = PCInk.gold.cgColor
    moving.layer.borderWidth = 1.5
    for v in [well, face, item, text, marksLabel, moving] {
      v.isUserInteractionEnabled = false
      addSubview(v)
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    well.frame = bounds.insetBy(dx: 2, dy: 2)
    well.layer.cornerRadius = min(15, bounds.height * 0.2)
    let pad: CGFloat = text.isHidden ? 3 : 20
    face.frame = CGRect(x: 4, y: 4, width: bounds.width - 8, height: bounds.height - pad - 4)
    let side = min(bounds.width, bounds.height) * 0.68
    moving.frame = CGRect(x: bounds.width - side - 2, y: 1, width: side, height: side)
    moving.layer.cornerRadius = side / 2
    item.frame = CGRect(x: 4, y: 4, width: 15, height: 15)
    text.frame = CGRect(x: 6, y: bounds.height - 22, width: bounds.width - 12, height: 18)
    marksLabel.frame = CGRect(
      x: 4, y: bounds.height - pad - 12, width: bounds.width - 10, height: 11)
  }

  override var isHighlighted: Bool {
    didSet { well.alpha = isHighlighted ? 0.53 : 1 }
  }

  func set(
    _ member: StorageMember, position: Int, portrait: UIImage?, party: Bool,
    selected: Bool, grouped: Bool, carried: StorageMember?, badge: UIImage?
  ) {
    moving.image = badge
    moving.isHidden = carried == nil
    face.alpha = carried == nil ? 1 : 0.64
    let empty = member.species == 0
    let focus = selected && !isSelected
    isSelected = selected
    well.backgroundColor =
      selected
      ? PCInk.vermilion
      : (empty
        ? PCInk.night.withAlphaComponent(0.38) : PCInk.paper.withAlphaComponent(0.13))
    well.layer.borderWidth = selected || grouped ? 2.2 : 0.8
    well.layer.borderColor =
      (selected || grouped ? PCInk.gold : PCInk.mint.withAlphaComponent(0.21)).cgColor
    text.isHidden = !party
    text.text = empty ? "—" : member.name
    face.image = portrait
    item.isHidden = !member.holdingItem
    face.layer.magnificationFilter = (portrait?.size.width ?? 0) > 64 ? .linear : .nearest
    marksLabel.text = member.markSymbols
    accessibilityIdentifier = "PC Slot \(position+1)"
    accessibilityLabel = "Slot \(position+1), " + (empty ? "empty" : member.name)
    accessibilityValue = (member.holdingItem ? "Holds an item " : "") + (marksLabel.text ?? "")
    if let carried { accessibilityValue = "Holding " + carried.name + " " + carried.markSymbols }
    accessibilityTraits = selected || grouped ? [.button, .selected] : .button
    if focus && !UIAccessibility.isReduceMotionEnabled {
      let pop = CAKeyframeAnimation(keyPath: "transform.scale")
      pop.values = [0.91, 1.064, 1]
      pop.duration = 0.17
      layer.add(pop, forKey: "cursor")
    }
    setNeedsLayout()
  }
}

private func pcArtwork(_ data: Data?, side: Int) -> UIImage? {
  guard let data, let provider = CGDataProvider(data: data as CFData),
    let cg = CGImage(
      width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  else { return nil }
  return UIImage(cgImage: cg)
}

private final class PCBoard: UIView {
  private let cells = (0..<30).map { _ in PCSlot() }
  private let prev = UIButton(type: .system), nextBox = UIButton(type: .system)
  private let back = UIButton(type: .system), quick = UIButton(type: .system)
  private let title = UIButton(type: .system), team = UIButton(type: .system)
  private let portrait = UIImageView()
  private let details = PCInk.label(17)
  private let status = PCInk.label(11, color: PCInk.mint)
  private var current: StoragePage?
  private let images = NSCache<NSNumber, UIImage>()
  var send: ((StorageMenu.Request) -> Void)?
  weak var controller: StorageMenu?
  private var dragStart = 0, dragEnd = 0

  @objc private func extend(_ gesture: UILongPressGestureRecognizer) {
    let point = gesture.location(in: self)
    if gesture.state == .began {
      guard let cell = gesture.view as? PCSlot, let i = cells.firstIndex(of: cell) else { return }
      dragStart = i
      dragEnd = i
      controller?.beginDrag(at: i)
    }
    if let i = cells.firstIndex(where: { !$0.isHidden && $0.frame.contains(point) }) {
      dragEnd = i
    }
    if gesture.state == .cancelled {
      controller?.cancelDrag()
      return
    }
    let done = gesture.state == .ended
    controller?.select(.drag(start: dragStart, end: dragEnd, released: done))
  }

  override init(frame: CGRect) {
    super.init(frame: frame)
    contentMode = .redraw
    backgroundColor = .clear
    images.countLimit = 72
    for (i, cell) in cells.enumerated() {
      addSubview(cell)
      cell.rangeHold.addTarget(self, action: #selector(extend(_:)))
      cell.addAction(UIAction { [weak self] _ in self?.send?(.slot(i)) }, for: .touchUpInside)
    }
    let buttons: [(UIButton, String, String, StorageMenu.Request)] = [
      (prev, "Previous box", "chevron.left", .changeBox(-1)),
      (nextBox, "Next box", "chevron.right", .changeBox(1)),
      (back, "Back", "arrow.uturn.backward.circle.fill", .back),
      (quick, "Quick move", "bolt.fill", .quick),
      (title, "Box menu", "", .boxMenu),
      (team, "Party", "", .team),
    ]
    for (button, label, symbol, action) in buttons {
      button.tintColor = PCInk.paper
      button.accessibilityLabel = label
      button.accessibilityIdentifier = "PC " + label
      if !symbol.isEmpty {
        button.setImage(
          UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(
              pointSize: button === back ? 24 : 19, weight: .heavy)), for: .normal)
      }
      button.addAction(UIAction { [weak self] _ in self?.send?(action) }, for: .touchUpInside)
      addSubview(button)
    }
    title.titleLabel?.font = PCInk.font(23)
    title.titleLabel?.adjustsFontSizeToFitWidth = true
    team.titleLabel?.font = PCInk.font(17)
    team.layer.cornerCurve = .continuous
    team.layer.cornerRadius = 12
    team.backgroundColor = PCInk.blue
    portrait.contentMode = .scaleAspectFit
    status.font = .systemFont(ofSize: 11, weight: .heavy)
    for v in [portrait, status, details] { addSubview(v) }
  }
  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let p = current else { return }
    let w = bounds.width
    let h = bounds.height
    let cap = min(60, max(39, h * 0.137))
    let foot = min(67, max(44, h * 0.145))
    let mid = h - foot / 2
    let cw = w / (p.party ? 2 : 6)
    let ch = (h - cap - foot) / (p.party ? 3 : 5)
    let columns = p.party ? 2 : 6
    for i in p.cells.indices {
      cells[i].frame = CGRect(
        x: CGFloat(i % columns) * cw, y: cap + CGFloat(i / columns) * ch,
        width: cw, height: ch)
    }
    back.frame = CGRect(x: w - 44, y: cap / 2 - 22, width: 44, height: 44)
    prev.frame = CGRect(x: 0, y: cap / 2 - 22, width: 44, height: 44)
    nextBox.frame = CGRect(x: w - 88, y: cap / 2 - 22, width: 44, height: 44)
    title.frame = CGRect(x: 44, y: 0, width: w - 132, height: cap)
    team.frame = CGRect(x: w - 80, y: mid - 18, width: 76, height: 36)
    quick.frame = CGRect(x: team.isHidden ? w - 44 : w - 126, y: mid - 22, width: 44, height: 44)
    portrait.frame = CGRect(x: 1, y: mid - 20, width: 40, height: 40)
    let start: CGFloat = portrait.isHidden ? 5 : 45
    details.frame = CGRect(x: start, y: mid - 19, width: quick.frame.minX - start, height: 22)
    status.frame = CGRect(x: start, y: mid + 2, width: details.frame.width, height: 17)
  }

  override func draw(_ rect: CGRect) {
    guard let p = current, let c = UIGraphicsGetCurrentContext() else { return }
    if let design = p.design {
      let sheet = cells[0].frame.union(cells[29].frame)
      c.addPath(UIBezierPath(roundedRect: sheet, cornerRadius: 11).cgPath)
      c.clip()
      design.draw(in: sheet, on: c)
      return
    }
    let hues: [CGFloat] = [
      0.39, 0.65, 0.08, 0.12, 0.05, 0.01, 0.53, 0.72,
      0.5, 0.59, 0.54, 0.57, 0.92, 0.98, 0.61, 0.46, 0.19,
    ]
    let hue = p.party ? 0.58 : hues[min(hues.count - 1, p.wallpaper)]
    let tint = UIColor(hue: hue, saturation: 0.74, brightness: 0.75, alpha: 0.41)
    let gradient = CGGradient(
      colorsSpace: nil, colors: [tint.cgColor, UIColor.clear.cgColor] as CFArray,
      locations: nil)!
    c.drawRadialGradient(
      gradient, startCenter: .init(x: bounds.midX, y: bounds.midY), startRadius: 0,
      endCenter: .init(x: bounds.midX, y: bounds.midY),
      endRadius: max(bounds.width, bounds.height) * 0.72, options: [])
  }

  func image(_ id: Int, _ menu: StorageMenu) -> UIImage? {
    guard id != 0 else { return nil }
    let key = NSNumber(value: id)
    if let cached = images.object(forKey: key) { return cached }
    for path in ["dex/\(id)/face.png", "rescue/face\(id).png"] {
      if let art = UIImage(contentsOfFile: content.appendingPathComponent(path).path) {
        images.setObject(art, forKey: key)
        return art
      }
    }
    guard let art = pcArtwork(menu.icons[id], side: 32) else { return nil }
    images.setObject(art, forKey: key)
    return art
  }

  func update(_ p: StoragePage, menu: StorageMenu) {
    controller = menu
    let old = current
    current = p
    let change = old?.party != p.party || old?.box != p.box
    if change || old?.wallpaper != p.wallpaper || old?.design != p.design {
      setNeedsDisplay()
      if let old, change, !UIAccessibility.isReduceMotionEnabled {
        let slide = CATransition()
        slide.duration = 0.19
        slide.type = .push
        slide.subtype =
          old.party != p.party
          ? (p.party ? .fromBottom : .fromTop)
          : ((p.box - old.box + 14) % 14 < 8 ? .fromRight : .fromLeft)
        layer.add(slide, forKey: "page")
      }
    }
    for (i, cell) in cells.enumerated() {
      cell.isHidden = !p.cells.indices.contains(i)
      if cell.isHidden { continue }
      let member = p.cells[i]
      let focus = p.area <= 1 && p.slot == i
      let grouped = p.group[i] != nil
      let carried = p.carried(at: i)
      cell.rangeHold.isEnabled =
        p.quick && p.option == 2 && !p.party && !p.carrying && member.species != 0
      if change || old?.cells[i] != member || cell.isSelected != focus
        || old?.group[i] != p.group[i] || old?.carried(at: i) != carried
      {
        cell.set(
          member, position: i, portrait: image(member.species, menu), party: p.party,
          selected: focus, grouped: grouped, carried: carried,
          badge: carried.flatMap { image($0.species, menu) })
      }
    }
    prev.isHidden = p.party
    nextBox.isHidden = p.party
    title.isUserInteractionEnabled = !p.party && p.group.isEmpty
    team.isEnabled = p.group.isEmpty
    quick.isEnabled = p.group.isEmpty
    title.tintColor = p.area == 2 ? PCInk.gold : PCInk.paper
    title.setTitle(p.party ? "PARTY" : "\(p.boxName)    \(p.filled)/30", for: .normal)
    title.accessibilityValue = title.title(for: .normal)
    team.isHidden = p.option < 2
    team.tintColor =
      (p.area == 3 && p.slot == 0) || (p.area == 1 && p.slot == 6)
      ? PCInk.gold : PCInk.paper
    back.tintColor = p.area == 3 && p.slot == 1 ? PCInk.gold : PCInk.paper
    team.setTitle(p.party ? "BOXES" : "PARTY", for: .normal)
    team.accessibilityLabel = p.party ? "Boxes" : "Party"
    quick.tintColor = p.quick ? PCInk.gold : PCInk.paper
    quick.accessibilityValue = p.quick ? "On" : "Off"
    portrait.image = p.group.isEmpty ? image(p.selected.species, menu) : nil
    portrait.isHidden = portrait.image == nil
    let nick = p.selected.name
    details.text =
      nick.isEmpty
      ? (p.party ? "PARTY" : p.boxName)
      : nick + (p.level == 0 ? "" : "    Lv. \(p.level)")
    let operation = ["WITHDRAW", "DEPOSIT", "MOVE", "MOVE ITEMS"][p.option]
    let method = p.quick ? "QUICK" : "MENU"
    if !p.group.isEmpty { details.text = p.boxName }
    status.text = p.groupStatus ?? p.holdingStatus ?? (operation + "   ·   " + method)
    status.textColor = p.carrying ? PCInk.gold : PCInk.mint
    if p.option == 3 {
      if !p.heldItem.isEmpty { details.text = nick + "   ·   " + p.heldItem }
      if !p.carriedItem.isEmpty {
        status.text = "HOLDING   ·   " + p.carriedItem
        status.textColor = PCInk.gold
      }
    }
    setNeedsLayout()
  }
}

// Keep the portrait anchored through departure, the two pauses and return.
// No wall-clock tween: a paused or restored game shows the same frame.
private final class PCFlight: UIView {
  var portrait: UIImage?
  private let detail = PCInk.label(16)
  private var scale: CGFloat = 1
  private var opacity: CGFloat = 1
  private var accent = PCInk.mint

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    contentMode = .redraw
    isUserInteractionEnabled = false
    detail.textAlignment = .center
    detail.accessibilityIdentifier = "PC Release detail"
    addSubview(detail)
  }
  required init?(coder: NSCoder) { fatalError() }

  func update(_ page: StoragePage) {
    let reduce = UIAccessibility.isReduceMotionEnabled
    let size = CGFloat(page.iconScale)
    scale = reduce ? 1 : size
    opacity = reduce ? size : 1
    accent = page.flight == StorageReturning || page.flight == StorageReturned
      ? PCInk.gold : PCInk.mint
    detail.text = page.flightDetail
    detail.textColor = page.checkingHM ? PCInk.paper : accent
    setNeedsDisplay()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    detail.frame = CGRect(x: 4, y: bounds.height - 24, width: bounds.width - 8, height: 24)
  }

  override func draw(_ rect: CGRect) {
    guard let c = UIGraphicsGetCurrentContext() else { return }
    let h = bounds.height - 24
    let r = min(h, bounds.width) * 0.45
    guard r > 0 else { return }
    c.translateBy(x: bounds.midX, y: h / 2)
    let glow = CGGradient(
      colorsSpace: nil,
      colors: [accent.withAlphaComponent(0.34).cgColor, accent.withAlphaComponent(0).cgColor]
        as CFArray, locations: nil)!
    c.drawRadialGradient(
      glow, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: r, options: [])
    c.setStrokeColor(accent.withAlphaComponent(0.26).cgColor)
    c.setLineWidth(1)
    c.strokeEllipse(in: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r))
    c.saveGState()
    c.rotate(by: -0.32 + (1 - scale) * .pi)
    c.setLineCap(.round)
    for _ in 0..<2 {
      c.setStrokeColor(accent.cgColor)
      c.setLineWidth(max(2, r * 0.045))
      c.addArc(center: .zero, radius: r, startAngle: 0.08, endAngle: 0.85, clockwise: false)
      c.strokePath()
      c.setFillColor(PCInk.paper.cgColor)
      let d = r * (0.08 + 0.05 * (1 - scale))
      c.fillEllipse(in: CGRect(x: r - d / 2, y: -d / 2, width: d, height: d))
      c.rotate(by: .pi)
    }
    c.restoreGState()
    if let portrait, scale > 0, opacity > 0 {
      let half = r * scale
      c.interpolationQuality = portrait.size.width > 64 ? .high : .none
      portrait.draw(
        in: CGRect(x: -half, y: -half, width: half * 2, height: half * 2),
        blendMode: .normal, alpha: opacity)
    }
  }
}

// The sheet keeps the game's chosen line breaks and uses the letter's
// stationery colour. The sender's name stays outside the body text.
private final class PCStationery: UIControl {
  private let lines = (0..<8).map { _ in PCInk.label(21, color: PCInk.night) }
  private let seal = UIImageView(image: UIImage(systemName: "envelope.open.fill"))
  private var count = 1
  private var accent = PCInk.blue

  override init(frame: CGRect) {
    super.init(frame: frame)
    isAccessibilityElement = true
    accessibilityTraits = .button
    accessibilityIdentifier = "PC Letter"
    contentMode = .redraw
    backgroundColor = .clear
    seal.contentMode = .scaleAspectFit
    addSubview(seal)
    for label in lines {
      label.textAlignment = .center
      addSubview(label)
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  func read(_ page: StoragePage) {
    accent = PCInk.stationery(page.wallpaper)
    seal.tintColor = accent
    let text = page.prompt.components(separatedBy: "\n")
    count = max(1, min(lines.count, text.count))
    for (i, label) in lines.enumerated() {
      label.isHidden = i >= count
      label.text = i < count ? text[i] : nil
    }
    accessibilityLabel = page.heading + ". " + page.prompt
    accessibilityHint = "Return to the mailbox"
    setNeedsDisplay()
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    seal.frame = CGRect(x: bounds.midX - 14, y: 15, width: 28, height: 24)
    let h = min(47, (bounds.height - 65) / CGFloat(count))
    let top = (bounds.height - CGFloat(count) * h) / 2 + 12
    for (i, label) in lines.prefix(count).enumerated() {
      label.font = PCInk.font(min(26, max(13, h * 0.73)))
      label.frame = CGRect(x: 22, y: top + CGFloat(i) * h, width: bounds.width - 44, height: h)
    }
  }

  override func draw(_ rect: CGRect) {
    let paper = UIBezierPath(roundedRect: bounds.insetBy(dx: 3, dy: 3), cornerRadius: 15)
    PCInk.paper.setFill()
    paper.fill()
    paper.addClip()
    accent.setStroke()
    paper.lineWidth = 16
    let stripes: [CGFloat] = [17, 9]
    paper.setLineDash(stripes, count: stripes.count, phase: 0)
    paper.stroke()
    accent.withAlphaComponent(0.19).setStroke()
    for line in lines.prefix(count) {
      let rule = UIBezierPath()
      rule.move(to: CGPoint(x: 24, y: line.frame.maxY - 2))
      rule.addLine(to: CGPoint(x: bounds.width - 24, y: line.frame.maxY - 2))
      rule.stroke()
    }
  }
}

final class StorageHUD: UIView {
  var swipeItems: [UIView] { rows }
  private let board = PCBoard()
  private let flight = PCFlight()
  private let letter = PCStationery()
  private let releaseHold = UILongPressGestureRecognizer()
  private var releaseCandidate: StoragePage?

  private weak var menu: StorageMenu?
  private var shown: StoragePage?
  private let receipt = UIView()
  private let stamp = UIImageView()
  private let heading = PCInk.label(28, color: PCInk.paper)
  private let prompt = PCInk.label(16)
  private let back = UIButton(type: .system)
  private let icon = UIImageView(
    image: UIImage(systemName: "externaldrive.connected.to.line.below.fill"))
  private let rows = (0..<Int(StorageRows)).map { _ in PCRow() }
  private var space = CGRect.zero
  private let haptic = UIImpactFeedbackGenerator(style: .light)

  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    clipsToBounds = true
    backgroundColor = PCInk.night
    contentMode = .redraw
    receipt.backgroundColor = PCInk.paper
    receipt.layer.cornerRadius = 17
    receipt.layer.cornerCurve = .continuous
    receipt.layer.borderWidth = 3
    receipt.isUserInteractionEnabled = false
    stamp.contentMode = .scaleAspectFit
    addSubview(receipt)
    addSubview(stamp)
    icon.tintColor = PCInk.mint
    icon.contentMode = .scaleAspectFit
    prompt.numberOfLines = 2
    prompt.font = .systemFont(ofSize: 17, weight: .semibold)
    prompt.textColor = PCInk.mint
    back.setImage(
      UIImage(
        systemName: "arrow.uturn.backward.circle.fill",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 25)), for: .normal)
    back.tintColor = PCInk.paper
    back.accessibilityLabel = "Back"
    back.accessibilityIdentifier = "PC Back"
    back.addAction(UIAction { [weak self] _ in self?.send(.back) }, for: .touchUpInside)
    for view in [heading, prompt, back, icon] { addSubview(view) }
    board.send = { [weak self] in self?.send($0) }
    addSubview(board)
    addSubview(flight)
    letter.addAction(UIAction { [weak self] _ in self?.send(.back) }, for: .touchUpInside)
    addSubview(letter)
    releaseHold.minimumPressDuration = 1.15
    releaseHold.cancelsTouchesInView = false
    releaseHold.addTarget(self, action: #selector(confirmRelease(_:)))
    releaseHold.isEnabled = false
    rows[0].addGestureRecognizer(releaseHold)
    rows[0].addAction(
      UIAction { [weak self] _ in
        guard let self, shown?.destructive == true, shown?.ready == true else { return }
        releaseCandidate = shown
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let progress = CABasicAnimation(keyPath: "transform.scale")
        progress.fromValue = 0.92
        progress.toValue = 1
        progress.duration = self.releaseHold.minimumPressDuration
        self.rows[0].layer.add(progress, forKey: "hold")
      }, for: .touchDown)
    rows[0].addAction(
      UIAction { [weak self] _ in self?.endHold() },
      for: [.touchCancel, .touchDragExit, .touchUpInside, .touchUpOutside])
    for (i, row) in rows.enumerated() {
      addSubview(row)
      row.addAction(UIAction { [weak self] _ in self?.send(.row(i)) }, for: .touchUpInside)
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  private func endHold() {
    guard releaseCandidate != nil else { return }
    releaseCandidate = nil
    rows[0].layer.removeAnimation(forKey: "hold")
  }

  @objc private func confirmRelease(_ gesture: UILongPressGestureRecognizer) {
    guard gesture.state == .began, let original = releaseCandidate, shown == original,
      rows[0].bounds.contains(gesture.location(in: rows[0]))
    else { return }
    endHold()
    send(.confirm(original))
  }

  private func send(_ request: StorageMenu.Request) {
    guard let menu, let page = menu.page, page == shown,
      page.ready || (menu.navigatingMail && page.cancelsMail(request)) else { return }
    if page.cancelsMail(request) { endHold() }
    if request == .row(0) && page.destructive { return }
    haptic.impactOccurred(intensity: 0.59)
    menu.select(request)
  }

  func arrange(_ layout: Layout, available: CGRect) {
    frame = layout.mode == .field ? available : layout.screen
    space = available.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: 7, dy: 2)
    if space.width > 640 { space = space.insetBy(dx: (space.width - 640) / 2, dy: 0) }
    setNeedsLayout()
  }

  override func draw(_ rect: CGRect) {
    guard let c = UIGraphicsGetCurrentContext() else { return }
    let colors = [PCInk.blue.cgColor, PCInk.night.cgColor] as CFArray
    let fill = CGGradient(colorsSpace: nil, colors: colors, locations: nil)!
    c.drawLinearGradient(
      fill, start: .zero, end: .init(x: bounds.midX, y: bounds.midY),
      options: .drawsAfterEndLocation)
    c.saveGState()
    c.translateBy(x: bounds.maxX * 0.83, y: bounds.height * 0.4)
    c.rotate(by: -0.32)
    c.setStrokeColor(PCInk.mint.withAlphaComponent(0.044).cgColor)
    let r = min(bounds.width, bounds.height) * 0.53
    c.setLineWidth(r * 0.12)
    for radius in [r, r * 0.32] {
      c.strokeEllipse(in: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius))
    }
    c.strokeLineSegments(between: [
      .init(x: -r, y: 0), .init(x: -r * 0.34, y: 0),
      .init(x: r * 0.34, y: 0), .init(x: r, y: 0),
    ])
    c.restoreGState()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let p = shown, !space.isEmpty else { return }
    if p.mode == StorageBrowse {
      board.frame = space
      return
    }
    let side = p.flight != StorageStill && space.height < 330 && space.width >= 330
      ? min(space.height, space.width * 0.45) : 0
    let w = min(425, space.width - side)
    let left = space.midX + (side - w) / 2
    let splitInbox = p.mode == StorageInbox && p.labels.count > 6
    let splitParty = p.mode == StorageRecipient && p.labels.count > 4
      && space.height < 44 * CGFloat(p.labels.count) + 94 && w >= 340
    let columns = splitInbox || splitParty ? 2 : 1
    let count = CGFloat((p.labels.count + columns - 1) / columns)
    let head = min(62, max(38, space.height * 0.14))
    let foot: CGFloat = p.mode == StorageInbox ? 0
      : p.mailResult ? min(157, max(94, space.height * 0.36))
      : min(78, max(44, space.height * 0.17))
    let row = min(65, max(0, (space.height - head - foot) / max(1, count)))
    let cardHeight = p.mode == StorageLetter ? min(390, space.height - head - 6) : 0
    let flightHeight = side > 0 ? 0 : min(240, space.height - head - foot - row)
    let body = p.flight != StorageStill ? flightHeight + foot + row
      : (cardHeight > 0 ? cardHeight : count * row + foot)
    let top = space.midY - (head + body) / 2
    let bar = CGRect(x: left, y: top, width: w, height: head)
    icon.frame = CGRect(x: left + 5, y: bar.midY - 14, width: 28, height: 28)
    heading.frame = CGRect(x: left + 43, y: top, width: w - 96, height: head)
    back.frame = CGRect(x: bar.maxX - 45, y: bar.midY - 22, width: 44, height: 44)
    if p.flight != StorageStill {
      flight.frame = side > 0
        ? CGRect(x: left - side, y: space.midY - side / 2, width: side, height: side)
        : CGRect(x: left, y: bar.maxY, width: w, height: flightHeight)
      prompt.frame = CGRect(x: left + 8, y: bar.maxY + flightHeight, width: w - 16, height: foot)
      rows[0].frame = CGRect(x: left, y: prompt.frame.maxY, width: w, height: row)
      return
    }
    if p.mode == StorageLetter {
      letter.frame = CGRect(x: left, y: bar.maxY, width: w, height: cardHeight)
      return
    }
    if p.mailResult {
      receipt.frame = CGRect(x: left + 4, y: bar.maxY, width: w - 8, height: foot - 8)
      stamp.frame = CGRect(x: receipt.frame.minX + 14, y: receipt.center.y - 16,
        width: 32, height: 32)
      prompt.frame = CGRect(x: stamp.frame.maxX + 12, y: receipt.frame.minY + 6,
        width: receipt.frame.width - 74, height: receipt.frame.height - 12)
      rows[0].frame = CGRect(x: left, y: bar.maxY + foot, width: w, height: row)
      return
    }
    let cellWidth = w / CGFloat(columns)
    for i in p.labels.indices {
      rows[i].frame = CGRect(
        x: left + cellWidth * CGFloat(i % columns),
        y: bar.maxY + row * CGFloat(i / columns), width: cellWidth, height: row)
    }
    prompt.frame = CGRect(x: left + 12, y: bar.maxY + row * count, width: w - 24, height: foot)
  }

  func update(_ input: StorageMenu?) {
    menu = input
    guard let next = input?.page else {
      isHidden = true
      shown = nil
      endHold()
      releaseHold.isEnabled = false
      return
    }
    guard next != shown else { return }
    let changed = shown?.mode != next.mode
    let inFlight = next.flight != StorageStill
    let continuing = inFlight && shown?.flight != StorageStill && shown?.selected == next.selected
    // A finger still down on an old row must not activate a reused
    // control on the returned list or the next confirmation.
    if changed || shown?.labels != next.labels || shown?.option != next.option {
      for row in rows where row.isTracking { row.cancelTracking(with: nil) }
      back.cancelTracking(with: nil)
      letter.cancelTracking(with: nil)
    }
    if releaseCandidate != nil && next != releaseCandidate { endHold() }
    shown = next
    isHidden = false
    board.isHidden = next.mode != StorageBrowse
    flight.isHidden = !inFlight
    if inFlight, let input {
      if !continuing {
        flight.portrait = pcArtwork(input.releasePortrait(), side: 64)
          ?? board.image(next.selected.species, input)
      }
      flight.update(next)
    } else {
      flight.portrait = nil
    }
    letter.isHidden = next.mode != StorageLetter
    if !letter.isHidden { letter.read(next) }
    for v in [heading, back, icon, prompt] { v.isHidden = !board.isHidden }
    if inFlight { back.isHidden = next.mode == StorageBusy }
    if !board.isHidden, let input { board.update(next, menu: input) }
    releaseHold.isEnabled = next.destructive && next.ready
    let waiting = next.mailbox && !next.ready && menu?.navigatingMail != true
    back.isEnabled = !waiting
    letter.isEnabled = !waiting
    receipt.isHidden = !next.mailResult
    stamp.isHidden = !next.mailResult
    if next.mailResult {
      stamp.image = UIImage(systemName: next.refused ? "exclamationmark.triangle.fill" : "envelope.fill")
      stamp.tintColor = next.refused ? PCInk.vermilion : PCInk.blue
      receipt.layer.borderColor = (next.refused ? PCInk.gold : PCInk.mint).cgColor
    }
    if changed {
      icon.image = UIImage(systemName: next.mailbox
        ? "envelope.open.fill" : "externaldrive.connected.to.line.below.fill")
    }
    let stationery = next.mailbox && (next.mode == StorageActions || next.mode == StorageLetter
      || next.mode == StorageRecipient)
    icon.tintColor = next.refused || next.mode == StorageErase ? PCInk.gold
      : stationery ? PCInk.stationery(next.wallpaper, onDark: true) : PCInk.mint
    heading.text = next.mode == StorageRecipient ? next.heading + "   ·   " + next.selected.name : next.heading
    prompt.text = next.mode == StorageLetter ? "" : next.prompt
    prompt.numberOfLines = next.mailbox ? 0 : 2
    prompt.textAlignment = inFlight ? .center : .left
    prompt.textColor = next.mailResult ? PCInk.night : inFlight ? PCInk.paper
      : (next.mode == StorageNotice || next.mode == StorageErase ? PCInk.gold : PCInk.mint)
    for (i, row) in rows.enumerated() {
      row.isHidden = !next.labels.indices.contains(i)
      if !row.isHidden {
        var title = next.labels[i]
        if next.destructive && i == 0 {
          title += next.mode == StorageRelease ? "   ·   HOLD TO RELEASE" : "   ·   HOLD TO ERASE"
        }
        row.set(title, index: i, page: next)
        row.isUserInteractionEnabled = !waiting
        row.alpha = !row.isEnabled || (next.mode == StorageNotice && i != next.cursor)
          ? 0.43 : (waiting ? 0.62 : 1)
      }
    }
    setNeedsLayout()
    if changed && !continuing && !UIAccessibility.isReduceMotionEnabled {
      let fade = CATransition()
      fade.duration = 0.15
      fade.type = .fade
      layer.add(fade, forKey: "PC")
    }
  }
}
