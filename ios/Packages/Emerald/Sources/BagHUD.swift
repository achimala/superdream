import UIKit

private let deepBlue = UIColor(red: 0.026, green: 0.05, blue: 0.094, alpha: 1)
private let vanilla = UIColor(red: 1, green: 0.978, blue: 0.905, alpha: 1)
private let gold = UIColor(red: 1, green: 0.806, blue: 0.28, alpha: 1)
private let scarlet = UIColor(red: 0.88, green: 0.08, blue: 0.2, alpha: 1)

private func bagType(_ size: CGFloat) -> UIFont {
  UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size) ?? .boldSystemFont(ofSize: size)
}
private func caption(_ font: UIFont) -> UILabel {
  let result = UILabel()
  result.font = font
  result.textColor = vanilla
  result.adjustsFontSizeToFitWidth = true
  result.minimumScaleFactor = 0.6
  return result
}

private final class BagRow: UIControl {
  private let title = caption(bagType(21)),
    units = caption(.monospacedDigitSystemFont(ofSize: 15, weight: .heavy))
  private let mark = CAShapeLayer()
  private let line = CALayer()

  override init(frame: CGRect) {
    super.init(frame: frame)
    isAccessibilityElement = true
    layer.addSublayer(mark)
    layer.addSublayer(line)
    mark.fillColor = scarlet.cgColor
    line.backgroundColor = vanilla.withAlphaComponent(0.13).cgColor
    addSubview(title)
    addSubview(units)
    units.textAlignment = .right
    units.textColor = gold
  }
  required init?(coder: NSCoder) { fatalError() }

  func set(_ row: BagLine, focused: Bool) {
    accessibilityLabel = row.name
    accessibilityIdentifier = row.name
    accessibilityTraits = focused ? [.selected, .button] : .button
    accessibilityValue = row.stock > 0 ? String(row.stock) : nil
    title.text = row.name
    units.text = row.stock > 0 ? "× \(row.stock)" : nil
    mark.isHidden = !focused
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    let w = bounds.width
    let h = bounds.height
    let swash = UIBezierPath()
    swash.move(to: CGPoint(x: 12, y: 6))
    swash.addQuadCurve(to: CGPoint(x: w - 1, y: 1), controlPoint: CGPoint(x: w * 0.58, y: 0))
    swash.addLine(to: CGPoint(x: w - 11, y: h - 5))
    swash.addLine(to: CGPoint(x: 3, y: h - 1))
    swash.addLine(to: CGPoint(x: 8, y: h * 0.65))
    swash.addLine(to: CGPoint(x: 5, y: h * 0.67))
    swash.close()
    mark.path = swash.cgPath
    line.frame = CGRect(x: 14, y: h - 1, width: w - 28, height: 1)
    title.frame = CGRect(x: 18, y: 0, width: w - 94, height: h)
    units.frame = CGRect(x: w - 76, y: 0, width: 60, height: h)
  }
}

private func bagImage(_ data: Data, size: Int = 32) -> UIImage? {
  guard let provider = CGDataProvider(data: data as CFData),
    let image = CGImage(
      width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  else { return nil }
  return UIImage(cgImage: image)
}

// Keep the question, adjustment strip and commit buttons disjoint even
// when the field reserves both thumb tracks. Only the roster scrolls.
private struct BagPromptLayout {
  let title, words, team, adjustments, buttons: CGRect

  init(_ space: CGRect, _ notice: BagNotice) {
    let h = space.height
    let bar = min(62, max(44, h * 0.18))
    let picking = notice.mode == BagTarget
    let amount = notice.mode == BagTossAmount
    let member = !picking && !notice.members.isEmpty
    let height = min(86, max(44, h * 0.21))
    title = CGRect(x: space.minX, y: space.minY, width: space.width, height: height)
    buttons = CGRect(x: space.minX, y: space.maxY - bar, width: space.width, height: bar)
    adjustments = CGRect(
      x: space.minX, y: buttons.minY - bar - 4, width: space.width, height: bar)
    let top = title.maxY + 2
    let end = (amount ? adjustments.minY : buttons.minY) - 3
    let textHeight = picking ? min(52, max(32, (end - top) * 0.25)) : 0
    let rosterHeight =
      picking
      ? end - top - textHeight
      : member ? min(90, max(52, (end - top) * 0.39)) : 0
    team = CGRect(
      x: space.minX, y: top + textHeight, width: space.width, height: rosterHeight)
    words = CGRect(
      x: space.minX + 4, y: picking ? top : team.maxY, width: space.width - 8,
      height: picking ? textHeight : end - team.maxY)
  }

  func button(_ i: Int) -> CGRect {
    let width = buttons.width / 2
    return CGRect(
      x: buttons.minX + CGFloat(i) * width, y: buttons.minY,
      width: width, height: buttons.height)
  }

  func adjust(_ i: Int) -> CGRect {
    let width = adjustments.width / 4
    return CGRect(
      x: adjustments.minX + CGFloat(i) * width + 2, y: adjustments.minY,
      width: width - 4, height: adjustments.height)
  }
}

private final class BagRecipientRow: UIControl {
  private let portrait = UIImageView()
  private let name = caption(bagType(23))
  private let conditionLabel = caption(.systemFont(ofSize: 13, weight: .heavy))
  private let hp = caption(.monospacedDigitSystemFont(ofSize: 14, weight: .bold))
  private let track = UIView(), recovery = UIView(), fill = UIView()
  private let wash = CAGradientLayer(), cut = CAShapeLayer()
  private var value: BagCandidate?

  override init(frame: CGRect) {
    super.init(frame: frame)
    isAccessibilityElement = true
    wash.mask = cut
    wash.startPoint = .zero
    wash.endPoint = CGPoint(x: 0.88, y: 1)
    layer.addSublayer(wash)
    for v in [portrait, name, conditionLabel, hp, track] {
      v.isUserInteractionEnabled = false
      addSubview(v)
    }
    track.backgroundColor = deepBlue
    track.layer.cornerRadius = 3
    recovery.backgroundColor = gold.withAlphaComponent(0.48)
    recovery.layer.cornerRadius = 2
    track.addSubview(recovery)
    track.addSubview(fill)
    fill.layer.cornerRadius = 2
    hp.textAlignment = .right
    conditionLabel.textColor = gold
    portrait.contentMode = .scaleAspectFit
  }
  required init?(coder: NSCoder) { fatalError() }

  func show(_ next: BagCandidate, index: Int, focused: Bool, picking: Bool) {
    if value?.species != next.species || value?.icon != next.icon {
      let face = ["rescue/face\(next.species).png", "dex/\(next.species)/face.png"]
        .lazy.compactMap { UIImage(contentsOfFile: content.appendingPathComponent($0).path) }.first
      portrait.image = face ?? bagImage(next.icon)
      portrait.layer.magnificationFilter = face == nil ? .nearest : .linear
    }
    value = next
    name.text = next.partner ? "STEVEN  ·  " + next.name : next.name
    let member = PartyMember(
      name: next.name, level: next.level, icon: next.species, hp: next.hp,
      maxHP: next.maxHP, status: next.status, held: next.held)
    conditionLabel.text = (member.condition ?? "Lv \(next.level)") + (next.held ? "  ◆" : "")
    hp.text = "\(next.hp) / \(next.maxHP) HP"
    let egg = next.species == 412
    for v in [conditionLabel, hp, track] { v.isHidden = egg }
    let ratio = CGFloat(next.hp) / CGFloat(max(1, next.maxHP))
    fill.backgroundColor =
      ratio < 0.21
      ? .systemRed
      : ratio <= 0.5
        ? gold
        : UIColor(red: 0.43, green: 0.98, blue: 0.76, alpha: 1)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    wash.colors =
      focused
      ? [UIColor(red: 0.99, green: 0.26, blue: 0.19, alpha: 1).cgColor, scarlet.cgColor]
      : [UIColor(red: 0.08, green: 0.31, blue: 0.34, alpha: 1).cgColor, deepBlue.cgColor]
    CATransaction.commit()
    accessibilityLabel = next.partner ? "Steven’s " + next.name : next.name
    accessibilityIdentifier = "Party \(index + 1)"
    accessibilityValue =
      egg
      ? nil
      : "Level \(next.level), \(next.hp) of \(next.maxHP) HP"
        + (member.condition.map { ", " + $0 } ?? "") + (next.held ? ", held item" : "")
    accessibilityTraits = picking ? (focused ? [.button, .selected] : .button) : .staticText
    isUserInteractionEnabled = picking
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let value else { return }
    let w = bounds.width
    let h = bounds.height
    let d = min(w * 0.22, h - 2)
    let path = UIBezierPath()
    path.move(to: CGPoint(x: 10, y: 5))
    path.addQuadCurve(to: CGPoint(x: w, y: 1), controlPoint: CGPoint(x: w * 0.67, y: 0))
    path.addLine(to: CGPoint(x: w - 11, y: h - 5))
    path.addLine(to: CGPoint(x: 1, y: h - 1))
    path.close()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    wash.frame = bounds
    cut.path = path.cgPath
    CATransaction.commit()
    portrait.frame = CGRect(x: 6, y: (h - d) / 2, width: d, height: d)
    let x = portrait.frame.maxX + 6
    let width = w - x - 20
    name.frame = CGRect(x: x, y: 3, width: width * 0.68, height: h * 0.43)
    conditionLabel.frame = CGRect(x: name.frame.maxX, y: 3, width: width * 0.32, height: h * 0.43)
    conditionLabel.textAlignment = .right
    if value.species == 412 { name.center.y = h / 2 }
    hp.frame = CGRect(x: x + width * 0.46, y: h * 0.46, width: width * 0.54, height: h * 0.39)
    track.frame = CGRect(x: x, y: hp.frame.midY - 4, width: width * 0.43, height: 8)
    // The gold span recedes as the cartridge advances its HP counter.
    let unit = max(0, track.bounds.width - 2) / CGFloat(max(1, value.maxHP))
    recovery.isHidden = value.targetHP <= value.hp
    recovery.frame = CGRect(x: 1, y: 1, width: unit * CGFloat(value.targetHP), height: 6)
    fill.frame = CGRect(x: 1, y: 1, width: unit * CGFloat(value.hp), height: 6)
  }
}

private final class BagPromptView: UIView {
  private let title = caption(bagType(28))
  private let units = caption(.monospacedDigitSystemFont(ofSize: 21, weight: .heavy))
  private let item = UIImageView(), slash = CAShapeLayer()
  private let words = caption(.systemFont(ofSize: 19, weight: .semibold))
  private let team = UIScrollView()
  private let cards = (0..<6).map { _ in BagRecipientRow() }
  private static let deltas = [-10, -1, 1, 10]
  private let steps = BagPromptView.deltas.map { _ in UIButton(type: .system) }
  private let cancel = StartRow(), apply = StartRow(), review = StartRow()
  private let yes = StartRow(), no = StartRow()
  private let advance = UIButton(type: .system)
  private var notice: BagNotice?
  var request: ((BagMenu.Request) -> Void)?
  var press: ((Bool) -> Void)?

  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    slash.fillColor = gold.cgColor
    layer.addSublayer(slash)
    units.textColor = gold
    units.textAlignment = .right
    item.contentMode = .scaleAspectFit
    item.layer.magnificationFilter = .nearest
    words.textAlignment = .center
    words.numberOfLines = 0
    for v in [item, title, units, words, team, cancel, apply, review, yes, no, advance] {
      addSubview(v)
    }
    team.indicatorStyle = .white
    for (i, row) in cards.enumerated() {
      team.addSubview(row)
      row.addAction(UIAction { [weak self] _ in self?.request?(.member(i)) }, for: .touchUpInside)
    }
    for (i, delta) in Self.deltas.enumerated() {
      let button = steps[i]
      button.setTitle(delta < 0 ? "−\(abs(delta))" : "+\(delta)", for: .normal)
      button.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 18, weight: .heavy)
      button.tintColor = gold
      button.backgroundColor = vanilla.withAlphaComponent(0.1)
      button.layer.cornerRadius = 11
      button.layer.cornerCurve = .continuous
      button.accessibilityLabel = (delta < 0 ? "Decrease by " : "Increase by ") + String(abs(delta))
      button.addAction(
        UIAction { [weak self] _ in self?.request?(.adjust(delta)) }, for: .touchUpInside)
      addSubview(button)
    }
    cancel.configure(title: "Cancel", symbol: "arrow.uturn.backward", selected: false)
    review.configure(title: "OK", symbol: "chevron.right", selected: true)
    cancel.addAction(UIAction { [weak self] _ in self?.request?(.back) }, for: .touchUpInside)
    review.addAction(UIAction { [weak self] _ in self?.request?(.review) }, for: .touchUpInside)
    apply.addAction(
      UIAction { [weak self] _ in
        guard let self, let notice else { return }
        request?(.apply(notice.cursor))
      }, for: .touchUpInside)
    yes.addAction(UIAction { [weak self] _ in self?.request?(.answer(0)) }, for: .touchUpInside)
    no.addAction(UIAction { [weak self] _ in self?.request?(.answer(1)) }, for: .touchUpInside)
    advance.tintColor = gold
    advance.accessibilityLabel = "Continue"
    advance.addAction(
      UIAction { [weak self] _ in
        if !UIAccessibility.isVoiceOverRunning { self?.press?(true) }
      }, for: .touchDown)
    advance.addAction(
      UIAction { [weak self] _ in self?.press?(false) },
      for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
    advance.addAction(
      UIAction { [weak self] _ in
        if UIAccessibility.isVoiceOverRunning { self?.request?(.advance) }
      }, for: .primaryActionTriggered)
  }
  required init?(coder: NSCoder) { fatalError() }

  func clear() {
    guard notice != nil else { return }
    press?(false)
    advance.imageView?.layer.removeAnimation(forKey: "wait")
    item.layer.removeAnimation(forKey: "use")
    notice = nil
    item.image = nil
    isHidden = true
  }

  func show(_ next: BagNotice, ready: Bool, picture: UIImage?) {
    let old = notice
    let changed = old?.mode != next.mode || old?.item != next.item
    let picking = next.mode == BagTarget
    let amount = next.mode == BagTossAmount
    let wasReady = isUserInteractionEnabled && !isHidden
    // Don't let a finger which landed on a different recipient commit
    // after a physical key or a pending cursor step moved the highlight.
    if changed || old?.cursor != next.cursor || !ready { apply.cancelTracking(with: nil) }
    notice = next
    isHidden = false
    isUserInteractionEnabled = ready
    if old?.item != next.item { item.image = picture }
    title.text = next.name
    words.text = next.message
    words.textAlignment = next.mode == BagMessage ? .left : .center
    units.text = amount ? "×\(next.quantity) / \(next.stock)" : nil
    if next.question {
      yes.configure(
        title: FieldMenuLabels.current.yes, symbol: next.mode == BagTossConfirm ? "trash.fill" : "checkmark",
        selected: next.choice == 0)
      no.configure(title: FieldMenuLabels.current.no, symbol: "arrow.uturn.backward", selected: next.choice == 1)
      yes.accessibilityHint = next.message
      no.accessibilityHint = "Keep the items"
    }
    for v in [yes, no] { v.isHidden = !next.question }
    for button in steps {
      button.isHidden = !amount
      button.accessibilityValue = "\(next.quantity) of \(next.stock)"
    }
    review.isHidden = !amount
    review.accessibilityHint = "Review tossing \(next.quantity) × \(next.name)"
    cancel.isHidden = !amount && !picking
    if picking || amount {
      cancel.configure(
        title: "Cancel", symbol: "arrow.uturn.backward", selected: picking && next.cursor == 7)
    }
    apply.isHidden = !picking || next.cursor == 7
    if !apply.isHidden {
      let verb = next.giving ? "Give" : "Use"
      let name = next.members[next.cursor].name
      apply.configure(
        title: verb, symbol: next.giving ? "arrow.up.forward" : "sparkles", selected: true)
      apply.accessibilityLabel =
        next.giving ? "Give \(next.name) to \(name)" : "Use \(next.name) on \(name)"
    }
    team.isHidden = next.members.isEmpty
    team.isScrollEnabled = picking
    if changed || old?.cursor != next.cursor || old?.members != next.members {
      for (i, row) in cards.enumerated() {
        row.isHidden = !next.members.indices.contains(i) || (!picking && next.cursor != i)
        if !row.isHidden {
          row.show(
            next.members[i], index: i, focused: picking && next.cursor == i, picking: picking)
        }
      }
    }
    advance.isHidden = !next.talking
    if !next.talking { advance.imageView?.layer.removeAnimation(forKey: "wait") }
    if next.talking && (changed || old?.waiting != next.waiting) {
      advance.setImage(
        UIImage(
          systemName: next.waiting ? "chevron.down.circle.fill" : "forward.fill",
          withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .bold)),
        for: .normal)
      advance.accessibilityLabel = next.waiting ? "Continue" : "Speed up text"
      advance.imageView?.layer.removeAnimation(forKey: "wait")
      if next.waiting && !UIAccessibility.isReduceMotionEnabled {
        let pulse = CABasicAnimation(keyPath: "transform.translation.y")
        pulse.fromValue = -2
        pulse.toValue = 3
        pulse.duration = 0.57
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        advance.imageView?.layer.add(pulse, forKey: "wait")
      }
    }
    if changed || old?.cursor != next.cursor {
      setNeedsLayout()
      layoutIfNeeded()
      if picking && next.cursor != 7 {
        team.scrollRectToVisible(
          cards[next.cursor].frame, animated: !changed && !UIAccessibility.isReduceMotionEnabled)
      }
      if changed {
        item.layer.removeAnimation(forKey: "use")
        for (i, button) in [cancel, review, apply, yes, no].filter({ !$0.isHidden }).enumerated() {
          button.paint(after: Double(i) * 0.025)
        }
        if !UIAccessibility.isReduceMotionEnabled {
          if next.mode == BagUsing {
            let lift = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            lift.values = [0, -0.16, 0.16, -0.07, 0]
            lift.duration = 0.48
            item.layer.add(lift, forKey: "use")
          }
          let enter = CABasicAnimation(keyPath: "transform.translation.x")
          enter.fromValue = 14
          enter.toValue = 0
          enter.duration = 0.2
          enter.timingFunction = CAMediaTimingFunction(name: .easeOut)
          title.layer.add(enter, forKey: "enter")
        }
      }
    }
    if ready && UIAccessibility.isVoiceOverRunning
      && ((next.waiting && old?.waiting != true) || (!next.talking && (changed || !wasReady)))
    {
      UIAccessibility.post(notification: .layoutChanged, argument: words)
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let notice, !bounds.isEmpty else { return }
    let g = BagPromptLayout(bounds, notice)
    let using = notice.mode == BagUsing
    let d = item.image == nil || using ? 0 : g.title.height
    let hero = min(158, bounds.height - g.title.height - 12)
    item.frame =
      using
      ? CGRect(
        x: bounds.midX - hero / 2, y: (bounds.height + g.title.height - hero) / 2,
        width: hero, height: hero)
      : CGRect(x: 0, y: 0, width: d, height: d)
    let w = notice.mode == BagTossAmount ? min(155, bounds.width * 0.36) : 0
    units.frame = CGRect(x: bounds.maxX - w - 7, y: 0, width: w, height: g.title.height)
    title.textAlignment = using ? .center : .left
    title.frame = CGRect(x: d + 5, y: 0, width: units.frame.minX - d - 8, height: g.title.height)
    let line = UIBezierPath()
    line.move(to: CGPoint(x: 3, y: g.title.maxY))
    line.addLine(to: CGPoint(x: bounds.width * 0.16, y: g.title.maxY - 4))
    line.addLine(to: CGPoint(x: bounds.width - 2, y: g.title.maxY - 3))
    line.addLine(to: CGPoint(x: bounds.width * 0.71, y: g.title.maxY))
    line.close()
    slash.path = line.cgPath
    words.font = .systemFont(ofSize: min(21, max(15, g.words.height / 4.1)), weight: .semibold)
    words.frame = notice.mode == BagMessage ? g.words.insetBy(dx: 10, dy: 0) : g.words
    let picking = notice.mode == BagTarget
    let resized = team.bounds.size != g.team.size
    team.frame = g.team
    let count = CGFloat(max(1, notice.members.count))
    let h = picking ? min(104, max(63, g.team.height / count)) : g.team.height
    let top = picking ? max(0, (g.team.height - h * count) / 2) : 0
    for (i, row) in cards.enumerated() where !row.isHidden {
      row.frame = CGRect(
        x: 0, y: top + (picking ? CGFloat(i) * h : 0), width: g.team.width, height: h)
    }
    team.contentSize = CGSize(
      width: g.team.width, height: picking ? h * CGFloat(notice.members.count) : h)
    if !picking {
      team.contentOffset = .zero
    } else if resized && notice.cursor != 7 {
      team.scrollRectToVisible(cards[notice.cursor].frame, animated: false)
    }
    for i in steps.indices { steps[i].frame = g.adjust(i) }
    cancel.frame = g.button(0)
    review.frame = g.button(1)
    apply.frame = g.button(1)
    yes.frame = g.button(0)
    no.frame = g.button(1)
    // Include the printed line in the press-and-hold target.
    advance.frame = g.words.union(g.buttons)
    advance.contentVerticalAlignment = .bottom
  }
}

final class BagHUD: UIView {
  private let inventory = UIView(), prompt = BagPromptView()
  private var titles: [String] { FieldMenuLabels.current.pockets }
  private let symbols = [
    "backpack.fill", "circle.lefthalf.filled", "opticaldisc", "leaf.fill", "key.fill",
  ]
  private let gradient = CAGradientLayer(), stripe = CAShapeLayer()
  private let header = caption(bagType(24)),
    detail = caption(.systemFont(ofSize: 15, weight: .medium))
  private let icon = UIImageView(), close = UIButton(type: .system)
  private let moveStack = UIButton(type: .system)
  private let tabs = (0..<5).map { _ in UIButton(type: .system) }
  private let scroll = UIScrollView()
  private let lines = (0..<8).map { _ in BagRow() }
  private let earlier = UIButton(type: .system), later = UIButton(type: .system)
  private let veil = UIControl(), name = caption(bagType(23))
  private let commands = (0..<6).map { _ in StartRow() }
  private let feedback = UIImpactFeedbackGenerator(style: .soft)
  private var space = CGRect.zero
  private var page: BagPage?
  private weak var menu: BagMenu?

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = deepBlue
    clipsToBounds = true
    isHidden = true
    gradient.colors = [
      UIColor(red: 0.06, green: 0.27, blue: 0.31, alpha: 1).cgColor, deepBlue.cgColor,
    ]
    gradient.startPoint = .zero
    gradient.endPoint = CGPoint(x: 0.53, y: 1)
    layer.addSublayer(gradient)
    stripe.fillColor = gold.cgColor
    addSubview(inventory)
    inventory.layer.addSublayer(stripe)
    detail.numberOfLines = 3
    icon.contentMode = .scaleAspectFit
    icon.layer.magnificationFilter = .nearest
    for v in [header, detail, icon, close, scroll] { inventory.addSubview(v) }
    close.setImage(
      UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(weight: .heavy)),
      for: .normal)
    moveStack.setImage(UIImage(systemName: "arrow.up.arrow.down"), for: .normal)
    moveStack.tintColor = gold
    moveStack.accessibilityLabel = "Move stack"
    moveStack.addAction(UIAction { [weak self] _ in self?.request(.move) }, for: .touchUpInside)
    inventory.addSubview(moveStack)
    close.tintColor = vanilla
    close.accessibilityLabel = "Close bag"
    close.addAction(UIAction { [weak self] _ in self?.request(.back) }, for: .touchUpInside)
    for (i, tab) in tabs.enumerated() {
      tab.accessibilityLabel = titles[i]
      tab.setImage(
        UIImage(
          systemName: symbols[i],
          withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .bold)),
        for: .normal)
      tab.addAction(UIAction { [weak self] _ in self?.request(.pocket(i)) }, for: .touchUpInside)
      inventory.addSubview(tab)
    }
    scroll.indicatorStyle = .white
    for (i, line) in lines.enumerated() {
      line.addAction(
        UIAction { [weak self] _ in
          guard let self, let page else { return }
          let row = page.first + i
          if page.list, !page.moving, !page.blending, row == page.count - 1 {
            self.request(.back)
          } else {
            self.request(.row(row))
          }
        }, for: .touchUpInside)
      scroll.addSubview(line)
    }
    for up in [true, false] {
      let button = up ? earlier : later
      button.tintColor = gold
      button.setImage(UIImage(systemName: up ? "chevron.up" : "chevron.down"), for: .normal)
      button.accessibilityLabel = up ? "Previous items" : "More items"
      button.addAction(
        UIAction { [weak self] _ in
          guard let self, let page else { return }
          self.request(.scroll(up ? page.first - 1 : page.first + page.rows.count))
        }, for: .touchUpInside)
      scroll.addSubview(button)
    }
    veil.backgroundColor = deepBlue.withAlphaComponent(0.85)
    veil.addAction(UIAction { [weak self] _ in self?.request(.back) }, for: .touchUpInside)
    inventory.addSubview(veil)
    inventory.addSubview(name)
    for (i, button) in commands.enumerated() {
      button.addAction(
        UIAction { [weak self] _ in
          guard let self, let page else { return }
          if !page.blending, page.actions.indices.contains(i), page.actions[i] == 4 {
            self.request(.back)
          } else {
            self.request(.action(i))
          }
        }, for: .touchUpInside)
      inventory.addSubview(button)
    }
    prompt.request = { [weak self] in self?.request($0) }
    prompt.press = { [weak self] in self?.menu?.press($0) }
    addSubview(prompt)
  }
  required init?(coder: NSCoder) { fatalError() }
  private func request(_ intent: BagMenu.Request) {
    feedback.impactOccurred(intensity: 0.48)
    menu?.select(intent)
  }

  func arrange(_ layout: Layout, available: CGRect) {
    frame = layout.mode == .field ? available : layout.screen
    space = available.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: 10, dy: 4)
    if space.width > 600 { space = space.insetBy(dx: (space.width - 600) / 2, dy: 0) }
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let page, !space.isEmpty else { return }
    gradient.frame = bounds
    inventory.frame = bounds
    prompt.frame = space
    guard page.notice == nil else { return }
    let wide = space.width > 400
    let step = min(55, (space.width - (wide ? 180 : 0)) / 5)
    let y = space.minY + (wide || page.singlePocket ? 0 : 41)
    let sx = wide ? space.maxX - 42 - 5 * step : space.midX - 2.5 * step
    header.frame = CGRect(
      x: space.minX + 6, y: space.minY,
      width: (wide && !page.singlePocket ? sx : space.maxX - 50) - space.minX - 8,
      height: 44)
    moveStack.frame = CGRect(x: space.maxX - 88, y: space.minY, width: 44, height: 44)
    if !moveStack.isHidden { header.frame.size.width -= 44 }
    close.frame = CGRect(x: space.maxX - 44, y: space.minY, width: 44, height: 44)
    for i in tabs.indices {
      tabs[i].frame = CGRect(x: sx + CGFloat(i) * step, y: y, width: step, height: 44)
    }
    let tab = tabs[page.pocket].frame
    let line = UIBezierPath()
    line.move(to: CGPoint(x: tab.minX + 4, y: tab.maxY))
    line.addLine(to: CGPoint(x: tab.minX + 12, y: tab.maxY - 4))
    line.addLine(to: CGPoint(x: tab.maxX - 4, y: tab.maxY - 5))
    line.addLine(to: CGPoint(x: tab.maxX - 14, y: tab.maxY - 1))
    line.close()
    stripe.path = line.cgPath
    let foot = min(66, space.height * 0.2)
    icon.frame = CGRect(x: space.minX, y: space.maxY - foot, width: foot, height: foot)
    detail.frame = CGRect(
      x: icon.frame.maxX + 6, y: icon.frame.minY, width: space.width - foot - 12, height: foot)
    let top = y + 49
    scroll.frame = CGRect(
      x: space.minX, y: top, width: space.width, height: max(1, icon.frame.minY - top - 3))
    let w = space.width
    let h = min(60, max(44, scroll.bounds.height / CGFloat(max(page.rows.count, 5))))
    var row: CGFloat = 0
    earlier.frame = CGRect(x: 0, y: 0, width: w, height: 44)
    if !earlier.isHidden { row += 44 }
    for i in page.rows.indices {
      lines[i].frame = CGRect(x: 0, y: row, width: w, height: h)
      row += h
    }
    later.frame = CGRect(x: 0, y: row, width: w, height: 44)
    if !later.isHidden { row += 44 }
    scroll.contentSize = CGSize(width: w, height: row)
    veil.frame = bounds
    let count = commands.filter { !$0.isHidden }.count
    let columns = count * 48 > Int(space.height - 40) ? 2 : 1
    let rows = max(1, (count + columns - 1) / columns)
    let height = min(58, (space.height - 37) / CGFloat(rows))
    let width = min(207, space.width / CGFloat(columns))
    let anchor = space.midY - (CGFloat(rows) * height + 34) / 2
    name.frame = CGRect(x: space.minX + 9, y: anchor, width: space.width - 18, height: 34)
    name.textAlignment = .right
    var n = 0
    for button in commands where !button.isHidden {
      button.frame = CGRect(
        x: space.maxX - width * CGFloat(columns - n / rows),
        y: anchor + 34 + CGFloat(n % rows) * height, width: width, height: height)
      n += 1
    }
  }

  private func readIcon() -> UIImage? {
    var pixels = [UInt32](repeating: 0, count: 1024)
    guard bagIconRead(&pixels) else { return nil }
    return bagImage(pixels.withUnsafeBytes { Data($0) })
  }

  func update(_ model: BagMenu?) {
    if menu !== model { menu?.press(false) }
    menu = model
    guard let next = model?.page else {
      prompt.clear()
      page = nil
      isHidden = true
      return
    }
    // Follow the outgoing battle palette even when the rows are unchanged.
    let lift = UIAccessibility.isReduceMotionEnabled ? 0 : CGFloat(model?.lift ?? 0)
    if inventory.bounds.origin.y != -lift { inventory.bounds.origin.y = -lift }
    let prior = page
    guard next != prior else { return }
    page = next
    isHidden = false
    inventory.isHidden = next.notice != nil
    inventory.isUserInteractionEnabled = next.ready
    if let notice = next.notice {
      if prior?.notice == nil {
        setNeedsLayout()
        layoutIfNeeded()
      }
      var picture = prior == nil ? readIcon() : prior?.notice == nil ? icon.image : nil
      if notice.mode == BagUsing, next.pocket == 4 {
        // The Bag OBJ slots are already gone. Use the ROM item sheet
        // even if the display skipped the selected row during replay.
        var name = [CChar](repeating: 0, count: 48)
        var detail = [CChar](repeating: 0, count: 256)
        var pixels = [UInt32](repeating: 0, count: 576)
        if marketProductRead(Int32(notice.item), &name, &detail, &pixels) {
          picture = bagImage(pixels.withUnsafeBytes { Data($0) }, size: 24)
        }
      }
      prompt.show(notice, ready: next.ready, picture: picture)
      return
    }
    prompt.clear()
    moveStack.isHidden = !next.canMove
    close.isHidden = next.blending
    close.accessibilityLabel = next.moving ? "Cancel move" : "Close bag"
    header.text =
      next.pyramid != PyramidNone
      ? (next.moving ? "MOVE STACK" : "PYRAMID BAG")
      : next.blending
        ? "BLEND A BERRY"
        : next.planting
          ? cartridgeText(0x0827_4526, until: 0xac).uppercased() : titles[next.pocket].uppercased()
    stripe.isHidden = next.singlePocket
    detail.text = next.detail == "Return to the field." ? FieldMenuLabels.current.backToField : next.detail
    icon.image = readIcon()
    for (i, tab) in tabs.enumerated() {
      tab.isHidden = next.singlePocket
      tab.tintColor = next.pocket == i ? gold : vanilla.withAlphaComponent(0.75)
      tab.accessibilityTraits = next.pocket == i ? [.selected, .button] : .button
      tab.isUserInteractionEnabled = next.list
    }
    for (i, line) in lines.enumerated() {
      line.isHidden = i >= next.rows.count
      // The mandatory ingredient picker ignores both Close Bag and B.
      line.isEnabled = !next.blending || next.first + i != next.count - 1
      line.alpha = line.isEnabled ? 1 : 0.5
      if !line.isHidden {
        let index = next.first + i
        let row =
          next.moving && index == next.count - 1
          ? BagLine(name: "Place last", stock: 0) : next.rows[i]
        line.set(row, focused: index == next.cursor)
      }
      line.accessibilityHint =
        next.moving && next.first + i < next.count - 1
        ? "Insert before this item"
        : next.planting && next.first + i < next.count - 1 ? "Plant this berry" : nil
    }
    earlier.isHidden = next.first == 0
    later.isHidden = next.first + next.rows.count == next.count
    veil.isHidden = next.list
    name.isHidden = next.list
    scroll.accessibilityElementsHidden = !next.list
    close.accessibilityElementsHidden = !next.list
    for tab in tabs { tab.accessibilityElementsHidden = !next.list }
    name.text = next.rows[next.cursor - next.first].name
    for (i, button) in commands.enumerated() {
      button.isHidden = i >= next.actions.count || next.actions[i] == 14
      if button.isHidden { continue }
      let action: (String, String)
      switch next.actions[i] {
      case 0, 5: action = ("Use", "sparkles")
      case 1: action = ("Toss", "trash.fill")
      case 2: action = ("Register", "bookmark.fill")
      case 3, 12: action = ("Give", "arrow.up.forward")
      case 6: action = ("Check", "magnifyingglass")
      case 7: action = ("Walk", "figure.walk")
      case 8: action = ("Deselect", "bookmark.slash.fill")
      case 9: action = ("Check Tag", "tag.fill")
      case 10, 13: action = ("Confirm", "checkmark")
      case 11: action = ("Show", "eye")
      default: action = ("Cancel", "arrow.uturn.backward")
      }
      let blocked = next.blocked(i)
      button.configure(title: action.0, symbol: blocked ? "lock.fill" : action.1,
                       selected: next.selected == i)
      button.isEnabled = !blocked
      button.alpha = blocked ? 0.55 : 1
      button.accessibilityHint = blocked ? "You can’t catch a trainer’s Pokémon." : nil
    }
    setNeedsLayout()
    layoutIfNeeded()
    let changedPocket = next.pocket != prior?.pocket
    let animated = !UIAccessibility.isReduceMotionEnabled
    if changedPocket { scroll.setContentOffset(.zero, animated: false) }
    scroll.scrollRectToVisible(
      lines[next.cursor - next.first].frame, animated: animated && !changedPocket)
    if changedPocket && animated && next.entry == BagPublished {
      let brush = CABasicAnimation(keyPath: "opacity")
      brush.fromValue = 0
      brush.toValue = 1
      brush.duration = 0.21
      scroll.layer.add(brush, forKey: "pocket")
    }
    if next.actions != prior?.actions {
      for (i, button) in commands.enumerated() where !button.isHidden {
        button.paint(after: Double(i) * 0.018)
      }
    }
  }
}
