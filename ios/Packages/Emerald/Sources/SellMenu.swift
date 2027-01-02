import CoreGraphics
import Foundation

struct SellLine: Equatable {
  let id, owned, price: Int
  let name, detail: String

  func matches(_ item: SellItem) -> Bool {
    id == item.id && owned == item.owned && price == item.price
  }
}

struct SellPage: Equatable {
  let mode: SellMode
  let money, pocket, cursor, choice, quantity, total: Int
  let message: String
  let rows: [SellLine]
  let selected: SellLine
  let portrait: Data?
  let waiting: Bool
  var ready: Bool
  var talking: Bool { mode == SellPrinting || mode == SellReceipt }
}

final class SellMenu {
  enum Request {
    case pocket(Int)
    case row(Int)
    case adjust(Int)
    case review
    case answer(Int)
    case back
  }

  private(set) var page: SellPage?
  private(set) var pockets = [String]()
  private(set) var title = ""
  private(set) var answers = [String]()
  private(set) var icons = [Int: Data]()
  private var items = [SellItem](repeating: SellItem(), count: Int(SellCapacity))
  private var buffer = [CChar](repeating: 0, count: 256)
  private var target: Request?
  private var remaining = 0
  private var held = false, tapped = false, release = false
  private var neutral = false
  private var backpack: Data?

  private func readLabels() -> Bool {
    if !pockets.isEmpty { return true }
    guard sellLabelsRead(&buffer) else { return false }
    let labels = buffer.withUnsafeBufferPointer { bytes in
      (0..<8).map { String(cString: bytes.baseAddress! + 32 * $0) }
    }
    pockets = Array(labels.prefix(5))
    title = labels[5]
    answers = Array(labels.suffix(2))
    return true
  }

  private func line(_ item: SellItem, index: Int) -> SellLine? {
    var name = [CChar](repeating: 0, count: 72)
    guard sellItemRead(Int32(index), item.id, &name, &buffer) else { return nil }
    let row = SellLine(
      id: Int(item.id), owned: Int(item.owned), price: Int(item.price),
      name: String(cString: name), detail: String(cString: buffer))
    if item.id != 0 && icons[row.id] == nil {
      // Reuse the existing ROM icon unpacker. Never substitute its shop
      // product name for the live Bag label (e.g. the move on a TM).
      var pixels = [UInt32](repeating: 0, count: 576)
      if marketProductRead(item.id, &name, &buffer, &pixels) {
        icons[row.id] = pixels.withUnsafeBytes { Data($0) }
      }
    }
    return row
  }

  private func sprite(backpack: Bool) -> Data? {
    var pixels = [UInt32](repeating: 0, count: 4096)
    guard sellPortraitRead(backpack, &pixels) else { return nil }
    if backpack { return pixels.withUnsafeBytes { Data($0) } }
    // Item tiles occupy the top left 24×24 of a 32×32 OBJ.
    var data = Data()
    pixels.withUnsafeBytes { bytes in
      for y in 0..<24 { data.append(contentsOf: bytes[(128 * y)..<(128 * y + 96)]) }
    }
    return data
  }

  func sample() {
    var state = SellState()
    guard sellMenuRead(&state, &items, &buffer) else {
      reset()
      return
    }
    neutral = state.neutral
    if state.mode == SellChanging || state.mode == SellLeaving {
      page?.ready = false
      if case .pocket = target, state.mode == SellChanging { return }
      cancel()
      return
    }
    let message = String(cString: buffer)
    guard readLabels() else {
      reset()
      return
    }
    let pocket = Int(state.pocket)
    let cursor = Int(state.cursor)
    if state.mode != page?.mode || state.waiting != page?.waiting {
      if held { release = true }
      cancel()
    }
    var rows: [SellLine] = []
    let selected: SellLine
    if state.mode == SellBrowse {
      let count = Int(state.count)
      if let page, page.pocket == pocket, page.rows.count == count,
        page.rows.indices.allSatisfy({ page.rows[$0].matches(items[$0]) })
      {
        rows = page.rows
      } else {
        if case .row = target { cancel() }
        for i in 0..<count {
          guard let row = line(items[i], index: i) else {
            reset()
            return
          }
          rows.append(row)
        }
      }
      selected = rows[cursor]
      if backpack == nil || page?.pocket != pocket || (state.ready && page?.ready != true) {
        backpack = sprite(backpack: true)
      }
      // A few descriptions use glyphs the shop icon reader doesn't handle.
      // Wait for Emerald to position the replacement OBJ before caching it.
      if selected.id != 0 && icons[selected.id] == nil && state.ready && neutral {
        icons[selected.id] = sprite(backpack: false)
      }
    } else if let page, page.mode != SellBrowse, page.selected.matches(state.item) {
      selected = page.selected
    } else {
      guard let row = line(state.item, index: -1) else {
        reset()
        return
      }
      selected = row
    }
    page = SellPage(
      mode: state.mode, money: Int(state.money), pocket: pocket, cursor: cursor,
      choice: Int(state.choice), quantity: Int(state.quantity), total: Int(state.total),
      message: message, rows: rows, selected: selected,
      portrait: selected.id == 0 ? backpack : icons[selected.id], waiting: state.waiting,
      ready: state.ready)
  }

  private func cancel() {
    target = nil
    held = false
    tapped = false
  }

  func reset() {
    cancel()
    release = false
    backpack = nil
    page = nil
  }

  func select(_ request: Request) {
    guard let page, page.ready else { return }
    var request = request
    if case .row(let i) = request, page.mode == SellBrowse, page.rows.indices.contains(i),
      page.rows[i].id == 0
    {
      request = .back
    }
    switch request {
    case .pocket(let i):
      guard page.mode == SellBrowse && pockets.indices.contains(i) else { return }
    case .row(let i): guard page.rows.indices.contains(i) else { return }
    case .adjust(let n):
      guard page.mode == SellQuantity && [-10, -1, 1, 10].contains(n) else { return }
    case .review: guard page.mode == SellQuantity else { return }
    case .answer(let i):
      guard page.mode == SellConfirm && answers.indices.contains(i) else { return }
    case .back: guard !page.talking else { return }
    }
    target = request
    remaining = Int(SellCapacity) + 6
  }

  func press(_ down: Bool) {
    held = down && page?.talking == true && page?.ready == true
    if held { tapped = true }
  }

  // Release between pulses and reread the real cursor before A.
  // Physical input always takes over.
  func input(_ pad: Pad) -> Pad {
    guard let page, pad.keys == 0 && pad.taps == 0 && pad.digital == 0 else {
      cancel()
      release = true
      return pad
    }
    guard !release && page.ready else {
      release = false
      return pad
    }
    var result = pad
    if page.talking && (held || tapped) {
      if page.waiting && !neutral { return pad }
      result.taps = 1
      tapped = false
      if page.waiting { held = false }
      release = !held
      return result
    }
    guard neutral else { return pad }
    guard let target, remaining > 0 else {
      cancel()
      return pad
    }
    remaining -= 1
    release = true
    switch target {
    case .pocket(let goal):
      let distance = (goal + 5 - page.pocket) % 5
      if distance == 0 { cancel() } else { result.taps = distance <= 2 ? 16 : 32 }
    case .row(let goal), .answer(let goal):
      let cursor = page.mode == SellConfirm ? page.choice : page.cursor
      if goal == cursor {
        result.taps = 1
        cancel()
      } else {
        result.taps = goal < cursor ? 64 : 128
      }
    case .adjust(let n):
      result.taps = n == -10 ? 32 : n == 10 ? 16 : n < 0 ? 128 : 64
      cancel()
    case .review:
      result.taps = 1
      cancel()
    case .back:
      result.taps = 2
      cancel()
    }
    return result
  }
}

// Geometry in the playable pane's coordinates. Kept free of UIKit so the
// host replay can check small landscape and both Duo divisions as well.
struct SellLayout {
  let header, tabs, list, preview, ticket, band, actions: CGRect
  let sideBySide: Bool

  init(_ available: CGRect, emptyPocket: Bool = false) {
    let w = min(672, available.width - 16)
    let x = available.midX - w / 2
    header = CGRect(x: x, y: available.minY + 3, width: w, height: 44)
    let body = CGRect(x: x, y: header.maxY, width: w, height: available.height - 51)
    let tw = min(w, 364)
    tabs = CGRect(x: body.midX - tw / 2, y: body.minY, width: tw, height: 44)
    let y = tabs.maxY + 4
    let room = body.maxY - y
    sideBySide = w >= 540 && room < 340
    if sideBySide {
      list = CGRect(x: x, y: y, width: w * 0.60, height: room)
      preview = CGRect(x: list.maxX + 6, y: y, width: w * 0.40 - 6, height: room)
    } else if emptyPocket {
      let h = min(64, max(44, room * 0.21))
      list = CGRect(x: x, y: body.maxY - h, width: w, height: h)
      preview = CGRect(x: x, y: y, width: w, height: room - h - 3)
    } else {
      let foot = max(58, min(122, room * 0.27))
      list = CGRect(x: x, y: y, width: w, height: room - foot - 3)
      preview = CGRect(x: x, y: body.maxY - foot, width: w, height: foot)
    }
    let height = min(414, body.height)
    let controls = min(62, max(44, height * 0.21))
    let line = min(102, max(56, height * 0.28))
    let gap = max(2, min(16, (height - controls - line - 74) / 3))
    let width = min(w, 516)
    let left = body.midX - width / 2
    ticket = CGRect(
      x: left, y: body.midY - height / 2, width: width,
      height: height - controls - line - gap * 2)
    band = CGRect(x: left, y: ticket.maxY + gap, width: width, height: line)
    actions = CGRect(x: left, y: band.maxY + gap, width: width, height: controls)
  }

  func tab(_ i: Int) -> CGRect {
    let width = tabs.width / 5
    return CGRect(x: tabs.minX + CGFloat(i) * width, y: tabs.minY, width: width, height: 44)
  }

  var step: CGFloat { max(44, min(80, (actions.width - 116) / 4)) }

  func adjust(_ i: Int) -> CGRect {
    CGRect(
      x: actions.minX + CGFloat(i) * step, y: actions.minY, width: step, height: actions.height)
  }

  var review: CGRect {
    CGRect(
      x: actions.minX + 4 * step, y: actions.minY, width: actions.width - 4 * step,
      height: actions.height)
  }

  func answer(_ i: Int) -> CGRect {
    let width = actions.width / 2
    return CGRect(
      x: actions.minX + CGFloat(i) * width, y: actions.minY, width: width, height: actions.height)
  }
}

#if canImport(UIKit)
  import UIKit

  private enum SaleInk {
    static let navy = UIColor(red: 0.027, green: 0.052, blue: 0.1, alpha: 1)
    static let teal = UIColor(red: 0.062, green: 0.28, blue: 0.32, alpha: 1)
    static let paper = UIColor(red: 1, green: 0.976, blue: 0.9, alpha: 1)
    static let mint = UIColor(red: 0.62, green: 0.94, blue: 0.83, alpha: 1)
    static let gold = UIColor(red: 1, green: 0.81, blue: 0.29, alpha: 1)
    static let red = UIColor(red: 0.84, green: 0.046, blue: 0.16, alpha: 1)

    static func type(_ size: CGFloat) -> UIFont {
      UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size) ?? .boldSystemFont(ofSize: size)
    }

    static func digits(_ size: CGFloat) -> UIFont {
      .monospacedDigitSystemFont(ofSize: size, weight: .heavy)
    }

    static func label(
      _ font: UIFont, _ color: UIColor = paper,
      _ alignment: NSTextAlignment = .left
    ) -> UILabel {
      let label = UILabel()
      label.textAlignment = alignment
      label.font = font
      label.textColor = color
      label.adjustsFontSizeToFitWidth = true
      label.minimumScaleFactor = 0.61
      label.baselineAdjustment = .alignCenters
      return label
    }

    static func money(_ amount: Int) -> String {
      "₽" + amount.formatted(.number.locale(Locale(identifier: "en_US")))
    }

    static func symbol(_ name: String, _ size: CGFloat) -> UIImage? {
      UIImage(
        systemName: name,
        withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .bold))
    }

    static func wash(_ c: CGContext, _ r: CGRect, from: UIColor, to: UIColor) {
      guard
        let gradient = CGGradient(
          colorsSpace: nil, colors: [from.cgColor, to.cgColor] as CFArray,
          locations: nil)
      else { return }
      c.drawLinearGradient(
        gradient, start: r.origin, end: CGPoint(x: r.midX, y: r.maxY),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    static func brush(_ c: CGContext, _ r: CGRect, selected: Bool) {
      let w = r.width
      let h = r.height
      let path = UIBezierPath()
      path.move(to: CGPoint(x: 12, y: 5))
      path.addQuadCurve(to: CGPoint(x: w - 1, y: 1), controlPoint: CGPoint(x: w * 0.56, y: 0))
      path.addLine(to: CGPoint(x: w - 8, y: h * 0.40))
      path.addLine(to: CGPoint(x: w - 5, y: h * 0.36))
      path.addLine(to: CGPoint(x: w - 12, y: h - 5))
      path.addLine(to: CGPoint(x: 1, y: h - 2))
      path.addLine(to: CGPoint(x: 8, y: h * 0.6))
      path.addLine(to: CGPoint(x: 4, y: h * 0.66))
      path.close()
      c.saveGState()
      path.addClip()
      wash(
        c, r, from: selected ? .init(red: 1, green: 0.25, blue: 0.17, alpha: 1) : teal,
        to: selected ? red : navy)
      c.restoreGState()
      let streak = UIBezierPath()
      streak.move(to: CGPoint(x: 2, y: h))
      streak.addLine(to: CGPoint(x: w * 0.19, y: h - 5))
      streak.addLine(to: CGPoint(x: w * 0.17, y: h - 3))
      streak.addLine(to: CGPoint(x: w * (selected ? 0.98 : 0.6), y: h - 5))
      streak.addLine(to: CGPoint(x: w * 0.41, y: h - 2))
      (selected ? gold : mint.withAlphaComponent(0.2)).setFill()
      streak.fill()
    }

    static func slide(_ layer: CALayer, x: CGFloat = 0, y: CGFloat = 0, delay: Double = 0) {
      guard !UIAccessibility.isReduceMotionEnabled else { return }
      let a = CABasicAnimation(
        keyPath: x == 0 ? "transform.translation.y" : "transform.translation.x")
      a.fromValue = x == 0 ? y : x
      a.toValue = 0
      a.beginTime = CACurrentMediaTime() + delay
      a.duration = 0.22
      a.fillMode = .backwards
      a.timingFunction = CAMediaTimingFunction(controlPoints: 0.15, 0.74, 0.21, 1)
      layer.add(a, forKey: "arrive")
    }

    static func art() -> UIImageView {
      let v = UIImageView()
      v.contentMode = .scaleAspectFit
      v.layer.magnificationFilter = .nearest
      v.tintColor = paper
      return v
    }
  }

  private final class SellRow: UIButton {
    private let icon = SaleInk.art()
    private let name = SaleInk.label(SaleInk.type(21))
    private let count = SaleInk.label(SaleInk.digits(14), SaleInk.mint, .right)
    private let offer = SaleInk.label(SaleInk.digits(16), SaleInk.gold, .right)

    override init(frame: CGRect) {
      super.init(frame: frame)
      isOpaque = false
      contentMode = .redraw
      for v in [icon, name, count, offer] { addSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ row: SellLine, image: UIImage?, focus: Bool) {
      let close = row.id == 0
      icon.image = image
      name.text = row.name
      count.text = close ? nil : "×\(row.owned)"
      offer.text = close ? nil : row.price == 0 ? "No sale" : SaleInk.money(row.price)
      count.textColor = focus ? .white : SaleInk.mint
      offer.textColor = focus ? .white : SaleInk.gold
      accessibilityLabel = row.name
      accessibilityIdentifier = row.name
      accessibilityValue =
        close
        ? nil
        : "\(row.owned) in Bag, "
          + (row.price == 0 ? "Cannot be sold" : "\(row.price) Pokédollars each")
      accessibilityHint = row.detail
      if isSelected != focus {
        isSelected = focus
        setNeedsDisplay()
        if focus { SaleInk.slide(icon.layer, x: -6) }
      }
      accessibilityTraits = focus ? [.button, .selected] : .button
      setNeedsLayout()
    }

    override var isHighlighted: Bool {
      didSet { alpha = isHighlighted ? 0.7 : 1 }
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let w = bounds.width
      let h = bounds.height
      let size = min(46, h - 6, w * 0.125)
      icon.frame = CGRect(x: 13, y: (h - size) / 2, width: size, height: size)
      let left = icon.image == nil ? 18 : icon.frame.maxX + 4
      let right = w - 17
      let amount = min(w * 0.22, 84)
      offer.frame = CGRect(x: right - amount, y: 0, width: amount, height: h)
      count.frame = CGRect(x: offer.frame.minX - 49, y: 0, width: 44, height: h)
      let end = count.text == nil ? right : count.frame.minX - 3
      name.frame = CGRect(x: left, y: 0, width: end - left, height: h)
      name.font = SaleInk.type(min(24, h * 0.46))
    }

    override func draw(_ rect: CGRect) {
      if let c = UIGraphicsGetCurrentContext() { SaleInk.brush(c, bounds, selected: isSelected) }
    }
  }

  // A single punched tag stays on the counter from the first spoken glyph
  // through payment. Keep the transaction identity independent of the list.
  private final class SellTag: UIView {
    private let art = SaleInk.art()
    private let title = SaleInk.label(SaleInk.type(26), SaleInk.navy)
    private let units = SaleInk.label(SaleInk.digits(16), SaleInk.teal)
    private let rate = SaleInk.label(SaleInk.digits(15), SaleInk.teal, .center)
    private let total = SaleInk.label(SaleInk.digits(26), SaleInk.navy, .center)

    override init(frame: CGRect) {
      super.init(frame: frame)
      isAccessibilityElement = true
      isOpaque = false
      contentMode = .redraw
      for v in [art, title, units, rate, total] { addSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ page: SellPage, image: UIImage?) {
      let row = page.selected
      art.image = image
      title.text = row.name
      let paid = page.mode == SellReceipt
      units.text = paid ? "Sold ×\(page.quantity)" : "In Bag ×\(row.owned)"
      rate.text = row.price == 0 ? nil : "\(SaleInk.money(row.price)) × \(page.quantity)"
      total.text = row.price == 0 ? "No sale" : (paid ? "+" : "") + SaleInk.money(page.total)
      accessibilityLabel = row.name
      accessibilityValue =
        row.price == 0
        ? "Cannot be sold"
        : (paid ? "Sold \(page.quantity)" : "\(page.quantity) of \(row.owned)")
          + ", \(row.price) Pokédollars each, total \(page.total)"
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let h = bounds.height
      let w = bounds.width
      let size = min(w * 0.19, h - 10, 94)
      let split = w * 0.63
      let mid = bounds.midY
      art.frame = CGRect(x: 18, y: mid - size / 2, width: size, height: size)
      let left = art.image == nil ? 26 : art.frame.maxX + 3
      let h1 = min(35, h * 0.41)
      let h2 = min(24, h * 0.31)
      title.frame = CGRect(x: left, y: mid - h1, width: split - left - 5, height: h1)
      title.font = SaleInk.type(min(28, h1 * 0.84))
      units.frame = CGRect(x: left, y: mid, width: split - left - 5, height: h2)
      rate.frame = CGRect(x: split + 5, y: mid - h2, width: w - split - 13, height: h2)
      total.frame = CGRect(x: split + 5, y: mid - 3, width: w - split - 13, height: h1)
      total.font = SaleInk.digits(min(27, h1 * 0.82))
    }

    override func draw(_ rect: CGRect) {
      guard let c = UIGraphicsGetCurrentContext() else { return }
      let w = bounds.width
      let h = bounds.height
      let split = w * 0.63
      let shape = UIBezierPath()
      shape.move(to: CGPoint(x: 0, y: h / 2))
      shape.addLine(to: CGPoint(x: 20, y: 6))
      shape.addLine(to: CGPoint(x: w - 3, y: 1))
      shape.addLine(to: CGPoint(x: w - 1, y: h - 6))
      shape.addLine(to: CGPoint(x: 20, y: h - 1))
      shape.close()
      shape.append(UIBezierPath(ovalIn: CGRect(x: 8, y: h / 2 - 4, width: 8, height: 8)))
      for y in [CGFloat(3), h - 4] {
        shape.append(UIBezierPath(ovalIn: CGRect(x: split - 6, y: y - 6, width: 12, height: 12)))
      }
      shape.usesEvenOddFillRule = true
      shape.addClip()
      SaleInk.wash(c, bounds, from: .white, to: SaleInk.paper)
      c.setFillColor(SaleInk.gold.cgColor)
      c.fill(CGRect(x: split, y: 0, width: w - split, height: h))
      c.setLineDash(phase: 0, lengths: [3, 3])
      c.setStrokeColor(SaleInk.teal.withAlphaComponent(0.58).cgColor)
      c.move(to: CGPoint(x: split, y: 11))
      c.addLine(to: CGPoint(x: split, y: h - 12))
      c.strokePath()
    }
  }

  private final class SellWords: UIButton {
    private let words = SaleInk.label(.systemFont(ofSize: 16, weight: .semibold))
    private let arrow = UIImageView(image: SaleInk.symbol("chevron.down", 14))
    var advance: (() -> Void)?

    override init(frame: CGRect) {
      super.init(frame: frame)
      isOpaque = false
      contentMode = .redraw
      words.numberOfLines = 3
      words.minimumScaleFactor = 0.75
      arrow.tintColor = SaleInk.gold
      arrow.contentMode = .scaleAspectFit
      addSubview(words)
      addSubview(arrow)
      accessibilityIdentifier = "Sell dialogue"
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ page: SellPage) {
      words.text = page.message
      accessibilityLabel = page.message.isEmpty ? "Shopkeeper" : page.message
      isUserInteractionEnabled = page.talking && page.ready
      accessibilityTraits = isUserInteractionEnabled ? .button : .staticText
      accessibilityHint = page.waiting ? "Continue" : page.talking ? "Hold to read faster" : nil
      arrow.isHidden = !page.waiting
      if !page.waiting || UIAccessibility.isReduceMotionEnabled {
        arrow.layer.removeAnimation(forKey: "wait")
      } else if arrow.layer.animation(forKey: "wait") == nil {
        let nod = CABasicAnimation(keyPath: "transform.translation.y")
        nod.fromValue = -2
        nod.toValue = 2
        nod.duration = 0.42
        nod.repeatCount = .infinity
        nod.autoreverses = true
        arrow.layer.add(nod, forKey: "wait")
      }
    }

    func stop() {
      arrow.layer.removeAnimation(forKey: "wait")
    }

    override func accessibilityActivate() -> Bool {
      guard isUserInteractionEnabled else { return false }
      advance?()
      return true
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let h = bounds.height
      words.font = .systemFont(ofSize: min(19, max(15, (h - 10) / 3)), weight: .semibold)
      words.frame = CGRect(x: 19, y: 4, width: bounds.width - 53, height: h - 8)
      arrow.frame = CGRect(x: bounds.maxX - 34, y: h / 2 - 8, width: 16, height: 16)
    }

    override func draw(_ rect: CGRect) {
      if let c = UIGraphicsGetCurrentContext() { SaleInk.brush(c, bounds, selected: false) }
    }
  }

  final class SellMenuHUD: UIView {
    private let heading = SaleInk.label(SaleInk.type(25))
    private let wallet = SaleInk.label(SaleInk.digits(19), SaleInk.gold, .right)
    private let back = UIButton(type: .system)
    private let tabs = (0..<5).map { _ in UIButton(type: .system) }
    private let symbols = [
      "backpack.fill", "circle.lefthalf.filled", "opticaldisc", "leaf.fill", "key.fill",
    ]
    private let underline = CAShapeLayer(), mark = CAShapeLayer()
    private let scroll = UIScrollView()
    private var rows = [SellRow]()
    private let preview = SaleInk.art()
    private let detail = SaleInk.label(.systemFont(ofSize: 16, weight: .medium))
    private let ticket = SellTag(), words = SellWords()
    private let steps = [-10, -1, 1, 10]
    private let buttons = (0..<4).map { _ in UIButton(type: .custom) }
    private let review = StartRow()
    private let answers = [StartRow(), StartRow()]
    private let feedback = UIImpactFeedbackGenerator(style: .soft)
    private var pictures = [Int: UIImage]()
    private var space = CGRect.zero
    private var page: SellPage?
    private weak var menu: SellMenu?

    override init(frame: CGRect) {
      super.init(frame: frame)
      clipsToBounds = true
      isHidden = true
      contentMode = .redraw
      backgroundColor = SaleInk.navy
      mark.strokeColor = SaleInk.mint.withAlphaComponent(0.065).cgColor
      mark.fillColor = nil
      mark.lineJoin = .round
      layer.addSublayer(mark)
      underline.fillColor = SaleInk.gold.cgColor
      layer.addSublayer(underline)
      heading.accessibilityTraits = .header
      wallet.accessibilityIdentifier = "Sell funds"
      back.setImage(SaleInk.symbol("arrow.uturn.backward", 18), for: .normal)
      back.tintColor = SaleInk.paper
      back.addAction(UIAction { [weak self] _ in self?.request(.back) }, for: .touchUpInside)
      scroll.indicatorStyle = .white
      scroll.contentInsetAdjustmentBehavior = .never
      detail.numberOfLines = 4
      detail.minimumScaleFactor = 0.74
      for v in [heading, wallet, back, scroll, preview, detail, ticket, words, review] {
        addSubview(v)
      }
      for (i, button) in tabs.enumerated() {
        button.setImage(SaleInk.symbol(symbols[i], 19), for: .normal)
        button.addAction(
          UIAction { [weak self] _ in self?.request(.pocket(i)) }, for: .touchUpInside)
        addSubview(button)
      }
      words.advance = { [weak self] in
        self?.menu?.press(true)
        self?.menu?.press(false)
      }
      words.addAction(UIAction { [weak self] _ in self?.menu?.press(true) }, for: .touchDown)
      words.addAction(
        UIAction { [weak self] _ in self?.menu?.press(false) },
        for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
      for (n, button) in zip(steps, buttons) {
        button.setTitle((n > 0 ? "+" : "−") + String(abs(n)), for: .normal)
        button.titleLabel?.font = SaleInk.digits(17)
        button.setTitleColor(SaleInk.paper, for: .normal)
        button.setTitleColor(SaleInk.gold, for: .highlighted)
        button.accessibilityLabel = n < 0 ? "Decrease by \(-n)" : "Increase by \(n)"
        button.addAction(
          UIAction { [weak self] _ in self?.request(.adjust(n)) }, for: .touchUpInside)
        addSubview(button)
      }
      review.configure(title: "Review", symbol: "tag.fill", selected: true)
      review.addAction(UIAction { [weak self] _ in self?.request(.review) }, for: .touchUpInside)
      for (i, button) in answers.enumerated() {
        button.addAction(
          UIAction { [weak self] _ in self?.request(.answer(i)) }, for: .touchUpInside)
        addSubview(button)
      }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func request(_ request: SellMenu.Request) {
      guard menu?.page?.ready == true else { return }
      feedback.impactOccurred(intensity: 0.48)
      menu?.select(request)
    }

    override func accessibilityPerformEscape() -> Bool {
      guard let page, page.ready else { return false }
      if page.waiting {
        words.advance?()
      } else if !page.talking {
        request(.back)
      } else {
        return false
      }
      return true
    }

    func arrange(_ layout: Layout, available: CGRect) {
      frame = layout.mode == .field ? available : layout.screen
      space = available.offsetBy(dx: -frame.minX, dy: -frame.minY)
      setNeedsLayout()
      setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
      guard let c = UIGraphicsGetCurrentContext(), !space.isEmpty else { return }
      SaleInk.wash(c, bounds, from: SaleInk.teal, to: SaleInk.navy)
      let g = SellLayout(space)
      let base = g.header.maxY
      let dash = UIBezierPath()
      dash.move(to: CGPoint(x: g.header.minX + 4, y: base))
      dash.addQuadCurve(
        to: CGPoint(x: g.header.minX + 142, y: base - 5),
        controlPoint: CGPoint(x: g.header.minX + 26, y: base - 5))
      dash.addLine(to: CGPoint(x: g.header.minX + 19, y: base + 1))
      SaleInk.gold.setFill()
      dash.fill()
      if page?.mode == SellQuantity {
        for i in steps.indices {
          let r = g.adjust(i).insetBy(dx: 1, dy: 3)
          SaleInk.teal.setFill()
          UIBezierPath(roundedRect: r, cornerRadius: 12).fill()
        }
      }
    }

    private func placeMark() {
      // An oversize tag and loop of string behind the punched sale ticket.
      let d = min(space.width, space.height) * 0.7
      let tag = UIBezierPath()
      tag.move(to: CGPoint(x: -0.6 * d, y: 0))
      tag.addLine(to: CGPoint(x: -0.33 * d, y: -0.34 * d))
      tag.addLine(to: CGPoint(x: 0.6 * d, y: -0.34 * d))
      tag.addLine(to: CGPoint(x: 0.6 * d, y: 0.34 * d))
      tag.addLine(to: CGPoint(x: -0.33 * d, y: 0.34 * d))
      tag.close()
      tag.append(
        UIBezierPath(ovalIn: CGRect(x: -0.45 * d, y: -0.075 * d, width: 0.15 * d, height: 0.15 * d))
      )
      tag.move(to: CGPoint(x: -0.37 * d, y: 0))
      tag.addCurve(
        to: CGPoint(x: -1.4 * d, y: -0.45 * d), controlPoint1: CGPoint(x: -0.74 * d, y: 0.31 * d),
        controlPoint2: CGPoint(x: -0.86 * d, y: -0.66 * d))
      tag.apply(CGAffineTransform(rotationAngle: -0.44))
      tag.apply(CGAffineTransform(translationX: space.midX + d * 0.28, y: space.midY))
      mark.path = tag.cgPath
      mark.lineWidth = max(5, d * 0.05)
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      guard let page, !space.isEmpty else { return }
      let emptyPocket = page.rows.count == 1
      let g = SellLayout(space, emptyPocket: emptyPocket)
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      placeMark()
      let tab = g.tab(page.pocket)
      let stripe = UIBezierPath()
      stripe.move(to: CGPoint(x: 4, y: 43))
      stripe.addLine(to: CGPoint(x: 12, y: 39))
      stripe.addLine(to: CGPoint(x: tab.width - 3, y: 38))
      stripe.addLine(to: CGPoint(x: tab.width - 12, y: 42))
      stripe.close()
      underline.frame = tab
      underline.path = stripe.cgPath
      CATransaction.commit()
      let head = g.header
      back.frame = CGRect(x: head.maxX - 44, y: head.minY, width: 44, height: 44)
      let amountWidth = min(133, head.width * 0.35)
      wallet.frame = CGRect(
        x: back.frame.minX - amountWidth, y: head.minY, width: amountWidth, height: 44)
      heading.frame = CGRect(
        x: head.minX + 6, y: head.minY, width: wallet.frame.minX - head.minX - 10, height: 44)
      if page.mode == SellBrowse {
        for (i, tab) in tabs.enumerated() { tab.frame = g.tab(i) }
        let oldSize = scroll.bounds.size
        scroll.frame = g.list
        let h = min(68, max(44, g.list.height / CGFloat(page.rows.count)))
        for i in page.rows.indices {
          rows[i].frame = CGRect(x: 0, y: h * CGFloat(i), width: g.list.width, height: h)
        }
        scroll.contentSize = CGSize(width: g.list.width, height: CGFloat(page.rows.count) * h)
        if oldSize != scroll.bounds.size { reveal(page.cursor) }

        let panel = g.preview
        let stacked = g.sideBySide || (emptyPocket && panel.height >= 105)
        let icon =
          preview.image == nil
          ? 0
          : min(
            emptyPocket ? 172 : 96, panel.height * (stacked ? (emptyPocket ? 0.62 : 0.47) : 0.96))
        detail.font = .systemFont(ofSize: min(18, max(15, panel.height / 4)), weight: .semibold)
        if stacked {
          let start = emptyPocket ? max(panel.minY, panel.midY - (icon + 38) / 2) : panel.minY
          preview.frame = CGRect(x: panel.midX - icon / 2, y: start, width: icon, height: icon)
          detail.frame = CGRect(
            x: panel.minX + 3, y: preview.frame.maxY, width: panel.width - 6,
            height: min(emptyPocket ? 38 : panel.height, panel.maxY - preview.frame.maxY))
          detail.textAlignment = .center
        } else {
          preview.frame = CGRect(
            x: panel.minX + 3, y: panel.midY - icon / 2, width: icon, height: icon)
          detail.frame = CGRect(
            x: preview.frame.maxX + 7, y: panel.minY, width: panel.width - icon - 16,
            height: panel.height)
          detail.textAlignment = .left
        }
      } else {
        ticket.frame = g.ticket
        words.frame = g.band
        for i in buttons.indices { buttons[i].frame = g.adjust(i) }
        review.frame = g.review
        for i in answers.indices { answers[i].frame = g.answer(i) }
      }
    }

    private func reveal(_ index: Int) {
      guard rows.indices.contains(index) else { return }
      scroll.scrollRectToVisible(rows[index].frame, animated: false)
    }

    private func picture(_ id: Int) -> UIImage? {
      if let image = pictures[id] { return image }
      guard let data = id == 0 ? page?.portrait : menu?.icons[id] else { return nil }
      let size = id == 0 ? 64 : 24
      guard let provider = CGDataProvider(data: data as CFData),
        let cg = CGImage(
          width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
          bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
          provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
      else { return nil }
      let image = UIImage(cgImage: cg)
      if id != 0 { pictures[id] = image }
      return image
    }

    private func showList(_ next: SellPage, _ model: SellMenu) {
      for (i, button) in tabs.enumerated() {
        let active = i == next.pocket
        button.tintColor = active ? SaleInk.gold : SaleInk.paper
        button.accessibilityLabel = model.pockets[i]
        button.accessibilityTraits = active ? [.selected, .button] : .button
      }
      while rows.count < next.rows.count {
        let row = SellRow()
        let index = rows.count
        row.addAction(
          UIAction { [weak self] _ in
            guard let self, let page = self.menu?.page, page.rows.indices.contains(index) else {
              return
            }
            if page.rows[index].id == 0 {
              self.request(.back)
            } else {
              self.request(.row(index))
            }
          }, for: .touchUpInside)
        scroll.addSubview(row)
        rows.append(row)
      }
      for (i, row) in rows.enumerated() {
        row.isHidden = !next.rows.indices.contains(i)
        if row.isHidden { continue }
        let item = next.rows[i]
        let image = item.id == 0 ? SaleInk.symbol("arrow.uturn.backward", 20) : picture(item.id)
        row.show(item, image: image, focus: i == next.cursor)
      }
      preview.image = picture(next.selected.id)
      preview.tintColor = SaleInk.mint
      detail.text = next.selected.detail
    }

    func update(_ model: SellMenu?) {
      if menu !== model { menu?.press(false) }
      menu = model
      guard let model, let next = model.page else {
        if !isHidden { words.stop() }
        page = nil
        isHidden = true
        return
      }
      let old = page
      guard next != old else { return }
      page = next
      isHidden = false
      let browse = next.mode == SellBrowse
      let choosingAmount = next.mode == SellQuantity
      let changed = old?.mode != next.mode
      let pocketChanged = old?.pocket != next.pocket
      let focusChanged = next.cursor != old?.cursor
      let previousTabX = underline.position.x
      let controlsChanged = changed || pocketChanged || old?.ready != next.ready
      if controlsChanged {
        heading.text = model.title + "  /  " + model.pockets[next.pocket]
        back.isHidden = next.talking
        back.accessibilityLabel = browse ? "Return to shop" : "Cancel sale"
        for v in [scroll, preview, detail] { v.isHidden = !browse }
        for button in tabs { button.isHidden = !browse }
        underline.isHidden = !browse
        ticket.isHidden = browse
        words.isHidden = browse
        if browse { words.stop() }
        review.isHidden = !choosingAmount
        for button in buttons { button.isHidden = !choosingAmount }
        for button in answers { button.isHidden = next.mode != SellConfirm }
        setNeedsDisplay()
      }
      if old?.money != next.money {
        wallet.text = SaleInk.money(next.money)
        wallet.accessibilityLabel = "Funds, \(next.money) Pokédollars"
        if old != nil { SaleInk.slide(wallet.layer, y: 6) }
      }
      if browse {
        showList(next, model)
      } else {
        words.show(next)
        if changed || next.quantity != old?.quantity || next.selected != old?.selected {
          ticket.show(next, image: picture(next.selected.id))
          ticket.setNeedsLayout()
          if choosingAmount {
            review.accessibilityValue =
              "\(next.quantity) of \(next.selected.owned), \(next.total) Pokédollars"
            for button in buttons { button.accessibilityValue = review.accessibilityValue }
          }
        }
        if next.mode == SellConfirm {
          for (i, button) in answers.enumerated() {
            button.configure(
              title: model.answers[i], symbol: i == 0 ? "checkmark" : "xmark",
              selected: i == next.choice)
            button.accessibilityHint =
              i == 0
              ? "Sell \(next.quantity) × \(next.selected.name) for \(next.total) Pokédollars"
              : "Keep the items"
          }
        }
      }
      if controlsChanged
        || (browse && (old?.rows != next.rows || focusChanged || old?.portrait != next.portrait))
      {
        setNeedsLayout()
        layoutIfNeeded()
        if browse && (changed || pocketChanged || focusChanged) { reveal(next.cursor) }
      }
      if UIAccessibility.isVoiceOverRunning && next.ready
        && (changed || pocketChanged || old?.ready != true || next.waiting && old?.waiting != true)
      {
        let focus: UIView = browse ? rows[next.cursor] : words
        UIAccessibility.post(notification: .layoutChanged, argument: focus)
      }
      guard !UIAccessibility.isReduceMotionEnabled else { return }
      if old == nil {
        let trace = CABasicAnimation(keyPath: "strokeEnd")
        trace.fromValue = 0
        trace.toValue = 1
        trace.duration = 0.54
        trace.timingFunction = CAMediaTimingFunction(name: .easeOut)
        mark.add(trace, forKey: "draw")
      }
      if browse {
        if changed || pocketChanged {
          let delta = (next.pocket - (old?.pocket ?? next.pocket) + 5) % 5
          let dx: CGFloat = delta <= 2 ? 18 : -18
          var delay = 0.0
          for row in rows where !row.isHidden && scroll.bounds.intersects(row.frame) {
            SaleInk.slide(row.layer, x: dx, delay: delay)
            delay += 0.018
          }
          if !changed { SaleInk.slide(underline, x: previousTabX - underline.position.x) }
        }
        if changed || pocketChanged || focusChanged { SaleInk.slide(preview.layer, y: 6) }
      } else if changed {
        if old == nil || old?.mode == SellBrowse { SaleInk.slide(ticket.layer, y: -16) }
        if next.mode == SellReceipt { SaleInk.slide(ticket.layer, y: 7) }
        if choosingAmount { review.paint(after: 0) }
        if next.mode == SellConfirm {
          for i in answers.indices { answers[i].paint(after: Double(i) * 0.028) }
        }
      }
    }
  }
#endif
