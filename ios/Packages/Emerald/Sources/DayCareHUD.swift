import UIKit

private let sun = UIColor(red: 1, green: 0.81, blue: 0.34, alpha: 1)
private let dusk = UIColor(red: 0.03, green: 0.06, blue: 0.13, alpha: 1)
private func type(_ size: CGFloat) -> UILabel {
  let v = UILabel()
  v.font =
    UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size) ?? .boldSystemFont(ofSize: size)
  v.adjustsFontSizeToFitWidth = true
  v.minimumScaleFactor = 0.60
  v.textColor = .white
  return v
}

private final class CareCard: UIControl {
  private let name = type(24), distance = type(14), level = type(22)
  private let mark = UIImageView(image: UIImage(systemName: "leaf.fill"))
  override init(frame: CGRect) {
    super.init(frame: frame)
    isAccessibilityElement = true
    layer.cornerRadius = 19
    layer.cornerCurve = .continuous
    layer.shadowOpacity = 0.32
    layer.shadowRadius = 2
    layer.shadowOffset = CGSize(width: 0, height: 4)
    for v in [name, distance, level, mark] {
      v.isUserInteractionEnabled = false
      addSubview(v)
    }
    distance.textColor = UIColor.white.withAlphaComponent(0.81)
    mark.tintColor = sun
    mark.contentMode = .scaleAspectFit
    level.textAlignment = .right
    level.textColor = sun
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layoutSubviews() {
    super.layoutSubviews()
    let wide = bounds.width > 320
    let x: CGFloat = wide ? 64 : 44
    mark.frame = CGRect(x: 14, y: bounds.midY - 14, width: x - 24, height: 28)
    name.frame = CGRect(x: x, y: bounds.midY - 23, width: bounds.width - x - 88, height: 27)
    distance.frame = CGRect(x: x, y: bounds.midY + 3, width: bounds.width - x - 88, height: 18)
    level.frame = CGRect(x: bounds.width - 88, y: bounds.midY - 15, width: 70, height: 30)
  }
  func show(_ guest: DayCare.Guest, selected: Bool) {
    name.text = guest.name
    distance.text = guest.steps.formatted() + " STEPS IN CARE"
    level.text = "Lv. " + String(guest.level)
    backgroundColor = selected ? UIColor(red: 0.81, green: 0.06, blue: 0.19, alpha: 1) : dusk
    accessibilityLabel = guest.name
    accessibilityValue = "Level \(guest.level), \(guest.steps) steps in care"
    accessibilityTraits = selected ? [.selected, .button] : .button
  }
}

final class DayCareHUD: UIView {
  var swipeItems: [UIView] { [cards[0], cards[1], exit] }
  private let gradient = CAGradientLayer()
  private let heading = type(22), prompt = type(19)
  private let cards = [CareCard(), CareCard()], exit = StartRow()
  private weak var menu: DayCare?
  private var page: DayCare.Page?
  private var area = CGRect.zero
  private let haptic = UISelectionFeedbackGenerator()

  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    clipsToBounds = true
    backgroundColor = dusk
    gradient.colors = [UIColor(red: 0.07, green: 0.33, blue: 0.30, alpha: 1).cgColor, dusk.cgColor]
    gradient.startPoint = .zero
    gradient.endPoint = CGPoint(x: 0.71, y: 1)
    layer.addSublayer(gradient)
    heading.text = "DAY CARE   /   ROUTE 117"
    heading.textColor = sun
    addSubview(heading)
    addSubview(prompt)
    for (i, v) in (cards as [UIControl] + [exit]).enumerated() {
      addSubview(v)
      v.addAction(
        UIAction { [weak self] _ in
          self?.haptic.selectionChanged()
          self?.menu?.select(i)
        }, for: .touchUpInside)
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  func arrange(_ layout: Layout, available: CGRect) {
    frame = layout.mode == .field ? available : layout.screen
    area = available.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: 12, dy: 5)
    setNeedsLayout()
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    guard !area.isEmpty else { return }
    gradient.frame = bounds
    let w = min(440, area.width)
    let h = min(104, max(52, (area.height - 118) / 2))
    let x = area.midX - w / 2
    let y = area.midY - h - 59
    heading.frame = CGRect(x: x + 6, y: y, width: w - 12, height: 26)
    prompt.frame = CGRect(x: x + 6, y: y + 26, width: w - 12, height: 27)
    for (i, v) in cards.enumerated() {
      v.frame = CGRect(x: x, y: y + 56 + CGFloat(i) * h, width: w, height: h - 6)
    }
    exit.frame = CGRect(x: area.midX - 95, y: y + 2 * h + 60, width: 190, height: 52)
  }
  func update(_ model: DayCare?) {
    menu = model
    guard let next = model?.page else {
      page = nil
      isHidden = true
      return
    }
    let old = page
    if old == next { return }
    page = next
    isHidden = false
    prompt.text = next.question
    exit.configure(title: "Exit", symbol: "arrow.uturn.backward", selected: next.cursor == 2)
    for (i, v) in cards.enumerated() {
      v.show(next.guests[i], selected: next.cursor == i)
      guard !UIAccessibility.isReduceMotionEnabled, old == nil || next.cursor == i else { continue }
      let pulse = CAKeyframeAnimation(keyPath: "transform.scale")
      pulse.values = [0.96, 1.016, 1]
      pulse.duration = 0.23
      v.layer.add(pulse, forKey: "focus")
    }
    if old == nil { exit.paint(after: 0.07) }
  }
}
