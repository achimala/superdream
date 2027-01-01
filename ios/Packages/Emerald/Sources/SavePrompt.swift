import CoreGraphics
import CoreText
import Foundation

#if canImport(UIKit)
  import UIKit
#endif

private func saveString<T>(_ bytes: T) -> String {
  withUnsafeBytes(of: bytes) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

struct SaveRecord: Equatable {
  struct Item: Equatable {
    let label, value: String
  }
  let title, place: String
  let items: [Item]
  let answers: [String]

  init(_ s: SavePromptState) {
    title = saveString(s.title)
    place = saveString(s.place)
    answers = saveString(s.answers).split(separator: " ").map(String.init)
    var fields = [
      Item(label: saveString(s.player), value: saveString(s.trainer)),
      Item(label: saveString(s.badgeLabel), value: String(s.badges)),
    ]
    if s.owned >= 0 { fields.append(Item(label: saveString(s.dex), value: String(s.owned))) }
    fields.append(
      Item(label: saveString(s.time), value: String(format: "%d:%02d", s.hours, s.minutes)))
    items = fields
  }
}

struct SavePage: Equatable {
  let record: SaveRecord
  let mode: SavePromptMode
  let message, text: String
  let choice: Int
  let waiting: Bool
  var caution: Bool {
    mode == SavePromptOverwrite || mode == SavePromptWarning || mode == SavePromptError
  }
}

// Only the session steps the cartridge. A touch belongs to one specific
// printer page or decision. No action survives a switch to original video.
final class SavePrompt {
  private(set) var page: SavePage?
  var visible: Bool { page != nil }
  private enum Request {
    case answer(Int)
    case advance, cancel
  }
  private var pending: Request?
  private var budget = 0
  private var held: Int32 = 0
  private var acceptMask: Int32 = 1
  private var needsRelease = true

  func reset() {
    page = nil
    pending = nil
    needsRelease = true
    held = 0
  }

  func sample() {
    var s = SavePromptState()
    guard savePromptRead(&s) else {
      reset()
      return
    }
    held = Int32(s.held)
    acceptMask = s.leftIsA ? 513 : 1
    if held & acceptMask != 0 { needsRelease = true }
    let message = saveString(s.message)
    if page?.mode != s.mode || page?.message != message || page?.waiting != s.waiting
      || (page?.choice == -1) != (s.choice == -1)
    {
      pending = nil
    }
    // Emerald draws the time once when the summary window opens.
    let record =
      page?.mode == SavePromptOpening && s.mode == SavePromptQuestion
      ? SaveRecord(s) : page?.record ?? SaveRecord(s)
    page = SavePage(
      record: record, mode: s.mode, message: message, text: String(message.prefix(Int(s.revealed))),
      choice: Int(s.choice), waiting: s.waiting)
  }

  @discardableResult
  func select(_ index: Int) -> Bool {
    guard let page, page.choice >= 0, page.record.answers.indices.contains(index) else {
      return false
    }
    return request(.answer(index))
  }

  @discardableResult
  func advance() -> Bool {
    guard page?.waiting == true else { return false }
    return request(.advance)
  }

  @discardableResult
  func cancel() -> Bool {
    guard let page, page.choice >= 0 else { return false }
    return request(.cancel)
  }

  private func request(_ action: Request) -> Bool {
    guard held == 0, !needsRelease, pending == nil else { return false }
    pending = action
    budget = 6
    return true
  }

  func input(_ pad: Pad) -> Pad {
    guard let page else { return pad }
    let manual = pad.keys | pad.taps | pad.digital
    var next = pad
    // A held from Start, through the printer or across a warning is never
    // a new decision. Include the cartridge's optional L=A mapping. Keep
    // B and the stick independent, including when A and B arrive together.
    let down = manual & acceptMask != 0
    let fresh = down && !needsRelease && manual & ~acceptMask == 0
    needsRelease = down
    if manual != 0 {
      pending = nil
      if !fresh || (page.choice < 0 && !page.waiting) {
        next.keys &= ~acceptMask
        next.taps &= ~acceptMask
      }
      return next
    }
    guard let action = pending, budget > 0 else {
      pending = nil
      return next
    }
    budget -= 1
    // Wait for the ROM to have sampled key-up, including after moving to NO.
    guard held == 0 else { return next }
    switch action {
    case .answer(let index):
      guard page.choice >= 0 else {
        pending = nil
        return next
      }
      if page.choice != index {
        next.taps = index == 0 ? 64 : 128
        return next
      }
      next.taps = 1
    case .advance: if page.waiting { next.taps = 1 }
    case .cancel: if page.choice >= 0 { next.taps = 2 }
    }
    pending = nil
    return next
  }
}

// Keep the field visible between the record and the decision. The space
// supplied by the controller already excludes the hinge and both thumbs.
private struct SaveLayout {
  let record, speech: CGRect
  let choices: [CGRect]

  init(_ space: CGRect) {
    let w = min(538, space.width - 12)
    let h = space.height - 8
    let x = space.midX - w / 2
    let top = space.minY + 4
    let row = min(63, max(44, h * 0.195))
    let card = min(144, max(76, (h - row - 10) * 0.53))
    let lines = min(130, h - card - row - 10, max(88, w * 0.27, h * 0.23))
    let gap = h - card - lines - row - 4
    let pad = min(21, gap * 0.14)
    record = CGRect(x: x, y: top + pad, width: w, height: card)
    let bottom = top + h - pad
    speech = CGRect(x: x, y: bottom - row - 4 - lines, width: w, height: lines)
    let bw = min(164, (w - 8) / 2)
    choices = [
      CGRect(x: x + w - 2 * bw - 6, y: bottom - row, width: bw, height: row),
      CGRect(x: x + w - bw, y: bottom - row, width: bw, height: row),
    ]
  }
}

private let creamInk = 0xfff8e6
private let goldInk = 0xffcf49
private let heavy = "AvenirNextCondensed-HeavyItalic"

private func pigment(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
  CGColor(
    red: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
    blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

// Draw in points at the view's own backing scale. The contour and its
// thinner, split tips share a baseline, including on the wide tabletop.
private struct SaveInk {
  let c: CGContext
  let w, h: CGFloat

  init(_ c: CGContext, _ size: CGSize) {
    self.c = c
    w = size.width
    h = size.height
  }

  private func fill(_ path: CGPath, _ color: Int, _ alpha: CGFloat = 1) {
    c.setFillColor(pigment(color, alpha))
    c.addPath(path)
    c.fillPath()
  }

  private func stroke(
    _ x: CGFloat, _ y: CGFloat, _ length: CGFloat, _ rise: CGFloat,
    _ depth: CGFloat, _ color: Int, _ opacity: CGFloat = 1
  ) {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: x, y: y))
    p.addQuadCurve(
      to: CGPoint(x: x + length, y: y - rise),
      control: CGPoint(x: x + length * 0.41, y: y - rise * 0.7 - depth))
    p.addLine(to: CGPoint(x: x + length * 0.17, y: y + depth * 0.46 - rise * 0.2))
    fill(p, color, opacity)
  }

  private func wash(_ path: CGPath, _ from: Int, _ to: Int) {
    let box = path.boundingBoxOfPath
    c.saveGState()
    c.addPath(path)
    c.clip()
    let gradient = CGGradient(
      colorsSpace: CGColorSpaceCreateDeviceRGB(),
      colors: [pigment(from), pigment(to)] as CFArray, locations: nil)!
    c.drawLinearGradient(
      gradient, start: box.origin,
      end: CGPoint(x: box.midX, y: box.maxY), options: .drawsAfterEndLocation)
    c.restoreGState()
  }

  private func backing(record: Bool, caution: Bool) {
    let edge = min(18, w * 0.045)
    let p = CGMutablePath()
    p.move(to: CGPoint(x: edge, y: 9))
    p.addQuadCurve(to: CGPoint(x: w - 2, y: 2), control: CGPoint(x: 0.4 * w, y: 3))
    p.addLine(to: CGPoint(x: w - 9, y: h * 0.34))
    p.addLine(to: CGPoint(x: w - 5, y: h * 0.30))
    p.addLine(to: CGPoint(x: w - edge - 1, y: h - 9))
    p.addQuadCurve(to: CGPoint(x: 3, y: h - 4), control: CGPoint(x: w * 0.36, y: h - 10))
    p.addLine(to: CGPoint(x: 9, y: h * 0.62))
    p.addLine(to: CGPoint(x: 5, y: h * 0.68))
    p.closeSubpath()
    let accent = caution ? 0xff513c : goldInk
    wash(p, caution ? 0x692335 : record ? 0x10565b : 0x103843, 0x081122)
    if record {
      // A split ring under the type echoes Party's registration mark.
      c.saveGState()
      c.addPath(p)
      c.clip()
      c.translateBy(x: w * 0.83, y: h * 0.56)
      c.rotate(by: -0.34)
      c.setStrokeColor(pigment(0x8effda, 0.09))
      c.setLineWidth(h * 0.103)
      let r = h * 0.68
      for a: CGFloat in [0, .pi] {
        c.move(to: CGPoint(x: cos(a) * r * 0.34, y: 0))
        c.addLine(to: CGPoint(x: cos(a) * r, y: 0))
        c.strokePath()
        c.addArc(
          center: .zero, radius: r, startAngle: a + 0.16,
          endAngle: a + .pi - 0.16, clockwise: false)
        c.strokePath()
      }
      c.strokeEllipse(in: CGRect(x: -r * 0.25, y: -r * 0.25, width: r * 0.5, height: r * 0.5))
      c.restoreGState()
    }
    for i in 0..<4 {
      let dx = CGFloat(i) * 11
      stroke(3 + dx, h - 4 - CGFloat(i) * 1.3, w - 30 - 1.3 * dx, 5, 3.2, 0x081122)
    }
    stroke(1, h - 2, w * 0.72, 6, 2.4, accent)
    stroke(w * 0.32, h - 4, w * 0.61, 4, 1, accent, 0.76)
    stroke(w * 0.48, 6, w * 0.52, 5, 2, record ? 0x61e4cb : accent, 0.86)
    if caution {
      stroke(8, h - 12, 13, h - 45, 4, accent)
      stroke(9, h - 15, 13, h - 45, 2, goldInk)
    }
  }

  private func line(_ text: String, _ face: String, _ size: CGFloat, _ ink: Int) -> CTLine {
    let style: [NSAttributedString.Key: Any] = [
      .init(kCTFontAttributeName as String): CTFontCreateWithName(face as CFString, size, nil),
      .init(kCTForegroundColorAttributeName as String): pigment(ink),
    ]
    return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: style))
  }

  private func label(
    _ text: String, _ face: String, _ size: CGFloat, _ ink: Int,
    _ x: CGFloat, _ y: CGFloat, _ width: CGFloat
  ) {
    let run = line(text, face, size, ink)
    let box = CTLineGetBoundsWithOptions(run, .useGlyphPathBounds)
    guard box.width > 0 else { return }
    let scale = min(1, width / box.width)
    c.saveGState()
    c.translateBy(x: x + (width - box.width * scale) / 2 - box.minX * scale, y: y + box.midY)
    c.scaleBy(x: scale, y: -1)
    c.textMatrix = .identity
    c.textPosition = .zero
    CTLineDraw(run, c)
    c.restoreGState()
  }

  func record(_ record: SaveRecord, scale: CGFloat) {
    backing(record: true, caution: false)
    let tab = min(w * 0.27, 112)
    let cut = h * 0.435
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 10, y: 6))
    p.addLine(to: CGPoint(x: tab + 9, y: 1))
    p.addLine(to: CGPoint(x: tab + 1, y: cut * 0.5))
    p.addLine(to: CGPoint(x: tab + 4, y: cut * 0.43))
    p.addLine(to: CGPoint(x: tab - 6, y: cut - 1))
    p.addLine(to: CGPoint(x: 2, y: cut + 4))
    p.closeSubpath()
    wash(p, 0xf33532, 0xc70c31)
    stroke(0, cut + 6, tab, 6, 3.6, goldInk)
    stroke(tab + 6, cut + 1, w - tab - 27, 4, 1.5, creamInk, 0.4)
    let titleSize = min(32 * scale, cut * 0.66)
    label(record.title, heavy, titleSize, creamInk, 14, cut * 0.55, tab - 26)
    label(record.place, heavy, titleSize * 0.94, creamInk, tab + 12, cut * 0.54, w - tab - 35)
    let first = (w - 42) * (record.items.count == 4 ? 0.34 : 0.42)
    let cell = (w - 42 - first) / CGFloat(record.items.count - 1)
    for (i, item) in record.items.enumerated() {
      let x = i == 0 ? 21 : 21 + first + CGFloat(i - 1) * cell
      let width = i == 0 ? first : cell
      if i != 0 { stroke(x - 3, h - 16, 6, h * 0.31, 1.3, creamInk, 0.29) }
      label(
        item.label, "AvenirNextCondensed-Bold", min(16 * scale, h * 0.14),
        goldInk, x + 4, h * 0.594, width - 8)
      label(item.value, heavy, min(28 * scale, h * 0.24), creamInk, x + 4, h * 0.792, width - 8)
    }
  }

  // Preserve the cartridge's two baselines when they fit. In compact
  // layouts or larger type, reflow this page only, keeping one space for
  // each hard break so the printer's revealed prefix stays in register.
  func typeset(_ message: String, _ scale: CGFloat) -> (lines: [String], size: CGFloat) {
    let lines = message.components(separatedBy: "\n")
    let width = max(1, w - min(30, w * 0.078) - 49)
    let height = max(1, h - 23)
    let face = "AvenirNext-DemiBold"
    let target = min(31, 22 * max(1, scale))
    let longest =
      lines.map {
        CGFloat(CTLineGetTypographicBounds(line($0, face, target, creamInk), nil, nil, nil))
      }.max() ?? 0
    let fit = min(target, target * width / max(1, longest), height / (1.3 * CGFloat(lines.count)))
    if fit < min(24, 17 * scale) {
      let text = lines.joined(separator: " ") as NSString
      for count in 2...4 {
        let size = min(target, height / (1.3 * CGFloat(count)))
        if size <= fit { break }
        let style: [NSAttributedString.Key: Any] = [
          .init(kCTFontAttributeName as String): CTFontCreateWithName(face as CFString, size, nil)
        ]
        let setter = CTTypesetterCreateWithAttributedString(
          NSAttributedString(string: text as String, attributes: style))
        var offset = 0
        var rows = [String]()
        while offset < text.length && rows.count < count {
          let length = CTTypesetterSuggestLineBreak(setter, offset, Double(width))
          guard length > 0 else { break }
          rows.append(text.substring(with: NSRange(location: offset, length: length)))
          offset += length
        }
        if offset == text.length { return (rows, size) }
      }
    }
    return (
      lines.enumerated().map { $0.offset == lines.count - 1 ? $0.element : $0.element + " " }, fit
    )
  }

  // Measure the entire page so glyphs never move as the printer advances.
  func speech(_ page: SavePage, scale: CGFloat) {
    backing(record: false, caution: page.caution)
    let (lines, size) = typeset(page.message, scale)
    let x = min(30, w * 0.078)
    let spacing = size * 1.3
    var left = page.text.count
    for (i, row) in lines.enumerated() {
      if left <= 0 { break }
      let text = String(row.prefix(left))
      left -= row.count
      let y = h * 0.49 + spacing * (CGFloat(i) - CGFloat(lines.count - 1) * 0.5)
      let hot = i == 0 && (page.mode == SavePromptWriting || page.caution && row.last == "!")
      let run = line(text, "AvenirNext-DemiBold", size, hot ? goldInk : creamInk)
      c.saveGState()
      c.translateBy(x: x, y: y + size * 0.34)
      c.scaleBy(x: 1, y: -1)
      c.textMatrix = .identity
      c.textPosition = .zero
      CTLineDraw(run, c)
      c.restoreGState()
    }
  }
}

#if canImport(UIKit)
  private final class SavePlate: UIView {
    var record: SaveRecord? { didSet { setNeedsDisplay() } }

    override func draw(_ rect: CGRect) {
      guard let record, let c = UIGraphicsGetCurrentContext() else { return }
      SaveInk(c, bounds.size).record(record, scale: UIFontMetrics.default.scaledValue(for: 1))
    }
  }

  private final class SaveSpeech: UIButton {
    var page: SavePage? { didSet { setNeedsDisplay() } }
    var advance: (() -> Bool)?

    override func accessibilityActivate() -> Bool { advance?() ?? false }

    override func draw(_ rect: CGRect) {
      guard let page, let c = UIGraphicsGetCurrentContext() else { return }
      SaveInk(c, bounds.size).speech(page, scale: UIFontMetrics.default.scaledValue(for: 1))
    }
  }

  final class SavePromptHUD: UIView {
    var swipeItems: [UIView] { choices }
    private let plate = SavePlate(), speech = SaveSpeech(), mark = UIImageView()
    private let choices = [StartRow(), StartRow()]
    private let feedback = UIImpactFeedbackGenerator(style: .soft)
    private weak var model: SavePrompt?
    private var page: SavePage?
    private var space = CGRect.zero

    override init(frame: CGRect) {
      super.init(frame: frame)
      clipsToBounds = true
      isHidden = true
      for view in [plate, speech] as [UIView] {
        addSubview(view)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.contentMode = .redraw
        view.layer.shadowColor = UIColor.black.cgColor
        view.layer.shadowRadius = 5
        view.layer.shadowOffset = CGSize(width: 0, height: 4)
        view.layer.shadowOpacity = 0.34
        view.isAccessibilityElement = true
      }
      plate.isUserInteractionEnabled = false
      plate.accessibilityIdentifier = "Save record"
      plate.accessibilityTraits = .staticText
      speech.accessibilityIdentifier = "Save prompt"
      speech.advance = { [weak self] in self?.model?.advance() ?? false }
      speech.addAction(
        UIAction { [weak self] _ in _ = self?.speech.advance?() }, for: .touchUpInside)
      mark.contentMode = .scaleAspectFit
      mark.isAccessibilityElement = false
      speech.addSubview(mark)
      for (i, button) in choices.enumerated() {
        addSubview(button)
        button.isExclusiveTouch = true
        button.addAction(
          UIAction { [weak self] _ in
            guard let self, self.model?.select(i) == true else { return }
            self.feedback.impactOccurred(intensity: 0.52)
          }, for: .touchUpInside)
      }
      registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
        (view: SavePromptHUD, _: UITraitCollection) in
        view.plate.setNeedsDisplay()
        view.speech.setNeedsDisplay()
      }
      NotificationCenter.default.addObserver(
        self, selector: #selector(reduceMotionChanged),
        name: UIAccessibility.reduceMotionStatusDidChangeNotification,
        object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    func arrange(_ layout: Layout, available: CGRect) {
      frame = layout.screen
      space = available.intersection(frame).offsetBy(dx: -frame.minX, dy: -frame.minY)
      setNeedsLayout()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      guard !space.isEmpty else { return }
      let layout = SaveLayout(space)
      plate.frame = layout.record
      speech.frame = layout.speech
      mark.frame = CGRect(
        x: speech.bounds.maxX - 43, y: speech.bounds.midY - 11, width: 21, height: 22)
      for (i, button) in choices.enumerated() {
        if button.frame.size != layout.choices[i].size { button.layer.mask = nil }
        button.frame = layout.choices[i]
      }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
      if page?.waiting == true && speech.frame.contains(point) { return true }
      return choices.contains { !$0.isHidden && $0.frame.contains(point) }
    }

    override func accessibilityPerformEscape() -> Bool { model?.cancel() ?? false }

    private func clearTracking() {
      speech.cancelTracking(with: nil)
      for button in choices { button.cancelTracking(with: nil) }
    }

    func update(_ model: SavePrompt?) {
      self.model = model
      let old = page
      guard let next = model?.page else {
        if !isHidden {
          clearTracking()
          page = nil
          isHidden = true
          mark.layer.removeAllAnimations()
          for choice in choices { choice.layer.mask = nil }
        }
        return
      }
      guard old != next else { return }
      let entered = old == nil
      let newText = old?.mode != next.mode || old?.message != next.message
      let ask = next.choice >= 0 && old?.choice != next.choice
      if newText || old?.waiting != next.waiting || ask { clearTracking() }
      page = next
      isHidden = false
      if old?.record != next.record {
        let info = next.record
        plate.record = info
        let details = info.items.map { "\($0.label) \($0.value)" }
        plate.accessibilityLabel = ([info.title, info.place] + details).joined(separator: ". ")
      }
      // The decision callback can finish one frame before the next printer
      // begins. Leave the paper in place, with no stale text or controls.
      speech.page = next
      speech.isHidden =
        next.mode == SavePromptClosing || (next.message.isEmpty && (entered || speech.isHidden))
      speech.isAccessibilityElement = !next.message.isEmpty
      speech.isUserInteractionEnabled = next.waiting
      speech.accessibilityTraits = next.waiting ? .button : .staticText
      speech.accessibilityHint = next.waiting ? "Double-tap to continue." : nil
      speech.accessibilityLabel = next.message.replacingOccurrences(of: "\n", with: " ")
      for (i, button) in choices.enumerated() {
        button.isHidden = next.choice < 0
        guard !button.isHidden else { continue }
        let title = next.record.answers[i]
        button.configure(
          title: title, symbol: i == 0 ? "checkmark" : "xmark", selected: next.choice == i)
        button.accessibilityIdentifier = i == 0 ? "Save Yes" : "Save No"
        button.accessibilityHint = i == 0 ? speech.accessibilityLabel : "Return to the Start menu."
      }
      if newText || next.waiting != old?.waiting { updateMark(next) }
      if entered || ask {
        setNeedsLayout()
        layoutIfNeeded()
        if entered { deal() }
        if ask && (entered || old?.choice == -1) {
          for (i, button) in choices.enumerated() { button.paint(after: 0.037 * Double(i)) }
        }
      }
      // Announce whole lines, never individual typewriter glyphs. Direct
      // focus to the prose before offering an irreversible choice.
      if !next.message.isEmpty && UIAccessibility.isVoiceOverRunning {
        let decision = ask && (entered || old?.choice == -1)
        let wait = next.waiting && old?.waiting != true
        let status = next.mode == SavePromptWriting || next.mode == SavePromptSaved
        if decision || wait || (newText && status) {
          UIAccessibility.post(notification: .layoutChanged, argument: speech)
        }
      }
    }

    private func deal() {
      guard !UIAccessibility.isReduceMotionEnabled else { return }
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 0
      fade.toValue = 1
      fade.duration = 0.19
      plate.layer.add(fade, forKey: "deal")
      let settle = CAKeyframeAnimation(keyPath: "transform.translation.x")
      settle.values = [-23, 2, 0]
      settle.keyTimes = [0, 0.74, 1]
      settle.duration = 0.31
      settle.timingFunctions = [.init(name: .easeOut), .init(name: .easeInEaseOut)]
      plate.layer.add(settle, forKey: "settle")
    }

    @objc private func reduceMotionChanged() {
      if UIAccessibility.isReduceMotionEnabled {
        plate.layer.removeAllAnimations()
        for button in choices { button.layer.mask = nil }
      }
      if let page { updateMark(page) }
    }

    private func updateMark(_ page: SavePage) {
      mark.layer.removeAllAnimations()
      let writing = page.mode == SavePromptWriting
      let success = page.mode == SavePromptSaved
      let symbol: String?
      if writing {
        symbol = "arrow.triangle.2.circlepath"
      } else if success {
        symbol = "checkmark.seal.fill"
      } else if page.waiting {
        symbol = "chevron.down"
      } else if page.caution {
        symbol = "exclamationmark.triangle.fill"
      } else {
        symbol = nil
      }
      mark.tintColor = UIColor(cgColor: pigment(success ? 0x74f1bc : goldInk))
      mark.image = symbol.flatMap {
        UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(weight: .heavy))
      }
      guard !UIAccessibility.isReduceMotionEnabled else { return }
      if writing {
        // Indeterminate throughout flash I/O. Only the game declares success.
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = 0
        turn.toValue = Double.pi * 2
        turn.duration = 1.1
        turn.repeatCount = .infinity
        mark.layer.add(turn, forKey: "write")
      } else if success {
        let stamp = CAKeyframeAnimation(keyPath: "transform.scale")
        stamp.values = [1.58, 0.89, 1]
        stamp.duration = 0.28
        mark.layer.add(stamp, forKey: "seal")
      } else if page.waiting {
        let more = CABasicAnimation(keyPath: "transform.translation.y")
        more.fromValue = -2
        more.toValue = 2
        more.duration = 0.48
        more.autoreverses = true
        more.repeatCount = .infinity
        more.timingFunction = .init(name: .easeInEaseOut)
        mark.layer.add(more, forKey: "continue")
      }
    }
  }
#endif
