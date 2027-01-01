import CoreGraphics
import CoreText
import Foundation

#if canImport(UIKit)
  import UIKit
#endif

// Drawing and hit testing share these rectangles, also used by the Mac probe.
struct ContestEntryLayout {
  let board, title, caption: CGRect
  var choices: [CGRect] = []
  init(_ area: CGRect, _ page: ContestEntry.Page) {
    let w = min(area.width - 16, 620)
    let b = CGRect(
      x: area.midX - w / 2, y: area.midY - min(300, area.height / 2 - 6),
      width: w, height: min(600, area.height - 12))
    board = b
    title = CGRect(x: b.minX, y: b.minY, width: w, height: 38)
    caption = CGRect(x: b.minX, y: b.maxY - 68, width: w, height: 64)
    guard page.menu else { return }
    let count = page.rows.count
    let columns = b.height - 98 >= CGFloat(count) * 52 ? 1 : 2
    let lines = (count + columns - 1) / columns
    let step = min(78, (b.height - 92) / CGFloat(lines))
    let top = b.midY - CGFloat(lines) * step / 2 + 42
    for i in 0..<count {
      let width = w / CGFloat(columns)
      let single = i == count - 1 && i % columns == 0
      choices.append(
        CGRect(
          x: single ? b.midX - width / 2 : b.minX + CGFloat(i % columns) * width,
          y: top + CGFloat(i / columns) * step, width: width, height: step))
    }
  }
  var back: CGRect { CGRect(x: board.minX, y: board.minY, width: 72, height: 44) }
}

struct ContestEntryInk {
  let c: CGContext
  let page: ContestEntry.Page
  let faces: [Int: CGImage]
  let time: CGFloat
  private let ink = 0x09142a, paper = 0xfff6df, gold = 0xffcf50, pop = 0xd31c47

  private func color(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
      red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
      blue: CGFloat(rgb & 255) / 255, alpha: alpha)
  }

  private func plate(_ r: CGRect, _ rgb: Int, _ radius: CGFloat = 12) {
    c.setFillColor(color(rgb))
    c.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
    c.fillPath()
  }

  private func type(
    _ value: String, _ rect: CGRect, _ size: CGFloat, _ rgb: Int,
    center: Bool = true, bold: Bool = true
  ) {
    guard rect.width > 0, !value.isEmpty else { return }
    let font = CTFontCreateWithName(
      (bold ? "AvenirNextCondensed-HeavyItalic" : "AvenirNext-DemiBold") as CFString, size, nil)
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: value,
        attributes: [
          .init(kCTFontAttributeName as String): font,
          .init(kCTForegroundColorAttributeName as String): color(rgb),
        ]))
    let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    let fit = min(1, rect.width / max(1, width))
    c.saveGState()
    c.translateBy(
      x: center ? rect.midX - width * fit / 2 : rect.minX,
      y: rect.midY + CTFontGetCapHeight(font) * 0.47)
    c.scaleBy(x: fit, y: -1)
    c.textMatrix = .identity
    c.textPosition = .zero
    CTLineDraw(line, c)
    c.restoreGState()
  }

  private func star(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ points: Int, _ rgb: Int) {
    c.setFillColor(color(rgb))
    for i in 0..<(2 * points) {
      let angle = CGFloat(i) * .pi / CGFloat(points)
      let d = i % 2 == 0 ? r : r * (points == 4 ? 0.28 : 0.81)
      let p = CGPoint(x: x + d * sin(angle), y: y - d * cos(angle))
      if i == 0 { c.move(to: p) } else { c.addLine(to: p) }
    }
    c.fillPath()
  }

  private func stage(_ r: CGRect) {
    let wash = CGGradient(
      colorsSpace: CGColorSpaceCreateDeviceRGB(),
      colors: [color(0x1d7378), color(0x193152), color(ink)] as CFArray, locations: nil)!
    c.drawRadialGradient(
      wash, startCenter: CGPoint(x: r.midX, y: r.midY), startRadius: 0,
      endCenter: CGPoint(x: r.midX, y: r.midY), endRadius: r.height * 0.72,
      options: .drawsAfterEndLocation)
    for side: CGFloat in [-1, 1] {
      c.saveGState()
      c.translateBy(x: r.midX, y: r.minY)
      c.scaleBy(x: side * r.width, y: r.height)
      c.setFillColor(color(paper, 0.09))
      c.move(to: CGPoint(x: 0.34, y: 0))
      c.addLine(to: CGPoint(x: 0.12 + 0.04 * sin(time), y: 1))
      c.addLine(to: CGPoint(x: -0.35, y: 1))
      c.fillPath()
      for (i, tone) in [gold, 0x751035, 0xc61944, 0x981035, 0xeb3451].enumerated() {
        let edge = CGFloat(i) * 0.047
        c.setFillColor(color(tone))
        c.move(to: CGPoint(x: 0.08 + edge, y: 0))
        c.addQuadCurve(
          to: CGPoint(x: 0.5, y: 0.82 - edge * 2),
          control: CGPoint(x: 0.31 + edge, y: 0.05))
        c.addLine(to: CGPoint(x: 0.5, y: 0))
        c.fillPath()
      }
      c.restoreGState()
    }
    for i in 0..<24 {
      let x = CGFloat(i * 37 % 97) / 97
      let y = CGFloat(i * 61 % 89) / 89
      star(
        r.minX + x * r.width, r.minY + y * r.height, 3 + 2 * sin(time * 3 + CGFloat(i)), 4,
        i % 2 == 0 ? gold : paper)
    }
  }

  private func portrait(_ row: ContestEntry.Row, in b: CGRect) {
    c.saveGState()
    c.setFillColor(color(ink))
    c.fillEllipse(in: b)
    c.addEllipse(in: b.insetBy(dx: 2, dy: 2))
    c.clip()
    c.setFillColor(color(0xffdb78))
    c.fill(b)
    if let face = faces[row.species] {
      c.translateBy(x: b.minX, y: b.maxY)
      c.scaleBy(x: 1, y: -1)
      c.draw(face, in: CGRect(origin: .zero, size: b.size))
    } else {
      c.setFillColor(color(paper))
      c.fillEllipse(in: b.insetBy(dx: b.width * 0.19, dy: b.height * 0.1))
      star(b.midX, b.midY, b.width * 0.2, 4, pop)
    }
    c.restoreGState()
  }

  private func heart(_ x: CGFloat, _ y: CGFloat) {
    c.saveGState()
    c.translateBy(x: x, y: y)
    c.move(to: CGPoint(x: 0, y: 13))
    for d: CGFloat in [1, -1] {
      c.addCurve(
        to: CGPoint(x: 0, y: d > 0 ? -7 : 13),
        control1: CGPoint(x: d > 0 ? 27 : -8, y: d > 0 ? -5 : -20),
        control2: CGPoint(x: d > 0 ? 8 : -27, y: d > 0 ? -20 : -5))
    }
    c.setLineWidth(3)
    c.setStrokeColor(color(paper))
    c.setFillColor(color(pop))
    c.drawPath(using: .fillStroke)
    star(-6, -5, 3, 4, paper)
    c.restoreGState()
  }

  private func menu(_ l: ContestEntryLayout) {
    let b = l.board
    plate(l.back.insetBy(dx: 2, dy: 3), ink)
    type("‹  BACK", l.back, 17, paper)
    let head = CGRect(x: b.minX + 76, y: b.minY, width: b.width - 80, height: 44)
    plate(head.insetBy(dx: 0, dy: 3), ink)
    type(page.heading, head.insetBy(dx: 9, dy: 0), 19, gold)
    let question = CGRect(x: b.minX, y: b.minY + 45, width: b.width, height: 34)
    plate(question, ink)
    type(page.prompt, question.insetBy(dx: 8, dy: 0), 16, paper, bold: false)
    for (i, hit) in l.choices.enumerated() {
      let row = page.rows[i]
      let selected = page.cursor == i
      let box = hit.insetBy(dx: 3, dy: 3)
      plate(box, selected ? gold : ink)
      plate(box.insetBy(dx: 2, dy: 2), selected ? pop : 0x16334b)
      if row.species != 0 {
        let side = min(box.height - 4, box.width * 0.28)
        portrait(
          row, in: CGRect(x: box.minX + 3, y: box.midY - side / 2, width: side, height: side))
        let label = CGRect(
          x: box.minX + side + 7, y: box.midY - 18, width: box.width - side - 14, height: 18)
        type(row.name, label, 18, paper, center: false)
        let info = row.level > 0 ? "Lv. \(row.level)    \(row.detail)" : row.detail
        type(info, label.offsetBy(dx: 0, dy: 18), 12, gold, center: false, bold: false)
      } else {
        if selected { star(box.minX + 15, box.midY, 8 + sin(time * 5), 4, gold) }
        let label = box.insetBy(dx: 22, dy: 0)
        if label.width < 130, row.name.count > 10, let space = row.name.lastIndex(of: " ") {
          let half = CGRect(x: label.minX, y: label.midY - 19, width: label.width, height: 19)
          type(String(row.name[..<space]), half, 17, paper)
          type(
            String(row.name[row.name.index(after: space)...]), half.offsetBy(dx: 0, dy: 19), 16,
            gold)
        } else {
          type(row.name, label, min(23, box.height * 0.49), paper)
        }
      }
    }
  }

  func draw(_ bounds: CGRect, layout l: ContestEntryLayout, field: Bool) {
    let open = field && page.judging
    if !open { stage(bounds) }
    if page.menu {
      menu(l)
      if page.shade > 0 {
        c.setFillColor(color(ink, min(1, CGFloat(page.shade) / 16)))
        c.fill(bounds)
      }
      return
    }
    let b = l.board
    let cap = l.caption
    plate(l.title, ink)
    type(page.heading, l.title.insetBy(dx: 10, dy: 0), 20, gold)
    let h = cap.minY - l.title.maxY
    if page.show {
      let side = min(b.width * 0.57, h * 0.73)
      let x = b.midX
      let y = l.title.maxY + h * 0.46 + sin(time * 3) * 2
      star(x, y, side * 0.65, 22, ink)
      star(x, y, side * 0.62, 22, gold)
      portrait(
        page.rows[0], in: CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side))
      let badge = CGRect(x: x - 48, y: y + side * 0.39, width: 96, height: 30)
      plate(badge, pop)
      type("№  \(page.cursor+1)", badge, 21, paper)
      for i in 0..<page.hearts {
        let dx = min(b.width * 0.43, side * 0.78)
        heart(
          x + (i % 2 == 0 ? dx : -dx), y + CGFloat(i / 2 - 1) * 32 + 4 * sin(time * 6 + CGFloat(i)))
      }
    } else if page.judging {
      let step = b.width / 4
      let side = min(step - 10, h * (open ? 0.38 : 0.64))
      let y = l.title.maxY + (open ? 5 : (h - side - 40) / 2)
      for (i, row) in page.rows.enumerated() {
        let x = b.minX + step * (CGFloat(i) + 0.5)
        let face = CGRect(x: x - side / 2, y: y, width: side, height: side)
        portrait(row, in: face)
        let tag = CGRect(x: x - step / 2 + 1, y: face.maxY - 4, width: step - 2, height: 40)
        plate(tag, ink, 7)
        let label = CGRect(x: tag.minX + 3, y: tag.minY + 2, width: tag.width - 6, height: 18)
        type(row.name, label, 16, gold)
        type(row.detail, label.offsetBy(dx: 0, dy: 17), 12, paper, bold: false)
      }
      if page.ballot > 0 {
        let y = y + side + 48
        for i in 1...4 {
          star(b.midX + CGFloat(i) * 22 - 55, y, 8, 4, i <= page.ballot ? gold : ink)
        }
      }
    }
    plate(cap, ink)
    let lines = page.prompt.components(separatedBy: "\n")
    for (i, line) in lines.enumerated() {
      let y = cap.midY + CGFloat(2 * i - lines.count) * 12
      type(
        line, CGRect(x: cap.minX + 10, y: y, width: cap.width - 32, height: 24), 18, paper,
        bold: false)
    }
    if page.waiting {
      type("›", CGRect(x: cap.maxX - 23, y: cap.midY - 15, width: 20, height: 30), 26, gold)
    }
  }
}

#if canImport(UIKit)
  final class ContestEntryHUD: UIView {
    var swipeItems: [UIView] { Array(buttons.dropFirst()) }
    var field = false
    private weak var model: ContestEntry?
    private var page: ContestEntry.Page?
    private var pressedPhase: ContestEntryPhase?
    private var area = CGRect.zero
    private let buttons = (0..<8).map { _ in UIButton(type: .custom) }

    override init(frame: CGRect) {
      super.init(frame: frame)
      isHidden = true
      isOpaque = false
      for (i, button) in buttons.enumerated() {
        addSubview(button)
        button.tag = i - 1
        button.addTarget(self, action: #selector(down), for: .touchDown)
        button.addTarget(
          self, action: #selector(releasePress),
          for: [.touchCancel, .touchUpOutside, .touchDragExit])
        button.addTarget(self, action: #selector(tap(_:)), for: .touchUpInside)
      }
    }
    required init?(coder: NSCoder) { fatalError() }

    func arrange(_ layout: Layout, available: CGRect) {
      frame = layout.screen
      area = available.offsetBy(dx: -frame.minX, dy: -frame.minY)
      setNeedsLayout()
    }
    func update(_ model: ContestEntry?) {
      self.model = model
      if model?.page?.phase != pressedPhase { pressedPhase = nil }
      isHidden = model?.page == nil
      if page != model?.page {
        page = model?.page
        setNeedsLayout()
      }
      if !isHidden { setNeedsDisplay() }
    }
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
      area.contains(point)
    }
    override func layoutSubviews() {
      super.layoutSubviews()
      guard let page else { return }
      let layout = ContestEntryLayout(area, page)
      for (i, button) in buttons.enumerated() {
        button.isHidden = i > layout.choices.count
        if button.isHidden { continue }
        if !page.menu {
          button.frame = area
          button.accessibilityLabel = page.prompt
        } else {
          button.frame = i == 0 ? layout.back : layout.choices[i - 1]
          button.accessibilityLabel =
            i == 0 ? "Back" : page.rows[i - 1].name + " " + page.rows[i - 1].detail
        }
        button.accessibilityTraits =
          page.menu && page.cursor == button.tag ? [.button, .selected] : .button
      }
      setNeedsDisplay()
    }
    @objc private func down() {
      pressedPhase = page?.phase
      model?.press(true)
    }
    @objc private func releasePress() { model?.press(false) }
    @objc private func tap(_ button: UIButton) {
      releasePress()
      if page?.menu == true && pressedPhase == page?.phase { model?.select(button.tag) }
      pressedPhase = nil
    }
    override func accessibilityPerformEscape() -> Bool {
      guard page?.menu == true else { return false }
      model?.select(-1)
      return true
    }
    override func draw(_ rect: CGRect) {
      guard let model, let page, let c = UIGraphicsGetCurrentContext() else { return }
      let t = UIAccessibility.isReduceMotionEnabled ? 0 : CGFloat(model.clock) / 60
      ContestEntryInk(c: c, page: page, faces: model.faces, time: t)
        .draw(bounds, layout: ContestEntryLayout(area, page), field: field)
    }
  }
#endif
