import CoreGraphics
import Foundation

private func dexText<T>(_ value: T) -> String {
  withUnsafeBytes(of: value) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

// As with the Bag, the display thread samples once after each emulated tick.
// No copy of the save, cursor, or unlocked species persists across sessions.
final class IndexBook {
  struct Row {
    let number: String
    let species: Int32
    let caught: Bool
    let name: String
    var seen: Bool { species != 0 }
  }

  final class Catalog {
    let rows: [Row]
    let region: String
    let seen, caught: Int
    let heading: String

    let marks: [UInt8]
    let frame: UInt32

    init?(_ state: IndexBookState) {
      if state.count == 0 {
        var dots = [UInt8](repeating: 0, count: 386)
        var tick: UInt32 = 0
        let count = Int(indexBookSurvey(&dots, &tick))
        guard count > 0 else { return nil }
        marks = Array(dots.prefix(count))
        frame = tick
        rows = []
        region = count == 386 ? "NATIONAL" : "HOENN"
        heading = region
        seen = marks.filter { $0 > 0 }.count
        caught = marks.filter { $0 == 2 }.count
        return
      }
      marks = []
      frame = 0
      var raw = [IndexBookRow](repeating: IndexBookRow(), count: Int(state.count))
      guard indexBookList(&raw, state.count) else { return nil }
      rows = raw.map {
        Row(
          number: String(format: "%03d", $0.number), species: $0.species,
          caught: $0.caught, name: dexText($0.name))
      }
      region = state.national ? "NATIONAL" : "HOENN"
      seen = Int(state.seen)
      caught = Int(state.caught)
      let orders = ["", "A–Z", "HEAVIEST", "LIGHTEST", "TALLEST", "SMALLEST"]
      heading = state.order == 0 ? region : region + " · " + orders[Int(state.order)]
    }
  }

  enum Request {
    case row(Int)
    case viewer(Int)
    case shortcut(Int)
    case back, previous, next, menu
  }

  private(set) var catalog: Catalog?
  private(set) var state: IndexBookState?
  private var request: Request?
  private var jump: Int?
  private var remaining = 0
  private var release = false

  var destination: Int? {
    if case .row(let index) = request { return index }
    return nil
  }

  func sample() {
    var s = IndexBookState()
    guard indexBookRead(&s) else {
      reset()
      return
    }
    if s.count == 0 {
      reset()
      catalog = Catalog(s)
      if catalog != nil { state = s }
      return
    }
    if state?.count != s.count || state?.national != s.national || state?.order != s.order
      || state?.seen != s.seen || state?.caught != s.caught
    {
      cancel()
      catalog = Catalog(s)
    }
    guard let catalog, !s.detail || catalog.rows[Int(s.cursor)].seen else {
      reset()
      return
    }
    if s.leaving || state?.detail != s.detail { cancel() }
    state = s
  }

  func reset() {
    cancel()
    catalog = nil
    state = nil
  }

  private func cancel() {
    request = nil
    jump = nil
    release = false
  }

  func select(_ intent: Request) {
    guard let s = state, let catalog, s.count > 0, !s.leaving else { return }
    var action = intent
    let cursor = Int(s.cursor)
    switch intent {
    case .row(let goal):
      guard !s.detail, catalog.rows.indices.contains(goal),
        s.menu < 0 || destination != nil
      else { return }
      // A trek across the National list can take hundreds of frames. Use
      // the real Start shortcuts when either end cuts off at least five pages.
      let fromEnd = catalog.rows.count - 1 - goal
      let faster = min(goal, fromEnd) + 35 <= abs(cursor - goal)
      jump = faster ? (goal <= fromEnd ? 1 : 2) : (s.menu >= 0 ? 0 : nil)
    case .shortcut(let i):
      guard s.menu >= 0, (0...3).contains(i) else { return }
      if i == 0 { action = .back }
    case .viewer(let tab):
      guard s.detail, s.ready, (0...3).contains(tab) else { return }
    case .previous, .next:
      guard s.detail else { return }
    case .menu:
      guard !s.detail, s.menu < 0 else { return }
    case .back: break
    }
    request = action
    remaining = 480
  }

  func input(_ pad: Pad) -> Pad {
    guard let request, let s = state, let catalog else { return pad }
    guard pad.keys == 0, pad.taps == 0, pad.digital == 0, remaining > 0 else {
      cancel()
      return pad
    }
    remaining -= 1
    if release || !s.ready {
      release = false
      return pad
    }
    var result = pad
    release = true
    let cursor = Int(s.cursor)
    let menu = Int(s.menu)
    switch request {
    case .row(let goal):
      if let jump {
        if menu < 0 {
          result.taps = 8
        } else if menu != jump {
          result.taps = menu < jump ? 128 : 64
        } else {
          self.jump = nil
          result.taps = 1
        }
      } else if menu < 0 {
        let delta = goal - cursor
        if delta == 0 {
          // Even if an A on a gap is a no-op today, never emit one.
          if catalog.rows[goal].seen { result.taps = 1 }
          cancel()
        } else if abs(delta) >= 4 || goal == 0 || goal == catalog.rows.count - 1 {
          result.taps = delta < 0 ? 32 : 16  // seven places, clipped at the ends
        } else {
          result.taps = delta < 0 ? 64 : 128
        }
      }
    case .shortcut(let goal):
      if menu < 0 {
        cancel()
      } else if menu == goal {
        result.taps = 1
        cancel()
      } else {
        result.taps = menu < goal ? 128 : 64
      }
    case .viewer(let goal):
      let tab = Int(indexBookTab())
      guard (0...3).contains(tab) else {
        cancel()
        return pad
      }
      if tab == goal {
        result.taps = 1
        cancel()
      } else {
        result.taps = tab < goal ? 16 : 32
      }
    case .back:
      result.taps = 2
      cancel()
    case .previous:
      result.taps = 64
      cancel()
    case .next:
      result.taps = 128
      cancel()
    case .menu:
      result.taps = 8
      cancel()
    }
    return result
  }
}

// The same sea and gold as the counters. Sweep the current marks on the
// cartridge clock while Emerald assembles the list or reloads the field.
extension IndexBook.Catalog {
  func drawSurvey(_ c: CGContext, in bounds: CGRect, reduced: Bool) {
    let columns = marks.count == 386 ? 24 : 18
    let lines = (marks.count + columns - 1) / columns
    let pitch = min(bounds.width / CGFloat(columns + 2), bounds.height / CGFloat(lines + 2))
    let left = bounds.midX - pitch * CGFloat(columns - 1) / 2
    let top = bounds.midY - pitch * CGFloat(lines - 1) / 2
    let sweep = CGFloat(frame % 60) / 60 * CGFloat(columns + 8) - 4
    let colors = [
      CGColor(gray: 1, alpha: 0.17), CGColor(red: 0.5, green: 0.96, blue: 0.83, alpha: 1),
      CGColor(red: 1, green: 0.82, blue: 0.32, alpha: 1),
    ]
    for (i, mark) in marks.enumerated() {
      let x = CGFloat(i % columns)
      let y = CGFloat(i / columns)
      let glow = reduced ? 0 : max(0, 1 - abs(x - sweep) / 4)
      let r = pitch * ([0.14, 0.29, 0.36][Int(mark)] + glow * 0.1)
      c.setFillColor(colors[Int(mark)])
      c.fillEllipse(
        in: CGRect(
          x: left + x * pitch - r, y: top + y * pitch - r,
          width: 2 * r, height: 2 * r))
    }
  }
}

#if canImport(UIKit)
  import UIKit

  private final class DexSurvey: UIView {
    var list: IndexBook.Catalog? {
      didSet {
        isHidden = list == nil
        if list != nil { setNeedsDisplay() }
      }
    }
    override func draw(_ rect: CGRect) {
      guard let c = UIGraphicsGetCurrentContext() else { return }
      list?.drawSurvey(c, in: bounds, reduced: UIAccessibility.isReduceMotionEnabled)
    }
  }

  private let paper = UIColor(red: 1, green: 0.977, blue: 0.9, alpha: 1)
  private let inkBlue = UIColor(red: 0.025, green: 0.055, blue: 0.102, alpha: 1)
  private let sun = UIColor(red: 1, green: 0.82, blue: 0.32, alpha: 1)
  private let sea = UIColor(red: 0.50, green: 0.96, blue: 0.83, alpha: 1)
  private let poppy = UIColor(red: 0.85, green: 0.045, blue: 0.18, alpha: 1)

  private func headline(_ size: CGFloat) -> UIFont {
    UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size) ?? .boldSystemFont(ofSize: size)
  }

  @MainActor private func label(_ font: UIFont, _ color: UIColor = paper) -> UILabel {
    let l = UILabel()
    l.font = font
    l.textColor = color
    l.adjustsFontSizeToFitWidth = true
    l.minimumScaleFactor = 0.58
    return l
  }

  @MainActor private func key(_ symbol: String, _ title: String) -> UIButton {
    let b = UIButton(type: .system)
    b.setImage(
      UIImage(
        systemName: symbol,
        withConfiguration: UIImage.SymbolConfiguration(
          pointSize: 18, weight: .black)), for: .normal)
    b.tintColor = paper
    b.accessibilityLabel = title
    b.accessibilityIdentifier = "Dex " + title
    return b
  }

  // A long, ragged gouache stroke shared by the masthead, cursor and entry page.
  @MainActor private func stroke(_ box: CGRect, _ color: UIColor, edge: UIColor) {
    let w = box.width
    let h = box.height
    guard w > 0, h > 0, let c = UIGraphicsGetCurrentContext() else { return }
    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: box.minX, y: box.minY)
    let shape = UIBezierPath()
    shape.move(to: CGPoint(x: 9, y: 5))
    shape.addQuadCurve(to: CGPoint(x: w - 1, y: 1), controlPoint: CGPoint(x: w * 0.66, y: 0))
    shape.addLine(to: CGPoint(x: w - 9, y: h * 0.28))
    shape.addLine(to: CGPoint(x: w - 5, y: h * 0.26))
    shape.addLine(to: CGPoint(x: w - 14, y: h - 5))
    shape.addLine(to: CGPoint(x: w * 0.44, y: h - 4))
    shape.addLine(to: CGPoint(x: w * 0.60, y: h - 3))
    shape.addLine(to: CGPoint(x: 1, y: h - 1))
    shape.addLine(to: CGPoint(x: 5, y: h * 0.62))
    shape.addLine(to: CGPoint(x: 2, y: h * 0.65))
    shape.close()
    color.setFill()
    shape.fill()
    let bristle = UIBezierPath()
    bristle.move(to: CGPoint(x: w * 0.09, y: h))
    bristle.addQuadCurve(
      to: CGPoint(x: w - 10, y: h - 4),
      controlPoint: CGPoint(x: w * 0.77, y: h - 6))
    bristle.addLine(to: CGPoint(x: w * 0.65, y: h - 5))
    bristle.addLine(to: CGPoint(x: w - 4, y: h - 8))
    bristle.addLine(to: CGPoint(x: w - 10, y: h - 3))
    bristle.close()
    edge.setFill()
    bristle.fill()
  }

  // The two totals double as filters. A second tap restores the full ROM ordering.
  private final class DexCounter: UIControl {
    private let count = label(.monospacedDigitSystemFont(ofSize: 20, weight: .black))
    private let title = label(.systemFont(ofSize: 10, weight: .heavy))
    private let glyph = UIImageView()
    private let line = UIView()

    init(_ caption: String, _ symbol: String, _ tint: UIColor) {
      super.init(frame: .zero)
      isAccessibilityElement = true
      accessibilityLabel = caption
      accessibilityIdentifier = "Dex " + caption
      title.text = caption.uppercased()
      title.textAlignment = .center
      title.textColor = tint
      line.backgroundColor = tint
      glyph.image = UIImage(systemName: symbol)
      glyph.contentMode = .scaleAspectFit
      glyph.tintColor = tint
      for v in [line, glyph, count, title] {
        v.isUserInteractionEnabled = false
        addSubview(v)
      }
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ value: Int, selected: Bool) {
      count.text = String(value)
      line.isHidden = !selected
      accessibilityValue = count.text
      accessibilityHint = selected ? "Show all numbers" : "Filter list"
      accessibilityTraits = selected ? [.selected, .button] : .button
      setNeedsLayout()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let w = bounds.width
      let mid = bounds.midY
      let width = min(w - 23, count.intrinsicContentSize.width + 1)
      let x = (w - width - 21) / 2
      glyph.frame = CGRect(x: x, y: mid - 14, width: 17, height: 16)
      count.frame = CGRect(x: x + 21, y: mid - 19, width: width, height: 25)
      title.frame = CGRect(x: 3, y: mid + 5, width: w - 6, height: 14)
      line.frame = CGRect(x: 6, y: bounds.height - 3, width: w - 12, height: 3)
    }
  }

  private final class DexLine: UITableViewCell {
    private let number = label(.monospacedDigitSystemFont(ofSize: 13, weight: .bold))
    private let name = label(headline(19))
    private let face = UIImageView(), status = UIImageView()
    private var isCursor = false

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
      super.init(style: style, reuseIdentifier: reuseIdentifier)
      isOpaque = false
      backgroundColor = .clear
      contentMode = .redraw
      selectionStyle = .none
      isAccessibilityElement = true
      face.contentMode = .scaleAspectFit
      status.contentMode = .scaleAspectFit
      for v in [number, face, name, status] { contentView.addSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ row: IndexBook.Row, _ portrait: UIImage?, active: Bool) {
      isCursor = active
      let accent = row.caught ? sun : sea
      number.text = row.number
      number.textColor = active ? paper : (row.seen ? accent : paper.withAlphaComponent(0.65))
      name.text = row.seen ? row.name : "—  —  —  —"
      name.textColor = row.seen || active ? paper : paper.withAlphaComponent(0.32)
      status.image =
        row.seen ? UIImage(systemName: row.caught ? "checkmark.seal.fill" : "eye.fill") : nil
      status.tintColor = active ? sun : accent
      face.image = portrait
      face.layer.magnificationFilter = portrait?.size.width == 64 ? .nearest : .linear
      let state = row.caught ? "Caught" : (row.seen ? "Seen" : "Unseen")
      accessibilityLabel = [row.number, row.name, state].joined(separator: " ")
      accessibilityTraits = active ? [.selected, .button] : .button
      accessibilityIdentifier = "Dex row " + row.number
      setNeedsDisplay()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let w = contentView.bounds.width
      let h = contentView.bounds.height
      let d = w < 191 ? 0 : min(44, h - 5, w * 0.18)
      number.frame = CGRect(x: 12, y: 0, width: 31, height: h)
      face.frame = CGRect(x: 42, y: (h - d) / 2, width: d, height: d)
      name.frame = CGRect(x: 48 + d, y: 0, width: max(1, w - d - 84), height: h)
      status.frame = CGRect(x: w - 32, y: h / 2 - 9, width: 17, height: 18)
    }

    override func draw(_ rect: CGRect) {
      if isCursor {
        stroke(bounds, poppy, edge: sun)
      } else {
        paper.withAlphaComponent(0.12).setFill()
        UIRectFill(CGRect(x: 11, y: bounds.maxY - 1, width: bounds.width - 24, height: 0.7))
      }
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
      super.setHighlighted(highlighted, animated: animated)
      contentView.alpha = highlighted ? 0.56 : 1
    }
  }

  // A backlit field lens. The cut bands and registration ticks stay behind
  // the silhouette, so even a small or pale subject has a clean outline.
  private final class DexLens: UIView {
    private let face = UIImageView()
    private let unknown = label(headline(72), paper.withAlphaComponent(0.55))

    override init(frame: CGRect) {
      super.init(frame: frame)
      isOpaque = false
      isUserInteractionEnabled = false
      contentMode = .redraw
      addSubview(face)
      addSubview(unknown)
      unknown.textAlignment = .center
      unknown.text = "?"
      face.contentMode = .scaleAspectFit
      face.layer.shadowColor = inkBlue.cgColor
      face.layer.shadowOffset = CGSize(width: 1, height: 5)
      face.layer.shadowRadius = 4
      face.layer.shadowOpacity = 0.53
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ image: UIImage?) {
      guard face.image !== image else { return }
      face.image = image
      unknown.isHidden = image != nil
      face.layer.magnificationFilter = image?.size.width == 64 ? .nearest : .linear
      setNeedsDisplay()
      guard !UIAccessibility.isReduceMotionEnabled, image != nil else { return }
      let enter = CABasicAnimation(keyPath: "transform.scale")
      enter.fromValue = 0.87
      enter.toValue = 1
      enter.duration = 0.24
      enter.timingFunction = CAMediaTimingFunction(name: .easeOut)
      face.layer.add(enter, forKey: "focus")
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      unknown.frame = bounds
      face.frame = bounds.insetBy(dx: 2, dy: 2)
    }

    override func draw(_ rect: CGRect) {
      guard let c = UIGraphicsGetCurrentContext() else { return }
      let r = min(bounds.width, bounds.height) * 0.415
      guard r > 0 else { return }
      let tint = face.image == nil ? paper.withAlphaComponent(0.32) : sea
      c.translateBy(x: bounds.midX, y: bounds.midY)
      c.rotate(by: -0.23)
      if let light = CGGradient(
        colorsSpace: nil,
        colors: [
          tint.withAlphaComponent(face.image == nil ? 0.08 : 0.43).cgColor,
          tint.withAlphaComponent(0).cgColor,
        ] as CFArray, locations: nil)
      {
        c.drawRadialGradient(
          light, startCenter: .zero, startRadius: 0,
          endCenter: .zero, endRadius: r * 1.19, options: [])
      }
      for side in [CGFloat.zero, CGFloat.pi] {
        let arc = UIBezierPath(
          arcCenter: .zero, radius: r * 0.8, startAngle: side + 0.09,
          endAngle: side + .pi - 0.09, clockwise: true)
        tint.withAlphaComponent(0.12).setStroke()
        arc.lineWidth = r * 0.24
        arc.stroke()
      }
      for i in 0..<48 {
        let major = i % 6 == 0
        c.setFillColor((major ? sun : tint).withAlphaComponent(major ? 0.85 : 0.44).cgColor)
        c.fill(CGRect(x: -0.75, y: r, width: 1.5, height: r * (major ? 0.13 : 0.05)))
        c.rotate(by: .pi / 24)
      }
    }
  }

  private final class DexSpotlight: UIControl {
    private let lens = DexLens()
    private let number = label(.monospacedDigitSystemFont(ofSize: 15, weight: .heavy), sun)
    private let name = label(headline(24))
    private let action = label(.systemFont(ofSize: 12, weight: .heavy), sea)

    override init(frame: CGRect) {
      super.init(frame: frame)
      isAccessibilityElement = true
      addSubview(lens)
      for item in [number, name, action] {
        item.textAlignment = .center
        addSubview(item)
      }
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ row: IndexBook.Row, portrait: UIImage?, moving: Bool) {
      lens.set(portrait)
      number.text = "№ " + row.number
      name.text = row.seen ? row.name : "UNSEEN"
      action.text = moving ? "Locating…" : (row.seen ? "View entry  ›" : nil)
      isEnabled = row.seen && !moving
      accessibilityTraits = isEnabled ? .button : .staticText
      accessibilityLabel = [number.text, name.text, action.text].compactMap { $0 }.joined(
        separator: " ")
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let h = bounds.height
      let w = bounds.width
      let d = min(270, w, max(1, h - 91))
      let y = (h - d - 85) / 2
      number.frame = CGRect(x: 3, y: y, width: w - 6, height: 24)
      lens.frame = CGRect(x: (w - d) / 2, y: y + 27, width: d, height: d)
      name.frame = CGRect(x: 6, y: lens.frame.maxY + 3, width: w - 12, height: 30)
      action.frame = CGRect(x: 3, y: name.frame.maxY, width: w - 6, height: 21)
    }
  }

  private final class DexPaper: UIView {
    let body = label(.systemFont(ofSize: 16, weight: .medium), inkBlue)
    private let lock = UIImageView(image: UIImage(systemName: "lock.fill"))

    override init(frame: CGRect) {
      super.init(frame: frame)
      contentMode = .redraw
      isOpaque = false
      addSubview(body)
      body.numberOfLines = 0
      body.adjustsFontSizeToFitWidth = false
      addSubview(lock)
      lock.contentMode = .scaleAspectFit
      lock.tintColor = poppy
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ text: String?) {
      lock.isHidden = text != nil
      body.text =
        text ?? "Catch this Pokémon to record its classification, height, weight and Pokédex entry."
    }

    func height(_ width: CGFloat, compact: Bool) -> CGFloat {
      let inset: CGFloat = lock.isHidden ? 44 : 74
      body.font = .systemFont(ofSize: compact ? 15 : 17, weight: .medium)
      let size = body.sizeThatFits(
        CGSize(width: max(1, width - inset), height: .greatestFiniteMagnitude))
      return ceil(size.height) + 34
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let x: CGFloat = lock.isHidden ? 20 : 50
      lock.frame = CGRect(x: 20, y: bounds.midY - 12, width: 20, height: 24)
      body.frame = CGRect(x: x, y: 13, width: bounds.width - x - 24, height: bounds.height - 26)
    }

    override func draw(_ rect: CGRect) {
      stroke(bounds, paper, edge: sun)
    }
  }

  // On a short tabletop display the entire entry scrolls under a fixed navigation
  // bar. Measure the localized glyphs instead of assuming four lines will fit.
  private final class DexPage: UIScrollView, UIGestureRecognizerDelegate {
    private let lens = DexLens(), sheet = DexPaper()
    private let mark = UIImageView()
    private let name = label(headline(33)),
      category = label(.systemFont(ofSize: 14, weight: .semibold))
    private let status = label(.systemFont(ofSize: 12, weight: .heavy))
    private let heightLabel = label(.systemFont(ofSize: 11, weight: .heavy), sea)
    private let weightLabel = label(.systemFont(ofSize: 11, weight: .heavy), sea)
    private let heightValue = label(.monospacedDigitSystemFont(ofSize: 18, weight: .bold))
    private let weightValue = label(.monospacedDigitSystemFont(ofSize: 18, weight: .bold))
    private var laidOut = CGSize.zero

    override init(frame: CGRect) {
      super.init(frame: frame)
      contentInsetAdjustmentBehavior = .never
      indicatorStyle = .white
      heightLabel.text = "HEIGHT"
      weightLabel.text = "WEIGHT"
      for v in [
        lens, status, mark, name, category, heightLabel, weightLabel, heightValue, weightValue,
        sheet,
      ] {
        addSubview(v)
      }
    }
    required init?(coder: NSCoder) { fatalError() }

    func gestureRecognizer(
      _ gesture: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
      gesture is UISwipeGestureRecognizer && other === panGestureRecognizer
    }

    private func imprint(_ tiles: [UInt8]) -> UIImage? {
      guard tiles.contains(where: { $0 != 0 }) else { return nil }
      return UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { context in
        context.cgContext.setFillColor(paper.cgColor)
        for y in 0..<16 {
          for x in 0..<16 {
            let tile = y / 8 * 2 + x / 8
            if tiles[tile * 8 + y % 8] & (1 << (x % 8)) != 0 {
              context.cgContext.fill(CGRect(x: x * 2, y: y * 2, width: 2, height: 2))
            }
          }
        }
      }
    }

    func show(_ row: IndexBook.Row, _ data: IndexBookEntry, _ portrait: UIImage?) {
      lens.set(portrait)
      mark.image = imprint(withUnsafeBytes(of: data.footprint) { Array($0) })
      name.text = row.name
      status.textColor = row.caught ? sun : sea
      status.text = row.caught ? "✓  CAUGHT" : "SEEN"
      if row.caught {
        category.text = dexText(data.category) + " POKÉMON"
        heightValue.text = String(format: "%d′%02d″", data.inches / 12, data.inches % 12)
        weightValue.text = "\(data.tenthsLb / 10).\(data.tenthsLb % 10) lbs"
        sheet.set(dexText(data.text))
      } else {
        category.text = cartridgeText(emeraldAddress(0x085e_86b8)).uppercased()
        heightValue.text = "??′??″"
        weightValue.text = "????.? lbs"
        sheet.set(nil)
      }
      setContentOffset(.zero, animated: false)
      laidOut = .zero
      setNeedsLayout()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      guard bounds.size != laidOut, bounds.width > 0 else { return }
      laidOut = bounds.size
      let w = bounds.width
      let h = bounds.height
      let textHeight = sheet.height(w, compact: h < 330 || w < 360)
      let top = max(130, min(320, h - textHeight - 8))
      let y = max(0, (h - top - textHeight - 8) / 2)
      let d = min(w * 0.41, top)
      let x = w * 0.425
      let available = w - x - 12
      lens.frame = CGRect(x: (x - d) / 2, y: y + (top - d) / 2, width: d, height: d)
      let mid = y + top / 2
      status.frame = CGRect(x: x, y: mid - 61, width: available - 32, height: 17)
      mark.frame = CGRect(x: w - 42, y: mid - 68, width: 30, height: 30)
      name.frame = CGRect(x: x - 1, y: mid - 44, width: available, height: 38)
      category.frame = CGRect(x: x, y: mid - 5, width: available, height: 19)
      let split = available * 0.43
      for (a, b, left, width) in [
        (heightLabel, heightValue, x, split - 4),
        (weightLabel, weightValue, x + split, available - split),
      ] {
        a.frame = CGRect(x: left, y: mid + 22, width: width, height: 14)
        b.frame = CGRect(x: left, y: mid + 36, width: width, height: 25)
      }
      sheet.frame = CGRect(x: 0, y: y + top + 3, width: w, height: textHeight)
      contentSize = CGSize(width: w, height: sheet.frame.maxY + 5)
    }
  }

  private final class DexTitle: UIControl {
    let region = label(.systemFont(ofSize: 10, weight: .black), sun)
    private let title = label(headline(25))
    private let arrow = UIImageView(image: UIImage(systemName: "chevron.down"))

    override init(frame: CGRect) {
      super.init(frame: frame)
      isOpaque = false
      contentMode = .redraw
      isAccessibilityElement = true
      accessibilityTraits = .button
      accessibilityIdentifier = "Dex menu"
      title.text = "POKÉDEX"
      arrow.tintColor = sun
      arrow.contentMode = .scaleAspectFit
      for view in [title, region, arrow] { addSubview(view) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
      super.layoutSubviews()
      let w = bounds.width
      region.frame = CGRect(x: 17, y: bounds.midY - 18, width: w - 34, height: 12)
      title.frame = CGRect(x: 14, y: bounds.midY - 9, width: w - 49, height: 27)
      arrow.frame = CGRect(x: w - 33, y: bounds.midY - 7, width: 15, height: 15)
    }
    override func draw(_ rect: CGRect) {
      stroke(bounds, poppy, edge: sun)
    }
  }

  final class IndexBookHUD: UIView, UITableViewDelegate, UITableViewDataSource {
    private enum Filter { case all, seen, caught }
    private struct Focus: Equatable {
      let row: Int
      let moving, detail: Bool
      let menu: Int
      let leaving: Bool
    }

    private weak var book: IndexBook?
    private var catalog: IndexBook.Catalog?
    private var focus: Focus?
    private var filter = Filter.all
    private var indices = [Int]()
    private var space = CGRect.zero
    private let portraits = NSCache<NSNumber, UIImage>()
    private let backdrop = CAGradientLayer()
    private let divider = UIView(), masthead = DexTitle()
    private let seen = DexCounter("Seen", "eye.fill", sea)
    private let caught = DexCounter("Caught", "checkmark.seal.fill", sun)
    private let close = key("xmark", "Close Pokédex")
    private let table = UITableView(frame: .zero, style: .plain)
    private let spotlight = DexSpotlight()
    private let survey = DexSurvey()
    private let detail = DexPage()
    private let tabs = DexViewerTabs()
    private let number = label(headline(23), sun)
    private let previous = key("chevron.left", "Previous seen Pokémon")
    private let forward = key("chevron.right", "Next seen Pokémon")
    private let back = key("list.bullet", "Return to list")
    private let cover = UIControl()
    private let shortcuts = (0..<4).map { _ in StartRow() }
    private let feedback = UIImpactFeedbackGenerator(style: .soft)

    override init(frame: CGRect) {
      super.init(frame: frame)
      isHidden = true
      clipsToBounds = true
      backgroundColor = inkBlue
      portraits.countLimit = 40
      backdrop.colors = [
        UIColor(red: 0.06, green: 0.27, blue: 0.29, alpha: 1).cgColor,
        UIColor(red: 0.033, green: 0.10, blue: 0.16, alpha: 1).cgColor, inkBlue.cgColor,
      ]
      backdrop.startPoint = CGPoint(x: 0, y: 0.24)
      backdrop.endPoint = CGPoint(x: 1, y: 0.58)
      layer.addSublayer(backdrop)
      survey.isHidden = true
      survey.backgroundColor = .clear
      survey.contentMode = .redraw
      divider.backgroundColor = paper.withAlphaComponent(0.22)
      table.register(DexLine.self, forCellReuseIdentifier: "row")
      table.backgroundColor = .clear
      table.contentInsetAdjustmentBehavior = .never
      table.separatorStyle = .none
      table.indicatorStyle = .white
      table.delegate = self
      table.dataSource = self
      table.accessibilityIdentifier = "Pokédex"
      table.estimatedRowHeight = 0
      cover.backgroundColor = inkBlue.withAlphaComponent(0.86)
      cover.accessibilityViewIsModal = true
      for v in [
        divider, masthead, seen, caught, close, spotlight, table, detail, back, number,
        previous, forward, tabs, cover, survey,
      ] {
        addSubview(v)
      }
      for (control, intent) in [
        (masthead as UIControl, IndexBook.Request.menu),
        (close, .back), (cover, .back), (back, .back),
        (previous, .previous), (forward, .next),
      ] {
        control.addAction(UIAction { [weak self] _ in self?.request(intent) }, for: .touchUpInside)
      }
      tabs.choose = { [weak self] in self?.request(.viewer($0)) }
      spotlight.addAction(
        UIAction { [weak self] _ in
          if let i = self?.focus?.row { self?.request(.row(i)) }
        }, for: .touchUpInside)
      seen.addAction(UIAction { [weak self] _ in self?.toggle(.seen) }, for: .touchUpInside)
      caught.addAction(UIAction { [weak self] _ in self?.toggle(.caught) }, for: .touchUpInside)
      for (i, button) in shortcuts.enumerated() {
        cover.addSubview(button)
        button.addAction(
          UIAction { [weak self] _ in
            self?.request(i == 0 ? .back : .shortcut(i))
          }, for: .touchUpInside)
      }
      for direction: UISwipeGestureRecognizer.Direction in [.left, .right] {
        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(turn(_:)))
        swipe.direction = direction
        swipe.delegate = detail
        detail.addGestureRecognizer(swipe)
      }
    }
    required init?(coder: NSCoder) { fatalError() }

    func arrange(_ layout: Layout, available: CGRect) {
      frame = layout.mode == .field ? available : layout.screen
      space = available.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: 6, dy: 3)
      if space.width > 720 { space = space.insetBy(dx: (space.width - 720) / 2, dy: 0) }
      setNeedsLayout()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      backdrop.frame = bounds
      CATransaction.commit()
      guard !space.isEmpty else { return }
      let x = space.minX
      let y = space.minY
      let w = space.width
      let h: CGFloat = space.height < 300 ? 49 : 56
      let buttonWidth = min(86, (w - 44) * 0.27)
      let titleWidth = min(170, w - 44 - 2 * buttonWidth)
      masthead.frame = CGRect(x: x, y: y, width: titleWidth, height: h)
      close.frame = CGRect(x: space.maxX - 44, y: y, width: 44, height: h)
      caught.frame = CGRect(x: close.frame.minX - buttonWidth, y: y, width: buttonWidth, height: h)
      seen.frame = caught.frame.offsetBy(dx: -buttonWidth, dy: 0)
      back.frame = CGRect(x: x, y: y, width: 46, height: h)
      forward.frame = CGRect(x: space.maxX - 48, y: y, width: 48, height: h)
      previous.frame = forward.frame.offsetBy(dx: -48, dy: 0)
      number.frame = CGRect(x: x + 49, y: y, width: w - 148, height: h)
      divider.frame = CGRect(x: x + 4, y: y + h + 1, width: w - 8, height: 1)
      let body = CGRect(x: x, y: y + h + 4, width: w, height: max(1, space.height - h - 4))
      survey.frame = body
      let split = body.divided(atDistance: 42, from: .minYEdge)
      tabs.frame = split.slice
      detail.frame = split.remainder
      let left = floor(w * 0.38)
      spotlight.frame = CGRect(x: x, y: body.minY, width: left, height: body.height)
      let resized = table.bounds.size != CGSize(width: w - left, height: body.height)
      table.frame = CGRect(x: x + left, y: body.minY, width: w - left, height: body.height)
      let rowHeight = max(48, min(64, floor(body.height / 6)))
      if table.rowHeight != rowHeight { table.rowHeight = rowHeight }
      cover.frame = bounds
      let height = min(60, space.height / 4)
      let width = min(245, w)
      for (i, button) in shortcuts.enumerated() {
        button.frame = CGRect(
          x: space.midX - width / 2, y: space.midY + CGFloat(i - 2) * height,
          width: width, height: height)
      }
      if resized { reveal() }
    }

    @objc private func turn(_ swipe: UISwipeGestureRecognizer) {
      if swipe.direction == .left && forward.isEnabled { request(.next) }
      if swipe.direction == .right && previous.isEnabled { request(.previous) }
    }

    private func request(_ intent: IndexBook.Request) {
      feedback.impactOccurred(intensity: 0.48)
      book?.select(intent)
    }

    private func toggle(_ kind: Filter) {
      guard let catalog else { return }
      feedback.impactOccurred(intensity: 0.38)
      filter = filter == kind ? .all : kind
      reload(catalog)
      table.setContentOffset(.zero, animated: false)
      reveal()
    }

    private func reload(_ list: IndexBook.Catalog) {
      indices = list.rows.indices.filter { i in
        switch filter {
        case .all: return true
        case .seen: return list.rows[i].seen
        case .caught: return list.rows[i].caught
        }
      }
      // The weight and height orderings may already contain only caught rows.
      seen.set(list.seen, selected: filter == .seen)
      caught.set(list.caught, selected: filter == .caught)
      caught.isEnabled = list.rows.contains { $0.caught }
      caught.alpha = caught.isEnabled ? 1 : 0.5
      table.reloadData()
    }

    private func reveal() {
      guard !table.bounds.isEmpty, !table.isDragging, !table.isDecelerating,
        let focus, !focus.detail, let i = indices.firstIndex(of: focus.row)
      else { return }
      let path = IndexPath(row: i, section: 0)
      if !table.bounds.contains(table.rectForRow(at: path)) {
        table.scrollToRow(at: path, at: .middle, animated: false)
      }
    }

    private func portrait(_ i: Int) -> UIImage? {
      guard let row = catalog?.rows[i], row.seen else { return nil }
      let id = NSNumber(value: row.species)
      if let image = portraits.object(forKey: id) { return image }
      let image =
        UIImage(
          contentsOfFile: content.appendingPathComponent(
            "dex/\(row.species)/face.png"
          ).path)
        ?? UIImage(
          contentsOfFile: content.appendingPathComponent("rescue/face\(row.species).png").path)
        ?? front(i, row.species)
      if let image { portraits.setObject(image, forKey: id) }
      return image
    }

    private func front(_ index: Int, _ species: Int32) -> UIImage? {
      var pixels = [UInt32](repeating: 0, count: 4096)
      guard indexBookSprite(Int32(index), species, &pixels),
        let provider = CGDataProvider(data: pixels.withUnsafeBytes { Data($0) } as CFData),
        let cg = CGImage(
          width: 64, height: 64, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 256,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
          provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
      else { return nil }
      return UIImage(cgImage: cg)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
      indices.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
      let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: path) as! DexLine
      configure(cell, at: path)
      return cell
    }

    private func configure(_ cell: DexLine, at path: IndexPath) {
      guard let catalog, indices.indices.contains(path.row) else { return }
      let i = indices[path.row]
      cell.set(catalog.rows[i], portrait(i), active: i == focus?.row)
    }

    func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
      table.deselectRow(at: path, animated: false)
      if indices.indices.contains(path.row) { request(.row(indices[path.row])) }
    }

    private func animateIn(_ view: UIView) {
      guard !UIAccessibility.isReduceMotionEnabled else { return }
      let transition = CATransition()
      transition.type = .fade
      transition.duration = 0.17
      view.layer.add(transition, forKey: "entry")
    }

    func update(_ model: IndexBook?) {
      book = model
      if let list = model?.catalog, !list.marks.isEmpty {
        let prior = survey.list
        survey.list = list
        if prior?.heading == list.heading && prior?.seen == list.seen
          && prior?.caught == list.caught
        {
          return
        }
        isHidden = false
        isUserInteractionEnabled = false
        catalog = nil
        focus = nil
        indices.removeAll()
        for v in [close, spotlight, table, detail, back, number, previous, forward, tabs, cover] {
          v.isHidden = true
        }
        for v in [masthead, seen, caught] { v.isHidden = false }
        masthead.region.text = list.heading
        seen.set(list.seen, selected: false)
        caught.set(list.caught, selected: false)
        caught.alpha = 1
        return
      }
      if !survey.isHidden { survey.list = nil }
      guard let model, let list = model.catalog, let state = model.state else {
        guard !isHidden else { return }
        isHidden = true
        catalog = nil
        focus = nil
        indices.removeAll()
        table.reloadData()
        portraits.removeAllObjects()
        return
      }
      tabs.show(
        state.detail ? Int(indexBookTab()) : nil, ready: state.ready,
        caught: list.rows[Int(state.cursor)].caught)
      let fresh = catalog !== list
      let previousFocus = focus
      let pending = model.destination
      let current = Focus(
        row: pending ?? Int(state.cursor), moving: pending != nil,
        detail: state.detail, menu: pending == nil ? Int(state.menu) : -1,
        leaving: state.leaving)
      guard fresh || previousFocus != current else { return }
      catalog = list
      focus = current
      let row = list.rows[current.row]
      if fresh {
        filter = .all
        masthead.region.text = list.heading
        masthead.accessibilityLabel = list.heading + " Pokédex menu"
        reload(list)
        table.setContentOffset(.zero, animated: false)
      } else if !current.detail && previousFocus?.row != current.row
        && !indices.contains(current.row)
      {
        filter = .all
        reload(list)
      }
      isHidden = false
      isUserInteractionEnabled = !current.leaving
      for v in [masthead, close, seen, caught, spotlight, table] { v.isHidden = current.detail }
      for v in [back, number, previous, forward, detail] { v.isHidden = !current.detail }
      if current.detail {
        var entry = IndexBookEntry()
        guard indexBookEntry(Int32(current.row), row.species, &entry) else {
          update(nil)
          return
        }
        number.text = list.region + "   № " + row.number
        previous.isEnabled = list.rows.prefix(current.row).contains { $0.seen }
        forward.isEnabled = list.rows.dropFirst(current.row + 1).contains { $0.seen }
        detail.show(row, entry, portrait(current.row))
        animateIn(detail)
      } else {
        spotlight.show(row, portrait: portrait(current.row), moving: current.moving)
        for case let line as DexLine in table.visibleCells {
          if let path = table.indexPath(for: line) { configure(line, at: path) }
        }
        reveal()
        if fresh || previousFocus?.detail == true { animateIn(self) }
      }
      cover.isHidden = current.menu < 0
      if !cover.isHidden {
        let commands = [
          ("Back to list", "arrow.uturn.backward"), ("List top", "arrow.up.to.line"),
          ("List bottom", "arrow.down.to.line"), ("Close Pokédex", "xmark"),
        ]
        layoutIfNeeded()
        for (i, button) in shortcuts.enumerated() {
          button.configure(title: commands[i].0, symbol: commands[i].1, selected: current.menu == i)
          if (previousFocus?.menu ?? -1) < 0 {
            button.paint(after: Double(i) * 0.018)
          }
        }
      }
    }
  }
#endif
