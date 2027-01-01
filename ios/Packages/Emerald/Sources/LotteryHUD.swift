import UIKit

private final class LotoTicket: UIView {
  private let slots = (0..<5).map { _ in arcadeText(52, arcadeInk) }
  private let banner = arcadeText(17, arcadeInk)
  private let scan = CAGradientLayer()
  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    contentMode = .redraw
    layer.shadowColor = UIColor.black.cgColor
    layer.shadowOpacity = 0.55
    layer.shadowOffset = CGSize(width: 0, height: 5)
    layer.shadowRadius = 6
    isAccessibilityElement = true
    accessibilityLabel = "Loto Ticket"
    banner.text = "POKéMON    /    LOTO TICKET"
    banner.textAlignment = .center
    addSubview(banner)
    for slot in slots {
      slot.textAlignment = .center
      slot.clipsToBounds = true
      slot.layer.cornerCurve = .continuous
      slot.backgroundColor = arcadePaper
      slot.layer.borderWidth = 1.5
      slot.layer.borderColor = arcadeInk.withAlphaComponent(0.68).cgColor
      addSubview(slot)
    }
    scan.colors = [
      UIColor.clear.cgColor, UIColor.white.withAlphaComponent(0.76).cgColor, UIColor.clear.cgColor,
    ]
    scan.startPoint = CGPoint(x: 0, y: 0.45)
    scan.endPoint = CGPoint(x: 1, y: 0.55)
    scan.isHidden = true
    layer.addSublayer(scan)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layoutSubviews() {
    super.layoutSubviews()
    let w = bounds.width
    let h = bounds.height
    let width = w * 0.154
    banner.frame = CGRect(x: 24, y: h * 0.035, width: w - 48, height: h * 0.22)
    for (i, slot) in slots.enumerated() {
      slot.frame = CGRect(
        x: w * 0.115 + CGFloat(i) * width + 2, y: h * 0.29, width: width - 4, height: h * 0.56)
      slot.layer.cornerRadius = h * 0.06
      slot.font = .monospacedDigitSystemFont(ofSize: h * 0.42, weight: .black)
    }
    scan.frame = CGRect(x: w * 0.11, y: h * 0.29, width: w * 0.16, height: h * 0.56)
  }
  override func draw(_ rect: CGRect) {
    guard let c = UIGraphicsGetCurrentContext(), !bounds.isEmpty else { return }
    let w = bounds.width
    let h = bounds.height
    let card = UIBezierPath(roundedRect: bounds, cornerRadius: 12)
    card.usesEvenOddFillRule = true
    // Semicircular punch cuts and perforations on both ends.
    for x in [CGFloat(0), w] {
      card.append(UIBezierPath(ovalIn: CGRect(x: x - 11, y: h * 0.5 - 11, width: 22, height: 22)))
    }
    card.addClip()
    let color = CGGradient(
      colorsSpace: CGColorSpaceCreateDeviceRGB(),
      colors: [arcadeGold.cgColor, arcadePaper.cgColor, arcadeGold.cgColor] as CFArray,
      locations: [0, 0.51, 1])!
    c.drawLinearGradient(color, start: .zero, end: CGPoint(x: w, y: h), options: [])
    c.setStrokeColor(arcadeInk.withAlphaComponent(0.46).cgColor)
    c.setLineDash(phase: 1, lengths: [3, 4])
    for x in [w * 0.07, w * 0.93] {
      c.move(to: CGPoint(x: x, y: 0))
      c.addLine(to: CGPoint(x: x, y: h))
    }
    c.strokePath()
  }
  func show(_ p: Lottery.Page) {
    accessibilityValue =
      p.number < 0 ? "Undrawn" : p.digits.map { String($0) }.joined(separator: " ")
    let reduce = UIAccessibility.isReduceMotionEnabled
    let busy = p.picking || p.checking
    if busy && !reduce && scan.animation(forKey: "draw") == nil {
      scan.isHidden = false
      let a = CABasicAnimation(keyPath: "transform.translation.x")
      a.fromValue = 0
      a.toValue = bounds.width * 0.62
      a.duration = 0.78
      a.autoreverses = true
      a.repeatCount = .infinity
      a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      scan.add(a, forKey: "draw")
    } else if !busy || reduce {
      scan.removeAnimation(forKey: "draw")
      scan.isHidden = true
    }
    for (i, digit) in p.digits.enumerated() {
      let slot = slots[i]
      let new = String(digit)
      let matched = i >= 5 - p.matching
      let reveal = slot.text != new && p.number >= 0
      let accent = matched && slot.backgroundColor != arcadeMint
      slot.text = new
      slot.backgroundColor = matched ? arcadeMint : arcadePaper
      if !reduce && (reveal || accent) {
        let stamp = CAKeyframeAnimation(keyPath: "transform.scale")
        stamp.values = [0.78, 1.06, 1]
        stamp.keyTimes = [0, 0.72, 1]
        stamp.beginTime = CACurrentMediaTime() + 0.045 * Double(matched ? 4 - i : i)
        stamp.duration = 0.26
        slot.layer.add(stamp, forKey: "stamp")
      }
    }
  }
  func reset() {
    scan.removeAnimation(forKey: "draw")
    scan.isHidden = true
    for slot in slots { slot.layer.removeAnimation(forKey: "stamp") }
  }
}

final class LotteryHUD: ArcadeBezel {
  var swipeItems: [UIView] { rows }
  private let ticket = LotoTicket()
  private let prompt = arcadeText(22)
  private let rows = [StartRow(), StartRow()]
  private weak var model: Lottery?
  private var page: Lottery.Page?

  override init(frame: CGRect) {
    super.init(frame: frame)
    title.text = "LILYCOVE"
    ledger.text = "LOTTERY"
    prompt.textAlignment = .center
    prompt.numberOfLines = 2
    addSubview(ticket)
    addSubview(prompt)
    for (i, row) in rows.enumerated() {
      row.addAction(
        UIAction { [weak self] _ in
          self?.model?.select(i)
          self?.feedback.impactOccurred(intensity: 0.42)
        }, for: .touchUpInside)
      addSubview(row)
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let p = page, !area.isEmpty else { return }
    let h = min(160, area.width * 0.37, max(64, area.height - 178))
    let w = min(area.width, h * 3)
    let top = area.midY - (h + 121) / 2 + 18
    ticket.frame = CGRect(x: area.midX - w / 2, y: top, width: w, height: h)
    prompt.frame = CGRect(x: area.minX, y: ticket.frame.maxY + 3, width: area.width, height: 62)
    let n: CGFloat = p.choice < 0 ? 1 : 2
    let width = min(n == 1 ? 230 : 180, area.width / n)
    for (i, v) in rows.enumerated() {
      v.frame = CGRect(
        x: area.midX + (CGFloat(i) - n / 2) * width, y: prompt.frame.maxY, width: width, height: 54)
    }
  }
  func update(_ model: Lottery?) {
    self.model = model
    guard let p = model?.page else {
      if page != nil { ticket.reset() }
      page = nil
      isHidden = true
      return
    }
    let old = page
    if old == p { return }
    page = p
    isHidden = false
    prompt.text = p.prompt
    if old?.choice != p.choice || old?.enabled != p.enabled || old?.checking != p.checking
      || old?.picking != p.picking
    {
      for (i, row) in rows.enumerated() {
        row.isHidden = (i == 1 && p.choice < 0) || p.checking || p.picking
        row.isEnabled = p.enabled
        row.alpha = p.enabled ? 1 : 0.38
        row.configure(
          title: p.choice < 0 ? "Continue" : i == 0 ? "Yes" : "No",
          symbol: p.choice < 0 ? "chevron.right" : i == 0 ? "checkmark" : "arrow.uturn.backward",
          selected: i == max(0, p.choice))
      }
      setNeedsLayout()
      layoutIfNeeded()
    }
    if old?.number != p.number || old?.matching != p.matching || old?.checking != p.checking
      || old?.picking != p.picking
    {
      ticket.show(p)
      if p.matching > 0 && old?.matching != p.matching {
        feedback.impactOccurred(intensity: p.matching == 5 ? 1 : 0.7)
      }
    }
  }
}
