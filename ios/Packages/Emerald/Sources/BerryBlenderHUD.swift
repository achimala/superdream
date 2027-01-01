import CoreGraphics
import CoreText
import Foundation

#if canImport(UIKit)
  import UIKit
  private typealias BlenderFont = UIFont
#else
  import AppKit
  private typealias BlenderFont = NSFont
#endif

struct BlenderHits {
  private(set) var marks = [Int: (frame: Int, mark: String)]()

  mutating func update(from old: BerryBlender.Page?, to page: BerryBlender.Page) {
    guard let old, page.phase == BlendSpin, old.phase == BlendSpin, page.frames >= old.frames else {
      marks.removeAll()
      return
    }
    for (i, (a, b)) in zip(old.players, page.players).enumerated() {
      if b.perfect > a.perfect {
        marks[i] = (page.frames, "◎")
      } else if b.good > a.good {
        marks[i] = (page.frames, "○")
      } else if b.miss > a.miss {
        marks[i] = (page.frames, "×")
      }
    }
  }
}

struct BlenderInk {
  typealias Page = BerryBlender.Page
  let g: CGContext
  let bounds: CGRect
  let hits: [Int: (frame: Int, mark: String)]
  private let arcadeInk = CGColor(red: 0.028, green: 0.038, blue: 0.10, alpha: 1)
  private let arcadePaper = CGColor(red: 1, green: 0.973, blue: 0.88, alpha: 1)
  private let arcadeGold = CGColor(red: 1, green: 0.81, blue: 0.32, alpha: 1)
  private let arcadeMint = CGColor(red: 0.33, green: 0.94, blue: 0.76, alpha: 1)
  private let berry = CGColor(red: 1, green: 0.35, blue: 0.43, alpha: 1)
  private let enamel = CGColor(red: 0.16, green: 0.24, blue: 0.35, alpha: 1)

  private func label(_ text: String, _ box: CGRect, _ color: CGColor, _ size: CGFloat) {
    let font =
      BlenderFont.monospacedDigitSystemFont(ofSize: min(size, box.height), weight: .heavy) as CTFont
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: text,
        attributes: [
          NSAttributedString.Key(kCTFontAttributeName as String): font,
          NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]))
    let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    g.saveGState()
    g.translateBy(x: box.midX, y: box.midY + CTFontGetCapHeight(font) / 2)
    g.scaleBy(x: min(1, box.width / max(1, width)), y: -1)
    g.textMatrix = .identity
    g.textPosition = CGPoint(x: -width / 2, y: 0)
    CTLineDraw(line, g)
    g.restoreGState()
  }

  private func rounded(_ box: CGRect, _ radius: CGFloat, _ color: CGColor) {
    g.setFillColor(color)
    g.addPath(CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil))
    g.fillPath()
  }

  private func table(_ p: Page) {
    let rank = p.phase == BlendRank
    let width = bounds.width
    let height = min(50, bounds.height / CGFloat(p.players.count + 1))
    let y = bounds.midY - height * CGFloat(p.players.count + 1) / 2
    func row(_ line: Int, _ name: String, _ values: [String], _ color: CGColor) {
      let top = y + height * CGFloat(line)
      if line > 0 {
        rounded(
          CGRect(x: 0, y: top + 1, width: width, height: height - 2),
          9, color.copy(alpha: 0.11)!)
      }
      let size = min(21, height * 0.64)
      label(name, CGRect(x: 3, y: top, width: width * 0.41 - 6, height: height), color, size)
      let column = width * 0.59 / CGFloat(values.count)
      for (i, value) in values.enumerated() {
        label(
          value,
          CGRect(
            x: width * 0.41 + column * CGFloat(i) + 2, y: top,
            width: column - 4, height: height), color, size)
      }
    }
    row(0, "Trainer", rank ? ["Perfect", "Good", "Miss"] : ["Berry"], arcadeGold)
    for a in p.players {
      row(
        a.rank, "\(a.rank)  \(a.name)",
        rank ? ["\(a.perfect)", "\(a.good)", "\(a.miss)"] : [a.berry],
        a.rank == p.players.first?.rank ? arcadeMint : arcadePaper)
    }
  }

  func draw(_ p: Page) {
    g.saveGState()
    defer { g.restoreGState() }
    if p.phase == BlendRank || p.phase == BlendResults {
      table(p)
      return
    }
    let playing = p.phase == BlendSpin
    let field = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - (playing ? 49 : 0))
    let r = min(field.width * 0.268, field.height * 0.49)
    guard r > 0 else { return }
    let cx = field.midX
    let cy = field.midY
    let turn = CGFloat.pi * 2
    func disc(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ color: CGColor) {
      g.setFillColor(color)
      g.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }
    g.saveGState()
    g.translateBy(x: cx, y: cy)
    g.scaleBy(x: r / 100, y: r / 100)
    disc(0, 3, 97, arcadeInk)
    disc(0, 0, 96, enamel)
    disc(0, 0, 91, arcadeInk)
    if p.phase == BlendAward && (1...14).contains(p.blockColor) {
      for i in 0..<12 {
        g.rotate(by: turn / 12)
        disc(0, -78, i % 3 == 0 ? 5 : 2, i % 3 == 0 ? arcadeGold : arcadeMint)
      }
      g.scaleBy(x: 4, y: 4)
      g.translateBy(x: -15, y: -15)
      BerryCaseInk.draw(g, color: p.blockColor)
      g.restoreGState()
      return
    }
    if p.progress > 0 {
      g.setStrokeColor(arcadeMint)
      g.setLineWidth(5)
      g.addArc(
        center: .zero, radius: 93, startAngle: -.pi / 2,
        endAngle: -.pi / 2 + turn * CGFloat(p.progress) / 1000, clockwise: false)
      g.strokePath()
    }
    g.saveGState()
    g.rotate(by: -turn * CGFloat(p.angle) / 65536)
    disc(0, 0, 64, enamel)
    disc(0, 0, 60, arcadeInk)
    for i in 0..<24 {
      g.setFillColor(i % 3 == 0 ? arcadeGold : enamel)
      g.fill(CGRect(x: -1.5, y: -63, width: 3, height: i % 3 == 0 ? 9 : 4))
      g.rotate(by: turn / 24)
    }
    for _ in 0..<4 {
      let blade = CGMutablePath()
      blade.move(to: .zero)
      blade.addCurve(
        to: CGPoint(x: 30, y: -38), control1: CGPoint(x: -12, y: -30),
        control2: CGPoint(x: 5, y: -50))
      blade.addQuadCurve(to: .zero, control: CGPoint(x: 7, y: -32))
      g.setFillColor(enamel)
      g.addPath(blade)
      g.fillPath()
      g.rotate(by: turn / 4)
    }
    if p.phase != BlendIntro && p.phase != BlendLeave {
      g.move(to: CGPoint(x: 0, y: -86))
      g.addLine(to: CGPoint(x: -9, y: -21))
      g.addLine(to: CGPoint(x: 9, y: -21))
      g.closePath()
      g.setFillColor(berry)
      g.setStrokeColor(arcadePaper)
      g.setLineWidth(2)
      g.drawPath(using: .fillStroke)
    }
    g.restoreGState()
    disc(0, 0, 25, arcadeInk)
    disc(0, 0, 19, berry)
    disc(-6, -5, 5, arcadePaper)
    g.setFillColor(arcadeMint)
    g.fillEllipse(in: CGRect(x: 0, y: -23, width: 19, height: 8))
    for (i, a) in p.players.enumerated() where a.target != 0 {
      g.saveGState()
      g.rotate(by: -turn * CGFloat(a.target) / 256)
      let color = i == 0 ? arcadeMint : arcadePaper
      // A narrow inner rail marks the perfect interval within the good arc.
      for span in [24, 4] {
        let arc = turn * CGFloat(span) / 256
        g.setLineWidth(span == 4 ? 10 : 4)
        g.setStrokeColor(span == 4 ? color : color.copy(alpha: 0.5)!)
        g.addArc(
          center: .zero, radius: 76, startAngle: -.pi / 2 - arc, endAngle: -.pi / 2 + arc,
          clockwise: false)
        g.strokePath()
      }
      disc(0, -86, 6, i == 0 && p.ready && p.timing > 0 ? arcadeGold : color)
      g.restoreGState()
    }
    g.restoreGState()
    for (i, a) in p.players.enumerated() where a.target != 0 {
      let rad = turn * CGFloat(a.target) / 256
      let left = sin(rad) > 0
      let width = cx - r
      let y = cy - cos(rad) * r * 0.79
      let h = min(24, r * 0.32)
      var box = CGRect(x: left ? 0 : field.maxX - width, y: y - h, width: width, height: h)
      let color = i == 0 ? arcadeMint : arcadePaper
      label(a.name, box, color, 18)
      box.origin.y += h
      let tally = "\(a.perfect)·\(a.good)·\(a.miss)"
      label(playing || p.phase == BlendBrake ? tally : a.berry, box, arcadeGold, 15)
      if let hit = hits[i], p.frames - hit.frame < 24 {
        let t = CGFloat(p.frames - hit.frame) / 24
        // Give simultaneous hits separate lanes between the two tallies.
        box.size.height = min(24, r * 0.19)
        box.origin.y = cy + (cos(rad) > 0 ? -1 : 1) * r * (0.14 - t * 0.04) - box.height / 2
        label(hit.mark, box, (hit.mark == "×" ? berry : arcadeGold).copy(alpha: 1 - t)!, 24)
      }
    }
    if p.drop > 0 || p.countdown > 0 {
      let x = cx + CGFloat(p.x - 120) * r / 104
      let y = cy + CGFloat(p.y - 80) * r / 104
      disc(x, y, r * 0.21, arcadeInk)
      if p.drop > 0 {
        disc(x, y, r * 0.16, berry)
        disc(x - r * 0.05, y - r * 0.06, r * 0.04, arcadePaper)
      } else {
        label(
          p.countdown == 4 ? "GO" : "\(p.countdown)",
          CGRect(x: x - r * 0.18, y: y - r * 0.2, width: r * 0.36, height: r * 0.4), arcadeGold,
          r * 0.34)
      }
    }
    if playing {
      let button = CGRect(x: 4, y: bounds.height - 46, width: bounds.width - 8, height: 44)
      let lit = p.ready && p.timing > 0
      rounded(button, 14, lit ? (p.timing == 2 ? arcadeGold : arcadeMint) : enamel)
      label(
        lit ? "A   •   HIT" : "A   •   Match the mint mark", button, lit ? arcadeInk : arcadePaper,
        19)
    }
  }
}

#if canImport(UIKit)
  // The dial and the button below it share one touch-down target. No
  // interpolation between samples: a tween would put the needle behind A.
  private final class BlenderDial: UIControl {
    typealias Page = BerryBlender.Page
    private var hits = BlenderHits()
    var page: Page? {
      didSet {
        guard let page, page != oldValue else { return }
        hits.update(from: oldValue, to: page)
        setNeedsDisplay()
      }
    }

    override func draw(_ rect: CGRect) {
      guard let page, let g = UIGraphicsGetCurrentContext() else { return }
      BlenderInk(g: g, bounds: bounds, hits: hits.marks).draw(page)
    }
  }

  final class BerryBlenderHUD: ArcadeBezel {
    var swipeItems: [UIView] { rows }
  private let dial = BlenderDial()
  private let prompt = arcadeText(20, arcadeMint)
  private let rows = [StartRow(), StartRow()]
  private weak var model: BerryBlender?

  override init(frame: CGRect) {
    super.init(frame: frame)
    dial.backgroundColor = .clear
    dial.contentMode = .redraw
    dial.accessibilityLabel = "Strike"
    dial.accessibilityTraits = .button
    dial.addAction(UIAction { [weak self] _ in self?.model?.press() }, for: .touchDown)
    prompt.numberOfLines = 3
    prompt.textAlignment = .center
    addSubview(dial)
    addSubview(prompt)
    for (i, row) in rows.enumerated() {
      addSubview(row)
      row.addAction(UIAction { [weak self] _ in self?.model?.press(i) }, for: .touchUpInside)
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let p = dial.page, !area.isEmpty else { return }
    let interactive = [BlendIntro, BlendRank, BlendResults, BlendAward, BlendAgain, BlendEmpty]
    let button: CGFloat = interactive.contains(p.phase) ? 48 : 0
    let message: CGFloat = prompt.isHidden ? 0 : min(72, area.height * 0.3)
    let y = area.maxY - button
    let width = area.width / (p.phase == BlendAgain ? 2 : 1)
    for (i, row) in rows.enumerated() {
      row.frame = CGRect(x: area.minX + CGFloat(i) * width, y: y, width: width, height: button)
    }
    prompt.frame = CGRect(x: area.minX, y: y - message, width: area.width, height: message)
    dial.frame = CGRect(
      x: area.minX, y: area.minY + 35, width: area.width,
      height: max(0, y - message - area.minY - 35))
  }

  func update(_ model: BerryBlender?) {
    self.model = model
    guard let p = model?.page else {
      isHidden = true
      dial.page = nil
      return
    }
    if dial.page == p { return }
    isHidden = false
    let changed =
        dial.page?.phase != p.phase || dial.page?.choice != p.choice
        || (p.phase != BlendSpin && dial.page?.ready != p.ready)
      || dial.page?.text != p.text || (p.phase == BlendLoad && dial.page?.players != p.players)
    dial.page = p
    let result = p.phase == BlendResults
    let rpm = result ? p.peak : p.rpm
    if p.phase == BlendIntro || p.phase == BlendLoad {
      ledger.text = "\(p.players.count) players"
    } else {
      ledger.text = (result ? "Peak " : "") + String(format: "%d.%02d RPM", rpm / 100, rpm % 100)
    }
    guard changed else { return }
    dial.isUserInteractionEnabled = p.phase == BlendSpin
    dial.isAccessibilityElement = dial.isUserInteractionEnabled
      title.text = p.phase == BlendRank ? "RANKING" : cartridgeText(0x085e_e44f, until: 0xfe)
    if result {
      title.text = String(format: "RESULTS   %02d:%02d", p.frames / 3600, p.frames / 60 % 60)
    }
    prompt.text = p.text
    if p.phase == BlendLoad {
      prompt.text = p.players.map(\.berry).filter { !$0.isEmpty }.joined(separator: "  +  ")
    }
    prompt.isHidden = prompt.text?.isEmpty != false
    let replay = p.phase == BlendAgain
    for (i, row) in rows.enumerated() {
      row.isHidden = p.phase == BlendSpin || !p.ready || (i == 1 && !replay)
      if row.isHidden { continue }
      row.configure(
        title: replay ? (i == 0 ? "Yes" : "No") : "Continue",
        symbol: replay ? (i == 0 ? "checkmark" : "arrow.uturn.backward") : "chevron.right",
        selected: !replay || i == p.choice)
    }
    setNeedsLayout()
  }
}
#endif
