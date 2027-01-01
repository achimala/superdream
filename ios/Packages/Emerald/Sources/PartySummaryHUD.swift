import UIKit

private let gold = UIColor(red: 1, green: 0.83, blue: 0.31, alpha: 1)
private let chalk = UIColor(red: 1, green: 0.977, blue: 0.916, alpha: 1)
private let ink = UIColor(red: 0.027, green: 0.052, blue: 0.1, alpha: 1)

private func titleFont(_ size: CGFloat) -> UIFont {
  UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size) ?? .boldSystemFont(ofSize: size)
}

private func label(_ size: CGFloat, strong: Bool = false) -> UILabel {
  let value = UILabel()
  value.font = strong ? titleFont(size) : .systemFont(ofSize: size, weight: .semibold)
  value.adjustsFontSizeToFitWidth = true
  value.minimumScaleFactor = 0.55
  value.textColor = chalk
  return value
}

private func text<T>(_ value: T) -> String {
  withUnsafeBytes(of: value) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

private final class MoveRow: UIControl {
  private let title = label(21, strong: true), tagName = label(13), stock = label(14)
  private let color = CAShapeLayer()
  override init(frame: CGRect) {
    super.init(frame: frame)
    layer.addSublayer(color)
    tagName.textColor = gold
    stock.textAlignment = .right
    for view in [title, tagName, stock] { addSubview(view) }
    isAccessibilityElement = true
  }
  required init?(coder: NSCoder) { fatalError() }

  func update(_ move: PartyMove, contest: Bool, selected: Bool, held: Bool) {
    let name = text(move.name)
    title.text = name
    tagName.text =
      contest ? ["COOL", "BEAUTY", "CUTE", "SMART", "TOUGH"][Int(move.category)] : text(move.type)
    stock.text = "\(move.pp) / \(move.maxPP) PP"
    accessibilityIdentifier = name
    accessibilityLabel = "\(name), \(tagName.text ?? ""), \(move.pp) of \(move.maxPP) PP"
    accessibilityTraits = selected ? [.button, .selected] : .button
    color.fillColor =
      selected
      ? UIColor(red: 0.84, green: 0.06, blue: 0.19, alpha: 1).cgColor
      : chalk.withAlphaComponent(0.09).cgColor
    color.strokeColor = held ? gold.cgColor : nil
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    let w = bounds.width
    let h = bounds.height
    let p = UIBezierPath()
    p.move(to: CGPoint(x: 12, y: 5))
    p.addQuadCurve(to: CGPoint(x: w - 1, y: 1), controlPoint: CGPoint(x: w * 0.36, y: 1))
    p.addLine(to: CGPoint(x: w - 11, y: h - 5))
    p.addLine(to: CGPoint(x: 1, y: h - 1))
    p.close()
    color.path = p.cgPath
    title.frame = CGRect(x: 18, y: 0, width: w * 0.47 - 24, height: h)
    tagName.frame = CGRect(x: w * 0.47, y: 0, width: w * 0.225, height: h)
    stock.frame = CGRect(x: w * 0.695, y: 0, width: w * 0.305 - 18, height: h)
  }
}

final class PartySummaryHUD: UIView {
  var swipeItems: [UIView] { moves }
  private var page: PartySummary.ViewState?
  private weak var menu: PartySummary?
  private let gradient = CAGradientLayer(), marker = CAShapeLayer()
  private let name = label(28, strong: true), subtitle = label(14)
  private let face = UIImageView()
  private let back = UIButton(type: .system), prev = UIButton(type: .system),
    nextMember = UIButton(type: .system)
  private let tabs = (0..<4).map { _ in UIButton(type: .system) }
  private let body = UIScrollView()
  private let keys = (0..<8).map { _ in label(15) }
  private let values = (0..<8).map { _ in label(19, strong: true) }
  private let bars = (0..<6).map { _ in UIView() }
  private let moves = (0..<4).map { _ in MoveRow() }
  private let info = label(17)
  private let swap = StartRow()
  private var space = CGRect.zero
  private let feedback = UIImpactFeedbackGenerator(style: .soft)

  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    clipsToBounds = true
    backgroundColor = ink
    gradient.colors = [UIColor(red: 0.05, green: 0.29, blue: 0.33, alpha: 1).cgColor, ink.cgColor]
    gradient.startPoint = .zero
    gradient.endPoint = CGPoint(x: 0.54, y: 0.92)
    layer.addSublayer(gradient)
    marker.fillColor = gold.cgColor
    layer.addSublayer(marker)
    face.contentMode = .scaleAspectFit
    subtitle.textColor = gold
    for v in [face, name, subtitle, body] { addSubview(v) }
    for (i, tab) in tabs.enumerated() {
      let title = ["Info", "Skills", "Moves", "Contest"][i]
      tab.setTitle(title.uppercased(), for: .normal)
      tab.accessibilityLabel = title
      tab.titleLabel?.font = titleFont(17)
      tab.titleLabel?.adjustsFontSizeToFitWidth = true
      tab.addAction(UIAction { [weak self] _ in self?.request(.tab(i)) }, for: .touchUpInside)
      addSubview(tab)
    }
    for (button, title, symbol) in [
      (back, "Back", "arrow.uturn.backward"), (prev, "Previous Pokémon", "chevron.left"),
      (nextMember, "Next Pokémon", "chevron.right"),
    ] {
      button.accessibilityLabel = title
      button.setImage(
        UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(weight: .heavy)),
        for: .normal)
      button.tintColor = chalk
      button.addAction(
        UIAction { [weak self, weak button] _ in
          guard let self, let page else { return }
          if button === back {
            request(.back)
          } else {
            request(.member(page.slot + (button === prev ? -1 : 1)))
          }
        }, for: .touchUpInside)
      addSubview(button)
    }
    body.indicatorStyle = .white
    for i in keys.indices {
      keys[i].textColor = gold
      values[i].textAlignment = .right
      body.addSubview(keys[i])
      body.addSubview(values[i])
    }
    for bar in bars {
      bar.backgroundColor = UIColor(red: 0.34, green: 0.97, blue: 0.7, alpha: 1)
      bar.layer.cornerRadius = 1.5
      body.addSubview(bar)
    }
    for (i, row) in moves.enumerated() {
      row.addAction(
        UIAction { [weak self] _ in
          guard let self, let page else { return }
          request(page.swapping ? .place(i) : .inspect(i))
        }, for: .touchUpInside)
      body.addSubview(row)
    }
    swap.configure(title: "Switch", symbol: "arrow.up.arrow.down", selected: false)
    swap.addAction(UIAction { [weak self] _ in self?.request(.startSwap) }, for: .touchUpInside)
    info.numberOfLines = 4
    body.addSubview(swap)
    body.addSubview(info)
  }
  required init?(coder: NSCoder) { fatalError() }

  private func request(_ command: PartySummary.Request) {
    feedback.impactOccurred(intensity: 0.45)
    menu?.select(command)
  }

  func arrange(_ layout: Layout, available: CGRect) {
    frame = layout.mode == .field ? available : layout.screen
    space = available.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: 10, dy: 4)
    if space.width > 600 { space = space.insetBy(dx: (space.width - 600) / 2, dy: 0) }
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let page, let menu, !space.isEmpty else { return }
    gradient.frame = bounds
    let w = space.width
    let h = space.height
    let x = space.minX
    let y = space.minY
    let header = min(124, max(58, h * 0.21))
    face.frame = CGRect(x: x, y: y, width: header, height: header)
    back.frame = CGRect(x: space.maxX - 44, y: y, width: 44, height: 44)
    nextMember.frame = CGRect(x: space.maxX - 44, y: y + header - 44, width: 44, height: 44)
    prev.frame = nextMember.frame.offsetBy(dx: -44, dy: 0)
    if header < 88 {
      nextMember.frame.origin.x -= 44
      prev.frame.origin.x -= 44
    }
    let limit = page.count > 1 ? prev.frame.minX : back.frame.minX
    let textX = face.frame.maxX + 6
    name.frame = CGRect(x: textX, y: y + header / 2 - 26, width: max(1, limit - textX), height: 32)
    subtitle.frame = CGRect(x: textX, y: name.frame.maxY, width: name.bounds.width, height: 20)
    for (i, t) in tabs.enumerated() {
      t.frame = CGRect(x: x + w / 4 * CGFloat(i), y: y + header, width: w / 4, height: 44)
    }
    let active = tabs[page.tab].frame
    let tip = UIBezierPath()
    tip.move(to: CGPoint(x: active.minX + 10, y: active.maxY))
    tip.addLine(to: CGPoint(x: active.minX + 15, y: active.maxY - 4))
    tip.addLine(to: CGPoint(x: active.maxX - 4, y: active.maxY - 5))
    tip.addLine(to: CGPoint(x: active.maxX - 16, y: active.maxY - 1))
    tip.close()
    marker.path = tip.cgPath
    let top = active.maxY + 5
    body.frame = CGRect(x: x, y: top, width: w, height: max(1, space.maxY - top))
    let p = menu.profile
    let stats = [p.maxHP, p.attack, p.defense, p.specialAttack, p.specialDefense, p.speed]
    let maximum = CGFloat(max(1, stats.max() ?? 1))
    let line = min(45, max(32, body.bounds.height / 8))
    let narrow = page.tab == 1 && space.height < 390
    var height: CGFloat = 0
    for i in keys.indices where !keys[i].isHidden {
      let tw = narrow ? w * 0.5 : w
      let start = narrow ? CGFloat(i % 2) * tw : 0
      let origin = line * CGFloat(narrow ? i / 2 : i)
      keys[i].frame = CGRect(x: start + 9, y: origin, width: tw * 0.38 - 10, height: line)
      values[i].frame = CGRect(x: start + tw * 0.38, y: origin, width: tw * 0.62 - 10, height: line)
      height = max(height, origin + line)
      if page.tab == 1 && i < 6 {
        bars[i].frame = CGRect(
          x: start + 10, y: origin + line - 3, width: (tw - 20) * CGFloat(stats[i]) / maximum,
          height: 3)
      }
    }
    if page.tab >= 2 {
      let compact = body.bounds.height < 230 && w >= 360
      let width = compact ? w / 2 : w
      let rowHeight = max(44, min(55, body.bounds.height / 5))
      for i in menu.moves.indices {
        let y = CGFloat(compact ? i / 2 : i) * rowHeight
        moves[i].frame = CGRect(
          x: compact ? CGFloat(i % 2) * width : 0, y: y, width: width, height: rowHeight)
        height = max(height, y + rowHeight)
      }
    }
    if !info.isHidden {
      let side = !swap.isHidden && w > 405
      let inset: CGFloat = side ? 149 : 16
      let size = info.sizeThatFits(CGSize(width: w - inset, height: 160))
      info.frame = CGRect(x: 8, y: height + 8, width: w - inset, height: max(44, size.height))
      swap.frame = CGRect(
        x: w - 138, y: side ? height + 7 : info.frame.maxY, width: 138, height: 44)
      height = max(info.frame.maxY, swap.isHidden ? 0 : swap.frame.maxY) + 6
    }
    body.contentSize = CGSize(width: w, height: height)
  }
  private func portrait(_ id: Int32) -> UIImage? {
    for path in ["rescue/face\(id).png", "dex/\(id)/face.png"] {
      if let im = UIImage(contentsOfFile: content.appendingPathComponent(path).path) {
        face.layer.magnificationFilter = .linear
        return im
      }
    }
    var pixels = [UInt32](repeating: 0, count: 4096)
    guard partySummaryPortrait(&pixels) else { return nil }
    let data = pixels.withUnsafeBytes { Data($0) }
    guard let provider = CGDataProvider(data: data as CFData),
      let image = CGImage(
        width: 64, height: 64, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 256,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { return nil }
    face.layer.magnificationFilter = .nearest
    return UIImage(cgImage: image)
  }

  func update(_ model: PartySummary?) {
    menu = model
    guard let model, let view = model.page else {
      isHidden = true
      page = nil
      return
    }
    guard page != view else { return }
    let entering = page?.tab != view.tab || page?.slot != view.slot
    let member = page?.slot != view.slot
    page = view
    isHidden = false
    let p = model.profile
    if member { face.image = portrait(p.species) }
    name.text = text(p.name) + (p.gender == 2 ? " ♀" : p.gender == 1 ? " ♂" : "")
    subtitle.text = String(format: "№%03d  ·  Lv %d  ·  %d / %d HP", p.dex, p.level, p.hp, p.maxHP)
    prev.isHidden = view.slot == 0
    nextMember.isHidden = view.slot + 1 == view.count
    for (i, b) in tabs.enumerated() {
      b.tintColor = i == view.tab ? gold : chalk
      b.accessibilityTraits = i == view.tab ? [.selected, .button] : .button
    }
    for (i, m) in moves.enumerated() {
      m.isHidden = view.tab < 2 || i >= model.moves.count
      if !m.isHidden {
        m.update(
          model.moves[i], contest: view.tab == 3, selected: view.cursor == i, held: view.origin == i
        )
      }
    }
    var details: [(String, String)] = []
    info.text = nil
    swap.isHidden = true
    if view.tab == 0 {
      let types =
        text(p.type1) == text(p.type2) ? text(p.type1) : text(p.type1) + " / " + text(p.type2)
      details = [("Species", text(p.speciesName)), ("Type", types)]
      if p.rental {
        details += [("Partner", "Rental"), ("Nature", text(p.nature))]
      } else {
        details += [
          ("OT", text(p.trainer) + String(format: "   %05d", p.trainerID)),
          ("Nature", text(p.nature)), ("Met at Lv \(p.metLevel)", text(p.place)),
        ]
      }
      details.append(("Ability", text(p.ability)))
      info.text = text(p.effect)
    } else if view.tab == 1 {
      details = [
        ("HP", "\(p.hp) / \(p.maxHP)"), ("Attack", "\(p.attack)"), ("Defense", "\(p.defense)"),
        ("Sp. Atk", "\(p.specialAttack)"), ("Sp. Def", "\(p.specialDefense)"),
        ("Speed", "\(p.speed)"), ("Exp. Points", "\(p.experience)"), ("Next Lv.", "\(p.toNext)"),
      ]
      let held = text(p.item)
      info.text = "Item    " + (held.isEmpty ? "NONE" : held)
    } else if view.swapping && model.moves.indices.contains(view.origin) {
      info.text = "Switch \(text(model.moves[view.origin].name)) with which move?"
    } else if model.moves.indices.contains(view.cursor) {
      let m = model.moves[view.cursor]
      let power = m.power <= 1 ? "—" : String(m.power)
      let accuracy = m.accuracy == 0 ? "—" : String(m.accuracy)
      info.text =
        view.tab == 2
        ? "Power  \(power)   ·   Accuracy  \(accuracy)\n\(text(m.description))"
        : "Appeal  \(m.appeal)   ·   Jam  \(m.jam)\n\(text(m.effect))"
      swap.isHidden = view.battle || model.moves.count < 2
    } else if view.cursor == 4 {
      info.text = "CANCEL"
    }
    info.isHidden = info.text == nil
    for i in keys.indices {
      keys[i].isHidden = i >= details.count
      values[i].isHidden = keys[i].isHidden
      if i < details.count {
        keys[i].text = details[i].0
        values[i].text = details[i].1
      }
    }
    for bar in bars { bar.isHidden = view.tab != 1 }
    setNeedsLayout()
    layoutIfNeeded()
    if entering {
      body.setContentOffset(.zero, animated: false)
      if !UIAccessibility.isReduceMotionEnabled {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.18
        body.layer.add(fade, forKey: "tab")
      }
    } else if view.detail && !info.isHidden {
      body.scrollRectToVisible(info.frame, animated: !UIAccessibility.isReduceMotionEnabled)
    }
  }
}
