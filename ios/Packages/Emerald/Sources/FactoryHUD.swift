import CoreGraphics
import CoreText
import Foundation

#if canImport(UIKit)
  import UIKit
#endif

// The screen and the host probe share the drawing and touch geometry.
// Coordinates are in points, with the origin at the top left.
struct FactoryBoard {
  let page: Factory.Page
  let area: CGRect

  private var unit: CGFloat { min(area.height / 330, area.width / 380, 1.45) }
  private var width: CGFloat { min(area.width - 16, 580 * unit) }
  private var left: CGFloat { area.midX - width / 2 }
  private var top: CGFloat { area.midY - 156 * unit }

  func card(_ index: Int) -> CGRect {
    let stride = width / 3
    let y = page.mode == .rent ? 65 + 83 * (index / 3) : 78
    return CGRect(
      x: left + CGFloat(index % 3) * stride + 3, y: top + CGFloat(y) * unit,
      width: stride - 6, height: (page.mode == .rent ? 76 : 125) * unit)
  }

  func button(_ index: Int) -> CGRect {
    let stride = width / CGFloat(max(2, page.buttons.count))
    let x = area.midX + (CGFloat(index) - CGFloat(page.buttons.count) / 2) * stride
    return CGRect(x: x + 3, y: top + 264 * unit, width: stride - 6, height: 48 * unit)
  }

  func hit(_ point: CGPoint) -> Int? {
    guard page.ready else { return nil }
    if !page.popup {
      for i in page.members.indices where card(i).contains(point) { return i }
    }
    for i in page.buttons.indices where button(i).contains(point) {
      return page.popup ? i : page.members.count + i
    }
    return nil
  }

  func draw(_ c: CGContext, focus: CGFloat = 0) {
    let ink = CGColor(gray: 0.045, alpha: 1)
    let blue = CGColor(red: 0.075, green: 0.115, blue: 0.205, alpha: 1)
    let red = CGColor(red: 0.8, green: 0.055, blue: 0.17, alpha: 1)
    let gold = CGColor(red: 1, green: 0.81, blue: 0.32, alpha: 1)
    let white = CGColor(gray: 1, alpha: 1)
    func box(_ rect: CGRect, _ color: CGColor) {
      c.setFillColor(color)
      c.addPath(
        CGPath(
          roundedRect: rect, cornerWidth: 13 * unit, cornerHeight: 13 * unit,
          transform: nil))
      c.fillPath()
    }
    func label(
      _ text: String, _ size: CGFloat, _ color: CGColor, _ y: CGFloat,
      in rect: CGRect
    ) {
      let font = CTFontCreateWithName(
        "AvenirNextCondensed-HeavyItalic" as CFString, size * unit, nil)
      let string = NSAttributedString(
        string: text,
        attributes: [
          NSAttributedString.Key(kCTFontAttributeName as String): font,
          NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ])
      let line = CTLineCreateWithAttributedString(string)
      let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
      let scale = min(1, (rect.width - 14 * unit) / max(1, bounds.width))
      c.saveGState()
      c.translateBy(x: rect.midX, y: y)
      c.scaleBy(x: scale, y: -scale)
      c.textMatrix = .identity
      c.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
      CTLineDraw(line, c)
      c.restoreGState()
    }
    c.setFillColor(ink)
    c.fill(c.boundingBoxOfClipPath)
    c.setStrokeColor(blue)
    c.setLineWidth(unit * 4)
    for i in 0..<15 {
      let x = left + width * CGFloat(i) / 14
      c.move(to: CGPoint(x: x + unit * 64, y: top + unit * 55))
      c.addLine(to: CGPoint(x: x - unit * 64, y: top + unit * 232))
    }
    c.strokePath()
    label(
      page.heading,
      15, gold, top + unit * 12, in: area)
    label(page.prompt, 29, white, top + unit * 40, in: area)
    for (i, member) in page.members.enumerated() {
      let selected =
        page.slot == i && !(page.popup && page.buttons.count == 2 && page.mode == .rent)
      let r = card(i).offsetBy(dx: 0, dy: selected ? -3 * unit * focus : 0)
      box(r.offsetBy(dx: 0, dy: 4 * unit), ink)
      if selected { box(r.insetBy(dx: -2 * unit, dy: -2 * unit), gold) }
      box(r, selected ? red : blue)
      // Numbered seals follow the cartridge's pick order, even after deselection.
      let radius = (page.mode == .rent ? 11 : 18) * unit
      let center = CGPoint(x: r.midX, y: r.minY + radius + 5 * unit)
      let seal = CGRect(
        x: center.x - radius, y: center.y - radius,
        width: 2 * radius, height: 2 * radius)
      c.setFillColor(member.order > 0 ? gold : white)
      c.fillEllipse(in: seal)
      if member.order > 0 {
        label(String(member.order), 17, ink, center.y, in: seal)
      } else {
        c.setFillColor(ink)
        c.fill(seal.insetBy(dx: 0, dy: radius * 0.88))
        c.fillEllipse(in: seal.insetBy(dx: radius * 0.53, dy: radius * 0.53))
        c.setFillColor(white)
        c.fillEllipse(in: seal.insetBy(dx: radius * 0.73, dy: radius * 0.73))
      }
      label(member.name, page.mode == .rent ? 21 : 25, white, r.minY + r.height * 0.56, in: r)
      label(member.types, 14, gold, r.minY + r.height * 0.83, in: r)
    }
    label(page.detail, 18, gold, top + unit * 244, in: area)
    if page.buttons.isEmpty {
      let s = page.members[page.slot].stats
      label(
        "Lv. \(s[0])     HP \(s[1])/\(s[2])     ATK \(s[3])     DEF \(s[4])", 19, white,
        top + unit * 276, in: area)
      label(
        "SP. ATK \(s[5])     SP. DEF \(s[6])     SPEED \(s[7])", 17, white,
        top + unit * 301, in: area)
    }
    for (i, title) in page.buttons.enumerated() {
      let selected = page.cursor == (page.popup ? i : page.members.count + i)
      let r = button(i)
      box(r, selected ? gold : blue)
      label(title, 21, selected ? ink : white, r.midY, in: r)
    }
  }
}

#if canImport(UIKit)
  final class FactoryHUD: UIView {
    func swipeMenu(_ p: Factory.Page) -> MenuSwipe {
      let board = FactoryBoard(page: p, area: area)
      let count = p.popup ? p.buttons.count : p.members.count
      let frames = Dictionary(uniqueKeysWithValues: (0..<count).map {
        ($0, p.popup ? board.button($0) : board.card($0))
      })
      return MenuSwipe("factory\(p.mode)/\(p.popup)", p.cursor, frames: frames,
        route: p.popup ? .vertical : .horizontal)
    }
    private weak var model: Factory?
    private var page: Factory.Page?
    private var area = CGRect.zero

    override init(frame: CGRect) {
      super.init(frame: frame)
      isHidden = true
      isOpaque = true
      contentMode = .redraw
      addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap(_:))))
    }
    required init?(coder: NSCoder) { fatalError() }

    func arrange(_ layout: Layout, available: CGRect) {
      frame = layout.mode == .field ? available : layout.screen
      area = available.offsetBy(dx: -frame.minX, dy: -frame.minY)
      setNeedsDisplay()
    }

    func update(_ model: Factory?) {
      self.model = model
      let next = model?.page
      guard page != next else { return }
      let moved = next?.slot != page?.slot || next?.mode != page?.mode || next?.popup != page?.popup
      page = next
      isHidden = next == nil
      setNeedsDisplay()
      if moved && next != nil && !UIAccessibility.isReduceMotionEnabled {
        let transition = CATransition()
        transition.type = .fade
        transition.duration = 0.14
        layer.add(transition, forKey: "selection")
      }
    }

    override func draw(_ rect: CGRect) {
      guard let page, !area.isEmpty, let context = UIGraphicsGetCurrentContext() else { return }
      FactoryBoard(page: page, area: area).draw(context, focus: page.ready ? 1 : 0)
    }

    @objc private func tap(_ sender: UITapGestureRecognizer) {
      guard let page, page == model?.page,
        let choice = FactoryBoard(page: page, area: area).hit(sender.location(in: self))
      else { return }
      model?.select(choice)
      UISelectionFeedbackGenerator().selectionChanged()
    }
  }
#endif
