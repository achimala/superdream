import CoreGraphics
import CoreText
import Foundation

#if canImport(UIKit)
  import UIKit
#endif

// The same rectangles drive the ink, touch targets and host renders.
struct AppealLayout {
  let header, cast, stage, caption: CGRect
  let buttons: [CGRect]
  let horizontal: Bool

  static func action(_ i: Int, page: ContestAppeal.Page) -> ContestAppeal.Touch? {
    if page.choosing {
      if i == 4 { return .back }
      if page.moves.indices.contains(i) { return .move(i) }
    } else if i == 0 && page.advance {
      return .advance
    }
    return nil
  }

  init(_ p: ContestAppeal.Page, in b: CGRect) {
    let w = b.width
    let h = b.height
    let top = min(42, h * 0.13)
    header = CGRect(x: b.minX, y: b.minY, width: w, height: top)
    horizontal = w > h * 1.25
    let body = CGRect(x: b.minX, y: b.minY + top, width: w, height: h - top)
    if p.choosing {
      let row = min(72, body.height * 0.29)
      let bottom = body.maxY - row * 2
      let space = body.height - row * 2
      let strip = space > 135 ? min(125, space * 0.51) : 0
      cast = CGRect(x: body.minX, y: body.minY, width: w, height: strip)
      stage = .zero
      caption = CGRect(x: body.minX, y: bottom - space + strip, width: w, height: space - strip)
      buttons =
        (0..<4).map { i in
          CGRect(
            x: b.minX + CGFloat(i % 2) * w / 2, y: bottom + CGFloat(i / 2) * row, width: w / 2,
            height: row)
        } + [CGRect(x: b.minX, y: b.minY, width: w * 0.24, height: max(40, top))]
    } else {
      let lines = min(102, body.height * 0.27)
      caption = CGRect(x: b.minX, y: b.maxY - lines, width: w, height: lines)
      let center = CGRect(x: body.minX, y: body.minY, width: w, height: body.height - lines)
      (cast, stage) = center.divided(
        atDistance: horizontal ? w * 0.42 : min(154, center.height * 0.39),
        from: horizontal ? .maxXEdge : .minYEdge)
      buttons = p.advance ? [caption] : []
    }
  }
}

struct AppealInk {
  let c: CGContext
  private let ink = 0x090d20, paper = 0xfff6dc, gold = 0xffcf52, mint = 0x56f1c6
  private let rose = 0xff7890

  private func color(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
      red: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
      blue: CGFloat(rgb & 255) / 255, alpha: alpha)
  }

  private func slab(_ b: CGRect, _ rgb: Int, _ alpha: CGFloat = 1) {
    let cut = min(9, b.height * 0.2)
    c.setFillColor(color(rgb, alpha))
    c.addLines(between: [
      CGPoint(x: b.minX + cut, y: b.minY), CGPoint(x: b.maxX, y: b.minY),
      CGPoint(x: b.maxX - cut, y: b.maxY), CGPoint(x: b.minX, y: b.maxY),
    ])
    c.fillPath()
  }

  private func label(_ text: String, _ b: CGRect, _ rgb: Int, _ size: CGFloat, body: Bool = false) {
    guard !text.isEmpty, b.width > 0, b.height > 0 else { return }
    let name = body ? "AvenirNext-DemiBold" : "AvenirNextCondensed-HeavyItalic"
    let font = CTFontCreateWithName(name as CFString, min(size, b.height * 0.96), nil)
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: text,
        attributes: [
          NSAttributedString.Key(kCTFontAttributeName as String): font,
          NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(rgb),
        ]))
    let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    c.saveGState()
    c.translateBy(x: b.midX, y: b.midY + CTFontGetCapHeight(font) * 0.46)
    c.scaleBy(x: min(1, b.width / max(width, 1)), y: -1)
    c.textMatrix = .identity
    c.textPosition = CGPoint(x: -width / 2, y: 0)
    CTLineDraw(line, c)
    c.restoreGState()
  }

  private func prose(_ text: String, _ box: CGRect) {
    let words = text.split(separator: " ")
    let split = words.indices.min {
      abs(words[..<$0].joined(separator: " ").count - text.count / 2)
        < abs(words[..<$1].joined(separator: " ").count - text.count / 2)
    }
    if text.count > Int(box.width / 10), let split, split > 0 {
      let lines = box.insetBy(dx: 0, dy: max(0, (box.height - 46) / 2))
      let (a, b) = lines.divided(atDistance: lines.height / 2, from: .minYEdge)
      label(words[..<split].joined(separator: " "), a, paper, 18, body: true)
      label(words[split...].joined(separator: " "), b, paper, 18, body: true)
    } else {
      label(text, box, paper, 19, body: true)
    }
  }

  private func face(_ image: CGImage?, _ b: CGRect) {
    guard let image else { return }
    let d = min(b.width, b.height)
    c.saveGState()
    c.translateBy(x: b.midX, y: b.midY)
    c.scaleBy(x: 1, y: -1)
    c.interpolationQuality = .high
    c.draw(image, in: CGRect(x: -d / 2, y: -d / 2, width: d, height: d))
    c.restoreGState()
  }

  private func roster(_ p: ContestAppeal.Page, _ l: AppealLayout, _ images: [Int: CGImage]) {
    guard !l.cast.isEmpty else { return }
    let side = l.horizontal && !p.choosing
    for (i, e) in p.entries.enumerated() {
      let w = l.cast.width / (side ? 1 : 4)
      let h = l.cast.height / (side ? 4 : 1)
      let card = CGRect(
        x: l.cast.minX + (side ? 0 : CGFloat(i) * w),
        y: l.cast.minY + (side ? CGFloat(i) * h : 0), width: w, height: h
      ).insetBy(dx: 2, dy: 2)
      let active = p.actor == i
      let accent = active ? gold : e.mine ? mint : paper
      slab(card, accent, active ? 0.28 : 0.09)
      if e.mine || active {
        slab(CGRect(x: card.minX, y: card.maxY - 3, width: card.width, height: 3), accent)
      }
      let (pic, info) = card.divided(
        atDistance: side ? min(h, w * 0.3) : h * 0.5,
        from: side ? .minXEdge : .minYEdge)
      face(images[e.species], pic)
      let (name, stats) = info.insetBy(dx: 5, dy: 2).divided(
        atDistance: info.height * 0.46, from: .minYEdge)
      label("\(i+1)  " + e.name, name, accent, 17)
      let delta = e.hearts == 0 ? "" : String(format: "  %+.0f♥", Double(e.hearts))
      let tag = e.skip ? "  —" : e.attention ? "  ★" : ""
      label(
        p.loading ? e.trainer : "\(e.total) pt" + delta + tag, stats, e.hearts < 0 ? rose : paper,
        15)
      for j in 0..<max(0, min(3, e.condition)) {
        slab(CGRect(x: pic.maxX - 10, y: pic.minY + 4 + CGFloat(j) * 6, width: 7, height: 4), mint)
      }
    }
  }

  private func spotlight(_ p: ContestAppeal.Page, _ b: CGRect, _ images: [Int: CGImage]) {
    let tick = CGFloat(p.frame % 360) * .pi / 180
    let beat = sin(tick * 6)
    c.saveGState()
    let (base, scene) = b.divided(atDistance: min(40, b.height * 0.23), from: .maxYEdge)
    c.clip(to: scene)
    let actor = p.actor >= 0 ? p.actor : p.entries.firstIndex { $0.mine } ?? 0
    let e = p.entries[actor]
    let palette = [rose, 0x87caff, 0xff9edf, mint, gold]
    let light = p.judge ? gold : p.move.isEmpty ? mint : palette[p.style % 5]
    for i in [-1, 1] {
      let x = b.midX + CGFloat(i) * b.width * (0.36 + 0.08 * sin(tick * 2))
      c.move(to: CGPoint(x: x, y: b.minY))
      c.addLine(to: CGPoint(x: b.midX - b.width * 0.32, y: scene.maxY))
      c.addLine(to: CGPoint(x: b.midX + b.width * 0.32, y: scene.maxY))
      c.setFillColor(color(light, p.performing ? 0.18 : 0.08))
      c.fillPath()
    }
    let d = min(scene.width * 0.62, scene.height * 0.93)
    let x = scene.midX - d * 0.12
    let y = scene.midY
    for j in 0..<3 {
      let r = d * (0.42 + CGFloat(j) * 0.10)
      c.setStrokeColor(color(light, 0.72 - CGFloat(j) * 0.23))
      c.setLineWidth(j == 0 ? 3 : 1)
      c.strokeEllipse(
        in: CGRect(x: x - r, y: y + d * 0.36 - r * 0.12, width: 2 * r, height: r * 0.24))
    }
    if p.performing || p.scoring || p.judge {
      for i in 0..<18 {
        let angle = CGFloat(i) * 0.349 + tick
        let r = d * (0.46 + 0.16 * sin(beat + CGFloat(i)))
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.rotate(by: angle)
        slab(
          CGRect(x: r, y: 0, width: d * (i % 2 == 0 ? 0.23 : 0.10), height: 3),
          i % 2 == 0 ? gold : light)
        c.restoreGState()
      }
    }
    c.saveGState()
    c.translateBy(
      x: x + CGFloat(p.slide) * scene.width / 150,
      y: y + CGFloat(p.lift) * d / 80 - d * (p.performing ? 0.14 * abs(beat) : 0.02 * beat))
    c.rotate(by: p.performing ? beat * 0.15 : 0)
    if !p.offstage {
      if let portrait = images[e.species] {
        face(portrait, CGRect(x: -d / 2, y: -d / 2, width: d, height: d))
      } else {
        let plaque = CGRect(x: -d * 0.5, y: -d * 0.25, width: d, height: d * 0.5)
        slab(plaque, light)
        label(e.name, plaque.insetBy(dx: d * 0.1, dy: 0), ink, 26)
      }
    }
    c.restoreGState()
    // Judge at the edge of the dais. The paddle lifts with Emerald's
    // reaction sprite, independently of the crowd meter.
    let unit = min(b.width * 0.085, scene.height * 0.19)
    c.translateBy(x: scene.maxX - unit * 1.45, y: scene.maxY - unit * 1.15)
    c.scaleBy(x: unit, y: unit)
    c.setFillColor(color(paper))
    c.fillEllipse(in: CGRect(x: -0.57, y: -1.15, width: 1.14, height: 1.14))
    slab(CGRect(x: -0.91, y: -1.23, width: 1.64, height: 0.42), gold)
    slab(CGRect(x: -0.67, y: -0.19, width: 1.43, height: 1.1), mint)
    slab(CGRect(x: -1.1, y: 0.46, width: 2.24, height: 0.7), ink)
    for eye: CGFloat in [-0.34, 0.03] {
      c.setFillColor(color(ink))
      c.fillEllipse(in: CGRect(x: eye, y: -0.66, width: 0.14, height: 0.22))
    }
    if p.judge || p.scoring {
      c.setFillColor(color(gold))
      c.fill(CGRect(x: -0.96, y: -1.78, width: 0.10, height: 1.98))
      c.fillEllipse(in: CGRect(x: -1.51, y: -2.57, width: 1.2, height: 1.2))
      label(
        p.judge ? "!" : "\(p.awarded)", CGRect(x: -1.31, y: -2.4, width: 0.8, height: 0.86), ink,
        0.86)
    }
    c.restoreGState()
    let title = p.move.isEmpty ? e.trainer + "   ·   " + e.name : e.name + "   ·   " + p.move
    label(title, base.insetBy(dx: 10, dy: 1), gold, 22)
  }

  func draw(_ p: ContestAppeal.Page, images: [Int: CGImage], in b: CGRect) {
    let l = AppealLayout(p, in: b.insetBy(dx: 7, dy: 4))
    c.setFillColor(color(ink))
    c.fill(b)
    let wash = CGGradient(
      colorsSpace: CGColorSpaceCreateDeviceRGB(),
      colors: [color(0x115861), color(ink), color(0x361635)] as CFArray, locations: nil)!
    c.drawLinearGradient(wash, start: b.origin, end: CGPoint(x: b.maxX, y: b.maxY), options: [])
    let (left, right) = l.header.divided(atDistance: l.header.width * 0.24, from: .minXEdge)
    label(p.choosing ? "‹  BACK" : p.category, left.insetBy(dx: 3, dy: 0), mint, 21)
    let (turn, meter) = right.divided(atDistance: right.width * 0.47, from: .minXEdge)
    label(p.loading ? "ENTRIES" : p.finished ? "TIME" : "APPEAL  \(p.round) / 5", turn, paper, 21)
    let (word, bars) = meter.divided(atDistance: meter.width * 0.45, from: .minXEdge)
    label("CROWD", word.insetBy(dx: 3, dy: 0), gold, 15)
    for i in 0..<5 {
      let w = bars.width / 5
      slab(
        CGRect(x: bars.minX + w * CGFloat(i), y: bars.midY - 8, width: w - 2, height: 16),
        i < p.crowd ? gold : paper, i < p.crowd ? 1 : 0.19)
    }
    roster(p, l, images)
    if p.choosing {
      let m = p.moves[p.cursor]
      let (numbers, detail) = l.caption.divided(
        atDistance: l.caption.height * 0.32, from: .minYEdge)
      label(
        "\(m.category)     APPEAL  \(m.appeal)     JAM  \(m.jam)    " + m.warning, numbers, gold, 19
      )
      prose(m.effect, detail.insetBy(dx: 7, dy: 1))
      for (i, move) in p.moves.enumerated() {
        let selected = i == p.cursor
        let tile = l.buttons[i].insetBy(dx: 2, dy: 2)
        slab(tile, selected ? mint : paper, selected ? 1 : 0.12)
        let (name, tag) = tile.insetBy(dx: 10, dy: 2).divided(
          atDistance: tile.height * 0.52, from: .minYEdge)
        label(move.name, name, selected ? ink : paper, 21)
        label(
          move.category + "   " + move.warning + (selected ? "   A ›" : ""), tag,
          selected ? ink : gold, 15)
      }
    } else {
      spotlight(p, l.stage, images)
      slab(l.caption, ink, 0.72)
      let (cue, words) = l.caption.insetBy(dx: 10, dy: 3).divided(
        atDistance: p.advance ? 46 : 0, from: .maxXEdge)
      prose(p.message, words)
      if p.advance { label("A  ›", cue, mint, 23) }
    }
  }
}

#if canImport(UIKit)
  final class ContestAppealHUD: UIView {
    var swipeItems: [UIView] { buttons }
    private weak var model: ContestAppeal?
    private let buttons = (0..<5).map { _ in UIButton(type: .custom) }
    private var area = CGRect.zero

    override init(frame: CGRect) {
      super.init(frame: frame)
      backgroundColor = arcadeInk
      isHidden = true
      contentMode = .redraw
      for (i, button) in buttons.enumerated() {
        addSubview(button)
        button.addAction(
          UIAction { [weak self] _ in
            guard let model = self?.model, let p = model.page else { return }
            if let action = AppealLayout.action(i, page: p) { model.touch(action) }
          }, for: .touchUpInside)
      }
    }
    required init?(coder: NSCoder) { fatalError() }

    func arrange(_ layout: Layout, available: CGRect) {
      frame = layout.mode == .field ? available : layout.screen
      area = available.offsetBy(dx: -frame.minX, dy: -frame.minY)
      if area.width > 680 { area = area.insetBy(dx: (area.width - 680) / 2, dy: 0) }
      setNeedsLayout()
      setNeedsDisplay()
    }

    func update(_ model: ContestAppeal?) {
      self.model = model
      isHidden = model?.page == nil
      setNeedsLayout()
      setNeedsDisplay()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      guard let p = model?.page, !area.isEmpty else { return }
      let l = AppealLayout(p, in: area.insetBy(dx: 7, dy: 4))
      for (i, button) in buttons.enumerated() {
        button.isHidden = AppealLayout.action(i, page: p) == nil
        if button.isHidden { continue }
        button.frame = l.buttons[i]
        button.accessibilityLabel = p.choosing ? (i == 4 ? "Back" : p.moves[i].name) : p.message
        button.accessibilityTraits = p.choosing && p.cursor == i ? [.button, .selected] : .button
      }
    }

    override func draw(_ rect: CGRect) {
      guard let model, let page = model.page, !area.isEmpty,
        let context = UIGraphicsGetCurrentContext()
      else { return }
      AppealInk(c: context).draw(page, images: model.portraits, in: area)
    }
  }
#endif
