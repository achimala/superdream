import CoreGraphics
import Foundation

private func searchText<T>(_ buffer: T) -> String {
  withUnsafeBytes(of: buffer) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

// Sample on the same tick as IndexBook. SELECT is the real deck button.
// Neither a query nor a list survives a handoff to the ordinary Pokédex.
final class DexSearch {
  enum Request: Equatable {
    case tab(Int)
    case viewer(Int)
    case field(Int)
    case option(Int)
    case result(Int)
    case shortcut(Int)
    case back, acknowledge, searchAgain, menu, previous, next
  }

  struct Page: Equatable {
    var mode: DexSearchMode
    let tab, field, count, cursor, menu, order: Int
    let values: [Int]
    let national, canSwitch: Bool
    let help: String

    init(_ s: DexSearchState) {
      mode = s.mode
      tab = Int(s.tab)
      field = Int(s.field)
      count = Int(s.count)
      cursor = Int(s.cursor)
      menu = Int(s.menu)
      order = Int(s.order)
      values = withUnsafeBytes(of: s.values) { $0.bindMemory(to: Int32.self).map(Int.init) }
      national = s.national
      canSwitch = s.canSwitch
      help = searchText(s.help)
    }

    var form: Bool { mode == DexTabs || mode == DexFields }
    var listing: Bool { mode == DexResults || mode == DexShortcuts || mode == DexResultEntry }
    var choice: Int { values[field] }  // Only while the options window is open
    func enabled(_ index: Int) -> Bool {
      form && tab != 2 && (0...6).contains(index) && (tab == 0 || index >= 4)
        && (index != 5 || canSwitch)
    }
  }

  private(set) var state: DexSearchState?
  private(set) var page: Page?
  private(set) var choices = [[String]]()
  private(set) var rows = [IndexBook.Row]()
  private(set) var pending: Request?
  private var remaining = 0
  private var pressing: Int32 = 0
  private var holdFrames = 0

  // Hide the Start menu while using its top/bottom shortcuts for long
  // jumps. A physical key cancels the request and exposes the real menu.
  var display: Page? {
    guard var p = page else { return nil }
    if p.mode == DexShortcuts {
      switch pending {
      case .result, .searchAgain: p.mode = DexResults
      default: break
      }
    }
    return p
  }

  func reset() {
    pending = nil
    state = nil
    page = nil
    pressing = 0
    choices.removeAll()
    rows.removeAll()
  }

  func sample() {
    var s = DexSearchState()
    guard dexSearchRead(&s) else {
      reset()
      return
    }
    state = s
    if !s.ready || s.mode != page?.mode { pressing = 0 }
    if s.mode == DexLeaving {
      pending = nil
      return
    }
    let next = Page(s)
    if next.listing {
      if page?.listing != true || rows.count != next.count || page?.order != next.order
        || page?.national != next.national
      {
        pending = nil
        var raw = [IndexBookRow](repeating: IndexBookRow(), count: next.count)
        guard dexSearchList(&raw, s.count) else {
          reset()
          return
        }
        rows = raw.map {
          IndexBook.Row(
            number: String(format: "%03d", $0.number), species: $0.species,
            caught: $0.caught, name: searchText($0.name))
        }
      }
    } else if !rows.isEmpty {
      rows.removeAll()
    }
    // The overlay can also start directly on a result (resume, GBA toggle,
    // or return from Area). Resolve its Order label in that case too.
    if choices.isEmpty || !next.listing && choices.count != (s.canSwitch ? 6 : 5) {
      choices.removeAll()
      var raw = [DexSearchOption](repeating: DexSearchOption(), count: 18)
      for field in 0..<(s.canSwitch ? 6 : 5) {
        let n = Int(dexSearchOptions(Int32(field), &raw))
        guard n > 0 else {
          reset()
          return
        }
        choices.append(raw.prefix(n).map { searchText($0.label) })
      }
    }
    guard choices.indices.allSatisfy({ choices[$0].indices.contains(next.values[$0]) }) else {
      reset()
      return
    }
    // Only carry a request across the specific transitions it initiated.
    if next.mode != page?.mode {
      switch pending {
      case .tab where next.mode == DexTabs && page?.mode == DexFields: break
      case .field where next.mode == DexFields && page?.mode == DexTabs: break
      case .result where next.mode == DexShortcuts && page?.mode == DexResults: break
      case .result where next.mode == DexResults && page?.mode == DexShortcuts: break
      case .searchAgain where next.mode == DexResults && page?.mode == DexShortcuts: break
      default: pending = nil
      }
    }
    page = next
  }

  func select(_ request: Request) {
    guard let p = page, state?.mode != DexLeaving else { return }
    var request = request
    switch request {
    case .viewer(let i):
      guard p.mode == DexResultEntry, state?.ready == true, (0...3).contains(i) else { return }
    case .tab(let i):
      guard p.form, (0...2).contains(i) else { return }
      if i == 2 { request = .back }
    case .field(let i): guard p.enabled(i) else { return }
    case .option(let i):
      guard p.mode == DexOptions, choices[p.field].indices.contains(i) else { return }
    case .acknowledge: guard p.mode == DexComplete || p.mode == DexEmpty else { return }
    case .result(let i): guard display?.mode == DexResults, rows.indices.contains(i) else { return }
    case .shortcut(let i): guard p.mode == DexShortcuts, (0...4).contains(i) else { return }
    case .searchAgain: guard display?.mode == DexResults else { return }
    case .menu:
      guard p.mode == DexResults else {
        if p.mode == DexShortcuts { pending = nil }
        return
      }
    case .previous: guard p.mode == DexResultEntry, p.cursor > 0 else { return }
    case .next: guard p.mode == DexResultEntry, p.cursor + 1 < p.count else { return }
    case .back:
      guard p.form || p.mode == DexOptions || p.listing else { return }
      if p.mode == DexShortcuts && display?.mode == DexResults {
        select(.shortcut(3))
        return
      }
    }
    pending = request
    remaining = p.listing ? 900 : 180
  }

  func input(_ pad: Pad) -> Pad {
    guard pad.keys == 0, pad.taps == 0, pad.digital == 0, remaining > 0 else {
      pending = nil
      pressing = 0
      return pad
    }
    // A VBlank can land after the task pointer changes but before the
    // next ReadKeys. Keep the *same* button down until sampled, then wait
    // for a real release. Never repeat A into the next window.
    var out = pad
    if pressing != 0 && holdFrames < 6 {
      holdFrames += 1
      out.taps = pressing
      return out
    }
    pressing = 0
    guard let request = pending, let p = page else { return pad }
    remaining -= 1
    guard state?.ready == true else { return pad }
    func tap(_ key: Int32, finish: Bool = true) -> Pad {
      if finish { pending = nil }
      pressing = key
      holdFrames = 1
      out.taps = key
      return out
    }
    func choose(_ current: Int, _ target: Int) -> Pad {
      if current == target { return tap(1) }
      return tap(current < target ? 128 : 64, finish: false)
    }
    switch request {
    case .tab(let i), .viewer(let i):
      if p.mode == DexFields { return tap(2, finish: false) }
      if p.tab != i { return tap(p.tab < i ? 16 : 32, finish: false) }
      return tap(1)
    case .field(let i):
      if p.mode == DexTabs { return tap(1, finish: false) }
      // Both types occupy the same row. Up/Down skip the locked Mode
      // field on their own, and enter the first Type slot from either side.
      if p.field == 2 && i == 3 { return tap(16, finish: false) }
      if p.field == 3 && i == 2 { return tap(32, finish: false) }
      return choose(p.field, i)
    case .option(let i): return choose(p.choice, i)
    case .shortcut(let i): return choose(p.menu, i)
    case .result(let i):
      let delta = i - p.cursor
      let fromEnd = p.count - 1 - i
      let jump = min(i, fromEnd) + 35 <= abs(delta)
      if p.mode == DexShortcuts {
        // A replacement tap may be nearer than either end. In that case
        // dismiss the menu without moving the cursor.
        let shortcut = jump ? (i <= fromEnd ? 1 : 2) : 0
        if p.menu != shortcut { return choose(p.menu, shortcut) }
        return tap(1, finish: false)
      }
      if jump { return tap(8, finish: false) }
      if delta != 0 && (abs(delta) >= 4 || i == 0 || i == p.count - 1) {
        return tap(delta < 0 ? 32 : 16, finish: false)  // page of seven, clipped at each end
      }
      return choose(p.cursor, i)
    case .acknowledge: return tap(1)
    case .back: return tap(2)
    case .searchAgain: return p.mode == DexShortcuts ? tap(2, finish: false) : tap(4)
    case .menu: return tap(8)
    case .previous: return tap(64)
    case .next: return tap(128)
    }
  }
}

// The available size is the scroll viewport inside one safe display pane.
// When space runs out, grow the scroll content instead of shrinking targets.
private enum SearchGrid {
  static func form(_ size: CGSize, compact: Bool, canSwitch: Bool) -> [CGRect] {
    var lines = compact ? [[0, 1], [2, 3], [4]] : [[0], [1], [2, 3], [4]]
    if canSwitch {
      if compact { lines[2].append(5) } else { lines.append([5]) }
    }
    let step = min(86, max(50, floor(size.height / CGFloat(lines.count))))
    let start = max(0, (size.height - step * CGFloat(lines.count)) / 2)
    var frames = [CGRect](repeating: .zero, count: canSwitch ? 6 : 5)
    for (row, line) in lines.enumerated() {
      let width = size.width / CGFloat(line.count)
      for (column, i) in line.enumerated() {
        frames[i] = CGRect(
          x: width * CGFloat(column), y: start + step * CGFloat(row),
          width: width, height: step)
      }
    }
    return frames
  }

  static func picker(_ size: CGSize, count: Int, menu: Bool, field: Int) -> [CGRect] {
    let minimum: CGFloat = field == 4 || field == 5 ? 188 : 130
    let columns = menu ? 1 : max(1, min(count, 3, Int(size.width / minimum)))
    let lines = CGFloat((count + columns - 1) / columns)
    let step = max(46, min(65, floor(size.height / max(1, lines))))
    let width = min(menu ? 302 : 390, size.width / CGFloat(columns))
    let x = (size.width - width * CGFloat(columns)) / 2
    let y = max(0, (size.height - step * lines) / 2)
    return (0..<count).map { i in
      CGRect(
        x: x + width * CGFloat(i % columns), y: y + step * CGFloat(i / columns),
        width: width, height: step)
    }
  }
}

#if canImport(UIKit)
  import UIKit

  extension CGRect {
    fileprivate mutating func take(_ distance: CGFloat, from edge: CGRectEdge) -> CGRect {
      let (slice, remaining) = divided(atDistance: distance, from: edge)
      self = remaining
      return slice
    }
  }

  private let ink = UIColor(red: 0.027, green: 0.052, blue: 0.10, alpha: 1)
  private let pageWhite = UIColor(red: 1, green: 0.977, blue: 0.90, alpha: 1)
  private let gold = UIColor(red: 1, green: 0.81, blue: 0.29, alpha: 1)
  private let foam = UIColor(red: 0.50, green: 0.96, blue: 0.83, alpha: 1)
  private let crimson = UIColor(red: 0.84, green: 0.045, blue: 0.18, alpha: 1)

  private func headline(_ size: CGFloat) -> UIFont {
    UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size) ?? .boldSystemFont(ofSize: size)
  }

  @MainActor private func label(_ font: UIFont, _ color: UIColor = pageWhite) -> UILabel {
    let v = UILabel()
    v.textColor = color
    v.font = font
    v.adjustsFontSizeToFitWidth = true
    v.minimumScaleFactor = 0.6
    return v
  }

  // The tab and field names in BPEE are painted tiles. Option strings,
  // descriptions, search reports and result names come from the reader.
  private let tabs = ["SEARCH", "SHIFT", "CANCEL"]
  private let fields = ["NAME", "COLOR", "TYPE 1", "TYPE 2", "ORDER", "MODE"]

  @MainActor private func swatch(_ name: String) -> UIColor? {
    let rgb: Int
    switch name {
    case "RED": rgb = 0xff453b
    case "BLUE": rgb = 0x52afff
    case "YELLOW": rgb = 0xffdf35
    case "GREEN": rgb = 0x57e76d
    case "BLACK": rgb = 0x08090e
    case "BROWN": rgb = 0x9f5d37
    case "PURPLE": rgb = 0xb28bff
    case "GRAY": rgb = 0x939da8
    case "WHITE": rgb = 0xfffdf9
    case "PINK": rgb = 0xff8cbe
    default: return nil
    }
    return UIColor(
      red: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
      blue: CGFloat(rgb & 255) / 255, alpha: 1)
  }

  // A brush with a cut heel, broken trailing edge and an underpaint line.
  // Keep the full rectangular hit area even where the paint tapers away.
  private final class SearchStroke: UIButton {
    private let symbol = UIImageView()
    private let caption = label(.systemFont(ofSize: 11, weight: .black), foam)
    private let value = label(headline(22))
    private let tip = UIImageView(image: UIImage(systemName: "chevron.right"))
    private let pigment = UIView()
    private var active = false

    override init(frame: CGRect) {
      super.init(frame: frame)
      isOpaque = false
      contentMode = .redraw
      isAccessibilityElement = true
      symbol.contentMode = .scaleAspectFit
      tip.contentMode = .scaleAspectFit
      pigment.layer.cornerRadius = 7
      pigment.layer.borderColor = pageWhite.cgColor
      pigment.layer.borderWidth = 1.5
      for v in [symbol, caption, value, tip, pigment] {
        v.isUserInteractionEnabled = false
        addSubview(v)
      }
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(
      _ title: String, overline: String? = nil, icon: String? = nil,
      selected: Bool, arrow: Bool = false, color: UIColor? = nil
    ) {
      caption.text = overline
      value.text = title
      symbol.image = icon.flatMap {
        UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(weight: .bold))
      }
      symbol.tintColor = selected ? gold : foam
      caption.textColor = selected ? gold : foam
      tip.tintColor = selected ? gold : pageWhite.withAlphaComponent(0.65)
      tip.isHidden = !arrow
      pigment.isHidden = color == nil
      pigment.backgroundColor = color
      accessibilityLabel = overline ?? title
      accessibilityValue = overline == nil ? nil : title
      accessibilityTraits = selected ? [.button, .selected] : .button
      if selected != active {
        active = selected
        setNeedsDisplay()
        if active && !UIAccessibility.isReduceMotionEnabled {
          let sweep = CABasicAnimation(keyPath: "transform.translation.x")
          sweep.fromValue = -7
          sweep.toValue = 0
          sweep.duration = 0.16
          sweep.timingFunction = CAMediaTimingFunction(name: .easeOut)
          layer.add(sweep, forKey: "mark")
        }
      }
      setNeedsLayout()
    }

    override var isHighlighted: Bool {
      didSet { alpha = isHighlighted ? 0.63 : (isEnabled ? 1 : 0.42) }
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let w = bounds.width
      let h = bounds.height
      let mid = bounds.midY - 1
      let paired = caption.text != nil
      let nominal = min(paired ? 26 : 25, h * (paired ? 0.37 : 0.45))
      let measure = ((value.text ?? "") as NSString).size(withAttributes: [.font: headline(nominal)]
      )
      let margin = min(19, w * 0.095)
      let tail = w - margin - (tip.isHidden ? 2 : 15)
      let roomWithoutIcon = tail - margin - (pigment.isHidden ? 0 : 20)
      // Keep long listing names readable in the two-column tabletop form.
      let showIcon = symbol.image != nil && roomWithoutIcon >= measure.width * 0.79 + 30
      let iconSize: CGFloat = showIcon ? min(22, h * 0.38) : 0
      symbol.frame = CGRect(x: margin, y: mid - iconSize / 2, width: iconSize, height: iconSize)
      let x = margin + (iconSize == 0 ? 0 : iconSize + 8)
      tip.frame = CGRect(x: w - margin - 12, y: mid - 7, width: 11, height: 14)
      pigment.frame = CGRect(x: tail - 16, y: mid - 7, width: 14, height: 14)
      let room = max(1, tail - x - (pigment.isHidden ? 0 : 20))
      let size = nominal * min(1, room / max(1, measure.width))
      caption.frame = CGRect(x: x + 1, y: mid - size / 2 - 8, width: room, height: 13)
      value.font = headline(size)
      value.textAlignment = !paired && iconSize == 0 ? .center : .left
      value.frame = CGRect(
        x: x, y: mid - size * 0.65 + (paired ? 6 : 0),
        width: room, height: size * 1.3)
    }

    override func draw(_ rect: CGRect) {
      let w = bounds.width
      let h = bounds.height
      guard w > 36, h > 20, let c = UIGraphicsGetCurrentContext() else { return }
      let path = UIBezierPath()
      path.move(to: CGPoint(x: 10, y: 5))
      path.addQuadCurve(to: CGPoint(x: w - 1, y: 1), controlPoint: CGPoint(x: w * 0.44, y: 1))
      path.addLine(to: CGPoint(x: w - 8, y: h * 0.42))
      path.addLine(to: CGPoint(x: w - 4, y: h * 0.36))
      path.addLine(to: CGPoint(x: w - 11, y: h - 5))
      path.addQuadCurve(to: CGPoint(x: 1, y: h - 2), controlPoint: CGPoint(x: w * 0.43, y: h - 6))
      path.addLine(to: CGPoint(x: 7, y: h * 0.60))
      path.addLine(to: CGPoint(x: 3, y: h * 0.65))
      path.close()
      let head =
        active
        ? UIColor(red: 1, green: 0.27, blue: 0.19, alpha: 1)
        : UIColor(red: 0.072, green: 0.225, blue: 0.27, alpha: 1)
      let end = active ? crimson : ink
      c.saveGState()
      path.addClip()
      if let wash = CGGradient(
        colorsSpace: nil, colors: [head.cgColor, end.cgColor] as CFArray,
        locations: nil)
      {
        c.drawLinearGradient(
          wash, start: .zero, end: CGPoint(x: w * 0.64, y: h),
          options: .drawsAfterEndLocation)
      }
      c.restoreGState()
      for j in 0..<3 {
        let strand = UIBezierPath()
        let i = CGFloat(j)
        strand.move(to: CGPoint(x: 3 + i * 9, y: h - 1 - i))
        strand.addQuadCurve(
          to: CGPoint(x: w * (active ? 0.97 : 0.66) - i * 8, y: h - 4 - i),
          controlPoint: CGPoint(x: w * 0.31, y: h - 4))
        strand.addLine(to: CGPoint(x: w * 0.24, y: h - 5))
        strand.close()
        (active ? (j == 0 ? gold : end) : foam.withAlphaComponent(0.14)).setFill()
        strand.fill()
      }
    }
  }

  // The same graduated lens carries the sweep, the returned count and the
  // focused portrait. Motion never determines the end of a search.
  private final class SearchLens: UIView {
    let face = UIImageView(), total = label(headline(53))
    let glyph = UIImageView()
    private let sweep = CAShapeLayer()

    override init(frame: CGRect) {
      super.init(frame: frame)
      isOpaque = false
      contentMode = .redraw
      isUserInteractionEnabled = false
      face.contentMode = .scaleAspectFit
      face.layer.shadowOpacity = 0.50
      face.layer.shadowRadius = 4
      face.layer.shadowOffset = CGSize(width: 1, height: 5)
      glyph.contentMode = .scaleAspectFit
      glyph.tintColor = gold
      total.textAlignment = .center
      sweep.fillColor = nil
      sweep.strokeColor = gold.cgColor
      sweep.lineCap = .round
      layer.addSublayer(sweep)
      for v in [face, glyph, total] { addSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ portrait: UIImage?, report: DexSearch.Page? = nil, locating: Bool = false) {
      let scanning = locating || report?.mode == DexSearching
      glyph.image = scanning ? UIImage(systemName: "magnifyingglass") : nil
      total.text = report.flatMap { scanning ? nil : String($0.count) }
      sweep.isHidden = !scanning
      if scanning && !UIAccessibility.isReduceMotionEnabled {
        if sweep.animation(forKey: "sweep") == nil {
          let rotation = CABasicAnimation(keyPath: "transform.rotation")
          rotation.fromValue = 0
          rotation.toValue = 2 * Double.pi
          rotation.duration = 0.78
          rotation.repeatCount = .infinity
          sweep.add(rotation, forKey: "sweep")
        }
      } else {
        sweep.removeAnimation(forKey: "sweep")
      }
      guard face.image !== portrait else { return }
      face.image = portrait
      face.layer.magnificationFilter = portrait?.size.width == 64 ? .nearest : .linear
      if portrait != nil && !UIAccessibility.isReduceMotionEnabled {
        let land = CAKeyframeAnimation(keyPath: "transform.scale")
        land.values = [0.82, 1.045, 1]
        land.keyTimes = [0, 0.72, 1]
        land.duration = 0.26
        face.layer.add(land, forKey: "land")
      }
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let d = min(bounds.width, bounds.height)
      face.frame = bounds
      glyph.frame = bounds.insetBy(dx: d * 0.32, dy: d * 0.32)
      total.font = headline(min(88, d * 0.48))
      total.frame = bounds.insetBy(dx: d * 0.19, dy: 0)
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      sweep.bounds = bounds
      sweep.position = CGPoint(x: bounds.midX, y: bounds.midY)
      sweep.lineWidth = d * 0.033
      sweep.path =
        UIBezierPath(
          arcCenter: sweep.position, radius: d * 0.438,
          startAngle: 0, endAngle: 1.12, clockwise: true
        ).cgPath
      CATransaction.commit()
    }

    override func draw(_ rect: CGRect) {
      let r = min(bounds.width, bounds.height) * 0.44
      guard r > 0, let c = UIGraphicsGetCurrentContext() else { return }
      c.translateBy(x: bounds.midX, y: bounds.midY)
      if let glow = CGGradient(
        colorsSpace: nil,
        colors: [
          foam.withAlphaComponent(0.53).cgColor, foam.withAlphaComponent(0).cgColor,
        ] as CFArray, locations: nil)
      {
        c.drawRadialGradient(
          glow, startCenter: .zero, startRadius: 0,
          endCenter: .zero, endRadius: r * 1.13, options: [])
      }
      c.rotate(by: -0.21)
      for a in [CGFloat.zero, CGFloat.pi] {
        let arc = UIBezierPath(
          arcCenter: .zero, radius: r * 0.78, startAngle: a + 0.1,
          endAngle: a + .pi - 0.1, clockwise: true)
        foam.withAlphaComponent(0.15).setStroke()
        arc.lineWidth = r * 0.23
        arc.stroke()
      }
      for i in 0..<48 {
        let major = i % 6 == 0
        c.setFillColor((major ? gold : foam.withAlphaComponent(0.55)).cgColor)
        c.fill(CGRect(x: -0.8, y: r * 0.96, width: 1.6, height: r * (major ? 0.13 : 0.05)))
        c.rotate(by: .pi / 24)
      }
    }
  }

  private final class SearchMatchCell: UITableViewCell {
    let strip = SearchStroke()
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
      super.init(style: style, reuseIdentifier: reuseIdentifier)
      selectionStyle = .none
      backgroundColor = .clear
      isAccessibilityElement = true
      strip.isAccessibilityElement = false
      strip.isUserInteractionEnabled = false
      contentView.addSubview(strip)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
      super.setHighlighted(highlighted, animated: animated)
      strip.isHighlighted = highlighted
    }
    override func layoutSubviews() {
      super.layoutSubviews()
      strip.frame = contentView.bounds
    }
  }

  private final class SearchScroll: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool {
      view is UIControl || super.touchesShouldCancel(in: view)
    }
  }

  final class DexSearchHUD: UIView, UITableViewDataSource, UITableViewDelegate {
    private let viewerTabs = DexViewerTabs()
    private weak var model: DexSearch?
    private var page: DexSearch.Page?
    private var pending: DexSearch.Request?
    private var space = CGRect.zero
    private let feedback = UIImpactFeedbackGenerator(style: .light)
    private let gradient = CAGradientLayer()
    private let headings = (0..<3).map { _ in SearchStroke() }
    private let title = label(headline(25)),
      subhead = label(.systemFont(ofSize: 11, weight: .black), gold)
    private let back = UIButton(type: .system), right = UIButton(type: .system),
      left = UIButton(type: .system)
    private let advice = label(.systemFont(ofSize: 15, weight: .semibold))
    private let confirm = StartRow()
    private let body = SearchScroll()
    private let filters = (0..<6).map { _ in SearchStroke() }
    private let options = (0..<18).map { _ in SearchStroke() }
    private let commands = (0..<5).map { _ in StartRow() }
    private let list = UITableView(frame: .zero, style: .plain)
    private let lens = SearchLens()
    private let open = UIButton(type: .system)
    private let name = label(headline(25)),
      line = label(.systemFont(ofSize: 13, weight: .heavy), foam)
    private let stats = label(.monospacedDigitSystemFont(ofSize: 16, weight: .heavy), gold)
    private let note = label(.systemFont(ofSize: 16, weight: .medium))
    private let track = UIImageView()
    private let portraits = NSCache<NSNumber, UIImage>()
    private var needsPortrait = false
    private var revealCursor = false

    override init(frame: CGRect) {
      super.init(frame: frame)
      isHidden = true
      clipsToBounds = true
      backgroundColor = ink
      gradient.colors = [
        UIColor(red: 0.05, green: 0.29, blue: 0.32, alpha: 1).cgColor,
        ink.cgColor, UIColor(red: 0.06, green: 0.10, blue: 0.16, alpha: 1).cgColor,
      ]
      gradient.locations = [0, 0.73, 1]
      gradient.startPoint = .zero
      gradient.endPoint = CGPoint(x: 0.60, y: 1)
      layer.addSublayer(gradient)
      viewerTabs.choose = { [weak self] in self?.model?.select(.viewer($0)) }
      for v in [viewerTabs, body, list, title, subhead, back, left, right, confirm, advice]
        as [UIView]
      {
        addSubview(v)
      }
      for (i, button) in headings.enumerated() {
        addSubview(button)
        bind(button, i == 2 ? .back : .tab(i), tabs[i])
      }
      for (i, button) in filters.enumerated() {
        body.addSubview(button)
        bind(button, .field(i), fields[i])
      }
      for (i, button) in options.enumerated() {
        body.addSubview(button)
        bind(button, .option(i), "Option \(i)")
      }
      for (i, button) in commands.enumerated() {
        body.addSubview(button)
        bind(button, .shortcut(i), "Shortcut \(i)")
      }
      for v in [lens, name, line, stats, track, note, open] as [UIView] { body.addSubview(v) }
      for view in [body, list] as [UIScrollView] {
        view.contentInsetAdjustmentBehavior = .never
        view.indicatorStyle = .white
        view.delaysContentTouches = false
      }
      portraits.countLimit = 22
      list.backgroundColor = .clear
      list.separatorStyle = .none
      list.estimatedRowHeight = 0
      list.accessibilityIdentifier = "Dex Search results"
      list.register(SearchMatchCell.self, forCellReuseIdentifier: "result")
      list.dataSource = self
      list.delegate = self
      title.accessibilityTraits = .header
      advice.numberOfLines = 0
      note.numberOfLines = 0
      note.adjustsFontSizeToFitWidth = false
      open.setTitle("View entry  ›", for: .normal)
      open.setTitleColor(foam, for: .normal)
      open.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
      open.titleLabel?.adjustsFontSizeToFitWidth = true
      open.contentVerticalAlignment = .bottom
      open.addAction(
        UIAction { [weak self] _ in
          guard let self, let p = self.page else { return }
          self.request(.result(p.cursor))
        }, for: .touchUpInside)
      bind(back, .back, "Back")
      confirm.addAction(
        UIAction { [weak self] _ in
          guard let self, let p = self.page else { return }
          self.request(p.form ? .field(6) : .acknowledge)
        }, for: .touchUpInside)
      left.addAction(
        UIAction { [weak self] _ in
          guard let self else { return }
          self.request(self.page?.mode == DexResults ? .searchAgain : .previous)
        }, for: .touchUpInside)
      right.addAction(
        UIAction { [weak self] _ in
          guard let self else { return }
          self.request(self.page?.mode == DexResults ? .menu : .next)
        }, for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func bind(_ button: UIButton, _ action: DexSearch.Request, _ id: String) {
      button.accessibilityIdentifier = "Dex Search " + id
      button.addAction(UIAction { [weak self] _ in self?.request(action) }, for: .touchUpInside)
    }

    private func request(_ action: DexSearch.Request) {
      guard let model, page == model.display else { return }
      model.select(action)
      if model.pending == action { feedback.impactOccurred(intensity: 0.46) }
    }

    override func accessibilityPerformEscape() -> Bool {
      guard let p = page, p.form || p.mode == DexOptions || p.listing else { return false }
      request(.back)
      return true
    }

    func arrange(_ layout: Layout, available: CGRect) {
      frame = layout.mode == .field ? available : layout.screen
      space = available.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: 7, dy: 4)
      if space.width > 680 { space = space.insetBy(dx: (space.width - 680) / 2, dy: 0) }
      revealCursor = true
      setNeedsLayout()
    }

    private func key(_ button: UIButton, _ symbol: String, _ text: String) {
      button.setImage(
        UIImage(
          systemName: symbol,
          withConfiguration:
            UIImage.SymbolConfiguration(pointSize: 19, weight: .black)), for: .normal)
      button.accessibilityLabel = text
      button.accessibilityIdentifier = "Dex Search " + text
      button.tintColor = pageWhite
    }

    private func navigation(_ p: DexSearch.Page) {
      let m = p.mode
      let header = m == DexOptions || p.listing
      for v in headings { v.isHidden = !p.form }
      for v in [back, title, subhead] as [UIView] { v.isHidden = !header }
      right.isHidden = m != DexResults && m != DexResultEntry
      left.isHidden = right.isHidden
      left.isEnabled = m != DexResultEntry || p.cursor > 0
      right.isEnabled = m != DexResultEntry || p.cursor + 1 < p.count
      if p.form {
        for (i, v) in headings.enumerated() {
          v.set(
            tabs[i], icon: ["magnifyingglass", "arrow.up.arrow.down", "xmark"][i],
            selected: p.tab == i)
        }
      } else if header {
        let region = p.national ? "NATIONAL" : "HOENN"
        let count = "\(p.count) " + (p.count == 1 ? "MATCH" : "MATCHES")
        switch m {
        case DexOptions:
          key(back, "chevron.left", "Cancel selection")
          subhead.text = tabs[p.tab] + "   /   " + fields[p.field]
          title.text = model?.choices[p.field][p.choice]
        case DexShortcuts:
          key(back, "chevron.left", "Back to list")
          subhead.text = count
          title.text = "MENU"
        case DexResults:
          key(back, "chevron.left", "Back to Pokédex")
          key(left, "magnifyingglass", "Search again")
          key(right, "line.3.horizontal", "Results menu")
          let order = model?.choices.indices.contains(4) == true ? model?.choices[4][p.order] : nil
          subhead.text = region + (order.map { "   /   " + $0 } ?? "")
          title.text = count
        default:
          key(back, "chevron.left", "Back to results")
          key(left, "chevron.up", "Previous Pokémon")
          key(right, "chevron.down", "Next Pokémon")
          subhead.text = region + "   /   \(p.cursor + 1) OF \(p.count)"
          title.text = "№ " + (model?.rows[p.cursor].number ?? "")
        }
      }
    }

    private func setControls(_ p: DexSearch.Page, _ model: DexSearch) {
      for (i, v) in filters.enumerated() {
        v.isHidden = !p.form || (i == 5 && !p.canSwitch)
        guard !v.isHidden else { continue }
        v.isEnabled = p.enabled(i)
        v.alpha = v.isEnabled ? 1 : 0.42
        let text = model.choices[i][p.values[i]]
        let icons = [
          "textformat.abc", "paintpalette.fill", "bolt.fill", "bolt.fill",
          "arrow.up.arrow.down", "book.closed.fill",
        ]
        v.set(
          text, overline: fields[i], icon: icons[i], selected: p.mode == DexFields && p.field == i,
          arrow: true, color: i == 1 ? swatch(text) : nil)
      }
      for (i, v) in options.enumerated() {
        v.isHidden = p.mode != DexOptions || !model.choices[p.field].indices.contains(i)
        guard !v.isHidden else { continue }
        let text = model.choices[p.field][i]
        v.set(text, selected: i == p.choice, color: p.field == 1 ? swatch(text) : nil)
        v.accessibilityIdentifier = "Dex Search option " + text
        v.accessibilityValue = "\(i + 1) of \(model.choices[p.field].count)"
      }
      for (i, v) in commands.enumerated() {
        v.isHidden = p.mode != DexShortcuts
        guard !v.isHidden else { continue }
        let labels = [
          "Back to list", "List top", "List bottom", "Back to Pokédex", "Close Pokédex",
        ]
        let symbols = [
          "arrow.uturn.backward", "arrow.up.to.line", "arrow.down.to.line",
          "book.closed", "xmark",
        ]
        v.configure(title: labels[i], symbol: symbols[i], selected: i == p.menu)
        v.accessibilityIdentifier = "Dex Search " + labels[i]
      }
      advice.isHidden = p.listing
      advice.text = p.help
      advice.accessibilityLabel = p.help
      confirm.isHidden = !(p.form || p.mode == DexComplete || p.mode == DexEmpty)
      if !confirm.isHidden {
        let command = p.form ? "OK" : p.mode == DexEmpty ? "Try again" : "View results"
        confirm.configure(
          title: command,
          symbol: p.mode == DexEmpty
            ? "arrow.counterclockwise" : p.tab == 1 ? "checkmark" : "magnifyingglass",
          selected: !p.form || p.mode == DexFields && p.field == 6)
        confirm.accessibilityIdentifier = "Dex Search " + command
        confirm.accessibilityHint =
          p.form ? (p.tab == 1 ? "Apply listing order" : "Run search") : nil
        confirm.isEnabled = !p.form || p.enabled(6)
        confirm.alpha = confirm.isEnabled ? 1 : 0.42
      }
    }

    private func portrait(_ p: DexSearch.Page, _ row: IndexBook.Row) -> UIImage? {
      let id = NSNumber(value: row.species)
      if let image = portraits.object(forKey: id) { return image }
      for path in ["dex/\(row.species)/face.png", "rescue/face\(row.species).png"] {
        if let image = UIImage(contentsOfFile: content.appendingPathComponent(path).path) {
          portraits.setObject(image, forKey: id)
          return image
        }
      }
      var pixels = [UInt32](repeating: 0, count: 4096)
      guard dexSearchPortrait(Int32(p.cursor), row.species, &pixels),
        let provider = CGDataProvider(data: pixels.withUnsafeBytes { Data($0) } as CFData),
        let frame = CGImage(
          width: 64, height: 64, bitsPerComponent: 8, bitsPerPixel: 32,
          bytesPerRow: 256, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
          provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
      else { return nil }
      let image = UIImage(cgImage: frame)
      portraits.setObject(image, forKey: id)
      return image
    }

    private func footprint(_ entry: IndexBookEntry) -> UIImage? {
      let bits = withUnsafeBytes(of: entry.footprint) { Array($0) }
      guard bits.contains(where: { $0 != 0 }) else { return nil }
      return UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { image in
        image.cgContext.setFillColor(pageWhite.cgColor)
        for y in 0..<16 {
          for x in 0..<16 {
            let tile = 2 * (y / 8) + x / 8
            if bits[tile * 8 + y % 8] & (1 << (x % 8)) != 0 {
              image.cgContext.fill(CGRect(x: 2 * x, y: 2 * y, width: 2, height: 2))
            }
          }
        }
      }
    }

    private func showFocus(_ p: DexSearch.Page, _ model: DexSearch) -> Bool {
      let detail = p.mode == DexResultEntry
      let report = p.mode == DexEmpty || p.mode == DexComplete || p.mode == DexSearching
      list.isHidden = p.mode != DexResults
      open.isHidden = list.isHidden
      name.isHidden = list.isHidden && !detail
      line.isHidden = name.isHidden
      lens.isHidden = name.isHidden && !report
      for v in [track, stats, note] as [UIView] { v.isHidden = !detail }
      needsPortrait = false
      if report {
        lens.show(nil, report: p)
        lens.isAccessibilityElement = p.mode != DexSearching
        lens.accessibilityLabel = "\(p.count) " + (p.count == 1 ? "match" : "matches")
        return true
      }
      lens.isAccessibilityElement = false
      guard !name.isHidden else { return true }
      let locating = highlight != p.cursor
      let row = model.rows[highlight]
      let face = locating ? nil : portrait(p, row)
      needsPortrait = !locating && face == nil && model.state?.ready == false
      lens.show(face, locating: locating || needsPortrait)
      name.text = row.name
      name.textAlignment = detail ? .left : .center
      line.textAlignment = name.textAlignment
      name.isAccessibilityElement = detail
      line.isAccessibilityElement = detail
      line.textColor = row.caught ? gold : foam
      if detail {
        var info = IndexBookEntry()
        guard dexSearchEntry(Int32(p.cursor), row.species, &info) else { return false }
        track.image = footprint(info)
        line.text = row.caught ? searchText(info.category) + " POKÉMON" : "SEEN"
        stats.text =
          row.caught
          ? String(
            format: "%d′%02d″   %d.%d lbs", info.inches / 12, info.inches % 12,
            info.tenthsLb / 10, info.tenthsLb % 10)
          : "??′??″   ????.? lbs"
        stats.accessibilityLabel =
          row.caught
          ? "\(info.inches) inches, \(info.tenthsLb / 10).\(info.tenthsLb % 10) pounds"
          : "Height and weight unknown"
        note.text =
          row.caught
          ? searchText(info.text).replacingOccurrences(of: "- ", with: "-")
          : "Catch this Pokémon to record its classification, height, weight and Pokédex entry."
      } else {
        line.text = "№ " + row.number + (row.caught ? "   CAUGHT" : "   SEEN")
        open.isEnabled = !locating
        open.setTitle(open.isEnabled ? "View entry  ›" : "Locating…", for: .normal)
        open.accessibilityLabel = "View entry for " + row.name
      }
      return true
    }

    private var matches = [IndexBook.Row]()
    private var highlight: Int {
      if case .result(let i) = pending { return i }
      return page?.cursor ?? -1
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
      matches.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
      let cell =
        tableView.dequeueReusableCell(withIdentifier: "result", for: path) as! SearchMatchCell
      configure(cell, path.row)
      return cell
    }

    private func configure(_ cell: SearchMatchCell, _ i: Int) {
      guard matches.indices.contains(i) else { return }
      let row = matches[i]
      let focused = highlight == i
      cell.strip.set(
        row.name, overline: "№ " + row.number,
        icon: row.caught ? "checkmark.seal.fill" : "eye.fill", selected: focused)
      cell.accessibilityTraits = focused ? [.selected, .button] : .button
      cell.accessibilityLabel = row.number + " " + row.name + (row.caught ? ", caught" : ", seen")
      cell.accessibilityIdentifier = "Dex Search result " + row.number
    }

    func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
      tableView.deselectRow(at: path, animated: false)
      request(.result(path.row))
    }

    func update(_ model: DexSearch?) {
      self.model = model
      guard let model, let p = model.display else {
        if !isHidden {
          isHidden = true
          page = nil
          pending = nil
          matches.removeAll()
          list.reloadData()
          lens.show(nil)
          portraits.removeAllObjects()
        }
        return
      }
      viewerTabs.show(
        p.mode == DexResultEntry ? p.tab : nil, ready: model.state?.ready == true,
        caught: model.rows.indices.contains(p.cursor) && model.rows[p.cursor].caught)
      isUserInteractionEnabled = model.state?.mode != DexLeaving
      guard page != p || pending != model.pending || needsPortrait && model.state?.ready == true
      else { return }
      let old = page
      let changed = old?.mode != p.mode
      let fresh = changed && !(old?.form == true && p.form)
      let moved =
        page?.cursor != p.cursor || page?.field != p.field || page?.menu != p.menu
        || (p.mode == DexOptions && page?.values != p.values)
      page = p
      pending = model.pending
      isHidden = false
      if old?.listing != p.listing || matches.count != model.rows.count || old?.order != p.order
        || old?.national != p.national
      {
        matches = model.rows
        list.reloadData()
        list.setContentOffset(.zero, animated: false)
      }
      if fresh || p.mode == DexResultEntry && moved {
        body.setContentOffset(.zero, animated: false)
      }
      navigation(p)
      setControls(p, model)
      guard showFocus(p, model) else {
        update(nil)
        return
      }
      if p.mode == DexResults {
        for case let cell as SearchMatchCell in list.visibleCells {
          if let i = list.indexPath(for: cell)?.row { configure(cell, i) }
        }
      }
      revealCursor = revealCursor || changed || moved || pending != nil
      setNeedsLayout()
      if fresh {
        layoutIfNeeded()
        if p.mode == DexShortcuts {
          for (i, v) in commands.enumerated() { v.paint(after: 0.018 * Double(i)) }
        } else if !UIAccessibility.isReduceMotionEnabled {
          let fade = CATransition()
          fade.type = .fade
          fade.duration = 0.17
          layer.add(fade, forKey: "turn")
          if !confirm.isHidden { confirm.paint(after: 0.045) }
        }
        if UIAccessibility.isVoiceOverRunning {
          let focus: UIView? = p.form ? headings[p.tab] : title.isHidden ? advice : title
          UIAccessibility.post(notification: .layoutChanged, argument: focus)
        }
      }
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      gradient.frame = bounds
      CATransaction.commit()
      guard let p = page, !space.isEmpty else { return }
      let w = space.width
      let h = space.height
      let compact = h < 350
      let bar = min(62, max(46, floor(h * 0.13)))
      var area = space
      if p.form || p.listing || p.mode == DexOptions {
        let top = area.take(bar, from: .minYEdge)
        for (i, button) in headings.enumerated() {
          button.frame = CGRect(
            x: top.minX + CGFloat(i) * w / 3, y: top.minY,
            width: w / 3, height: bar)
        }
        back.frame = CGRect(x: top.minX, y: top.minY, width: 44, height: bar)
        right.frame = CGRect(x: top.maxX - 46, y: top.minY, width: 46, height: bar)
        left.frame = right.frame.offsetBy(dx: -46, dy: 0)
        let room = w - 50 - (left.isHidden ? 0 : 92)
        subhead.frame = CGRect(x: top.minX + 46, y: top.midY - 19, width: room, height: 14)
        title.frame = CGRect(x: top.minX + 45, y: top.midY - 7, width: room, height: 29)
      }
      if p.mode == DexResultEntry { viewerTabs.frame = area.take(42, from: .minYEdge) }
      if !advice.isHidden {
        let report = !p.form && p.mode != DexOptions
        let side = p.form && compact && w >= 290
        let button = min(60, max(46, bar))
        let width = side ? min(138, floor(w * 0.38)) : min(w, report ? 260 : 212)
        if !confirm.isHidden && !side {
          let foot = area.take(button, from: .maxYEdge)
          confirm.frame = CGRect(
            x: foot.midX - width / 2, y: foot.minY, width: width, height: button)
        }
        let infoWidth = w - (side ? width + 10 : 12)
        advice.font =
          report
          ? headline(min(27, w * 0.066))
          : .systemFont(ofSize: compact ? 13 : 15, weight: .semibold)
        advice.textAlignment = side ? .left : .center
        advice.textColor = report ? pageWhite : foam
        let measure = advice.sizeThatFits(
          CGSize(width: infoWidth, height: .greatestFiniteMagnitude))
        let height = max(side ? button : compact ? 39 : 48, ceil(measure.height) + 6)
        let band = area.take(height, from: .maxYEdge)
        advice.frame = CGRect(x: band.minX + 6, y: band.minY, width: infoWidth, height: band.height)
        if side {
          confirm.frame = CGRect(
            x: band.maxX - width, y: band.minY, width: width, height: band.height)
        }
      }
      var focus: UIView?
      if p.mode == DexResults {
        let preview = area.take(floor(w * 0.38), from: .minXEdge)
        list.frame = area
        let rowHeight = max(52, min(67, floor(area.height / 6)))
        if list.rowHeight != rowHeight { list.rowHeight = rowHeight }
        if revealCursor && !list.isDragging && !list.isDecelerating
          && matches.indices.contains(highlight)
        {
          let path = IndexPath(row: highlight, section: 0)
          if !list.bounds.contains(list.rectForRow(at: path)) {
            list.scrollToRow(at: path, at: .middle, animated: false)
          }
        }
        area = preview
      }
      body.frame = area
      let size = body.bounds.size
      var height = size.height
      if p.form {
        let short = h < (p.canSwitch ? 385 : 310) && size.width >= 280
        let frames = SearchGrid.form(size, compact: short, canSwitch: p.canSwitch)
        for (v, box) in zip(filters, frames) {
          v.frame = box
          height = max(height, box.maxY)
        }
        if p.mode == DexFields && p.field < 6 { focus = filters[p.field] }
      } else if p.mode == DexOptions || p.mode == DexShortcuts {
        let menu = p.mode == DexShortcuts
        let buttons: [UIButton] = menu ? commands : options.filter { !$0.isHidden }
        let frames = SearchGrid.picker(size, count: buttons.count, menu: menu, field: p.field)
        for (v, box) in zip(buttons, frames) {
          v.frame = box
          height = max(height, box.maxY)
        }
        if case .option(let i) = pending, !menu {
          focus = options[i]
        } else {
          focus = menu ? commands[p.menu] : options[p.choice]
        }
      } else if p.mode == DexResults {
        let d = min(258, size.width, max(58, height - 88))
        let y = max(0, (height - d - 84) / 2)
        line.frame = CGRect(x: 3, y: y, width: size.width - 6, height: 20)
        lens.frame = CGRect(x: (size.width - d) / 2, y: y + 22, width: d, height: d)
        name.frame = CGRect(x: 3, y: lens.frame.maxY, width: size.width - 6, height: 31)
        open.frame = CGRect(x: 0, y: y, width: size.width, height: d + 78)
        height = max(height, open.frame.maxY + 5)
      } else if p.mode == DexResultEntry {
        let d = min(size.width * 0.39, 245, max(115, height * 0.55))
        let x = d + 9
        let right = size.width - x - 8
        note.font = .systemFont(ofSize: compact ? 15 : 17, weight: .medium)
        let textHeight = ceil(
          note.sizeThatFits(
            CGSize(width: size.width - 34, height: .greatestFiniteMagnitude)
          ).height)
        let top = max(118, d)
        let y = max(0, (height - top - textHeight - 24) / 2)
        let mid = y + top / 2
        lens.frame = CGRect(x: 0, y: mid - d / 2, width: d, height: d)
        name.frame = CGRect(
          x: x, y: mid - 47, width: right - (track.image == nil ? 0 : 33), height: 32)
        track.frame = CGRect(x: size.width - 38, y: mid - 47, width: 29, height: 29)
        line.frame = CGRect(x: x, y: mid - 13, width: right, height: 19)
        stats.frame = CGRect(x: x, y: mid + 15, width: right, height: 24)
        note.frame = CGRect(x: 17, y: y + top + 9, width: size.width - 34, height: textHeight)
        height = max(height, note.frame.maxY + 12)
      } else {
        let d = min(270, size.width * 0.77, height * 0.92)
        lens.frame = CGRect(x: (size.width - d) / 2, y: (height - d) / 2, width: d, height: d)
      }
      body.contentSize = CGSize(width: size.width, height: height)
      if revealCursor, let focus, !body.isDragging, !body.isDecelerating {
        body.scrollRectToVisible(focus.frame, animated: false)
      }
      revealCursor = false
    }
  }
#endif
