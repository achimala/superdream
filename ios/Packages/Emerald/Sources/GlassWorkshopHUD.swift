import UIKit

final class GlassWorkshopHUD: ArcadeBezel {
  var swipeItems: [UIView] { rows }
  private let prompt = arcadeText(21, arcadeMint)
  private let pipe = GlassPipe()
  private let rows = (0..<8).map { _ in StartRow() }
  private weak var menu: GlassWorkshop?
  private var page: GlassWorkshop.Page?

  override init(frame: CGRect) {
    super.init(frame: frame)
    prompt.numberOfLines = 2
    prompt.textAlignment = .center
    addSubview(prompt)
    addSubview(pipe)
    for (i, row) in rows.enumerated() {
      addSubview(row)
      row.addAction(
        UIAction { [weak self] _ in
          self?.feedback.impactOccurred(intensity: 0.42)
          self?.menu?.select(i)
        }, for: .touchUpInside)
    }
  }

  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard page != nil, !area.isEmpty else { return }
    let columns = area.height < 440 ? 2 : 1
    let count = CGFloat(rows.count / columns)
    let h = min(58, max(1, (area.height - 88) / count))
    let w = min(420, area.width / CGFloat(columns))
    let top = area.midY + 44 - count * h / 2
    pipe.frame = CGRect(x: area.midX - 90, y: area.midY - 48, width: 180, height: 82)
    let center = pipe.isHidden ? area.midY - 26 : pipe.frame.maxY
    prompt.frame = CGRect(
      x: area.minX, y: rows[0].isHidden ? center : top - 52,
      width: area.width, height: 52)
    for (i, row) in rows.enumerated() {
      row.frame = CGRect(
        x: area.midX + (CGFloat(i % columns) - CGFloat(columns) / 2) * w,
        y: top + CGFloat(i / columns) * h, width: w, height: h)
    }
  }

  func update(_ model: GlassWorkshop?) {
    menu = model
    guard let next = model?.page else {
      isHidden = true
      page = nil
      return
    }
    guard page != next else { return }
    let opening = page?.labels.isEmpty != false
    page = next
    isHidden = false
    title.text = cartridgeText(0x085b_8d60).capitalized
    ledger.text = "Ash  \(next.ash)"
    prompt.text = next.message
    pipe.isHidden = next.cursor >= 0 || next.heat < 0
    let glow = CGFloat(max(0, next.heat)) / 16
    pipe.glow = glow
    prompt.textColor = pipe.isHidden ? arcadeMint : arcadeGold
    prompt.layer.shadowColor = arcadeGold.cgColor
    prompt.layer.shadowOffset = .zero
    prompt.layer.shadowOpacity = Float(glow)
    prompt.layer.shadowRadius = 12 * glow
    for (i, row) in rows.enumerated() {
      row.isHidden = next.cursor < 0
      guard !row.isHidden else { continue }
      let symbol = i == 7 ? "arrow.uturn.backward" : i < 5 ? "music.note" : "house.fill"
      row.configure(title: next.labels[i], symbol: symbol, selected: next.cursor == i)
      row.isEnabled = next.ready
    }
    setNeedsLayout()
    layoutIfNeeded()
    if opening && next.cursor >= 0 {
      for (i, row) in rows.enumerated() { row.paint(after: Double(i) * 0.02) }
    }
  }
}

// The palette coefficient follows the two fades around the worker's pause.
private final class GlassPipe: UIView {
  var glow: CGFloat = 0 { didSet { setNeedsDisplay() } }

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    isUserInteractionEnabled = false
  }

  required init?(coder: NSCoder) { fatalError() }

  override func draw(_ rect: CGRect) {
    guard let ink = UIGraphicsGetCurrentContext() else { return }
    ink.translateBy(x: bounds.midX, y: bounds.midY)
    ink.rotate(by: 0.18)
    ink.setLineCap(.round)
    ink.setStrokeColor(arcadePaper.cgColor)
    ink.setLineWidth(6)
    ink.strokeLineSegments(between: [CGPoint(x: -77, y: 0), .zero])
    let r = 15 + glow * 10
    let glass = CGRect(x: -6, y: -r, width: 2 * r + 8, height: 2 * r)
    ink.setShadow(offset: .zero, blur: 18 * glow, color: arcadeGold.cgColor)
    ink.setFillColor(UIColor(red: 1, green: 0.35 + 0.45 * glow, blue: 0.19, alpha: 1).cgColor)
    ink.fillEllipse(in: glass)
    ink.setShadow(offset: .zero, blur: 0, color: nil)
    ink.setLineWidth(3)
    ink.addArc(
      center: CGPoint(x: glass.midX, y: 0), radius: r * 0.7,
      startAngle: -.pi * 0.75, endAngle: -.pi * 0.36, clockwise: false)
    ink.strokePath()
  }
}
