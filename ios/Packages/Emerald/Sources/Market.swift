import Foundation

struct MarketLine: Equatable {
  let id, price, owned: Int
  let name, detail: String
}

struct MarketPage: Equatable {
  let mode: MarketMode
  let money, cursor, choice, quantity, limit, total: Int
  let message: String
  let waiting: Bool
  var ready: Bool
  let rows: [MarketLine]
  var returnStep = 0

  var atCounter: Bool { mode == MarketSpeech || mode == MarketCounter }
  var talking: Bool { mode == MarketSpeech || mode == MarketPrinting || mode == MarketReceipt }
  var selected: MarketLine? { rows.indices.contains(cursor) ? rows[cursor] : nil }
}

// Like BagMenu, this is sampled on the controller clock, never from a
// UIView callback. Only the immutable product art survives a page change.
final class MarketMenu {
  enum Request {
    case counter(Int)
    case row(Int)
    case adjust(Int)
    case review
    case answer(Int)
    case back
  }
  private(set) var page: MarketPage?
  private(set) var icons = [Int: Data]()
  private var products = [Int: (String, String)]()
  private var items = [MarketItem](repeating: MarketItem(), count: Int(MarketCapacity))
  private var text = [CChar](repeating: 0, count: 256)
  private var target: Request?
  private var remaining = 0
  private var held = false, tapped = false, release = false

  private func product(_ id: Int) -> (String, String)? {
    if let result = products[id] { return result }
    var name = [CChar](repeating: 0, count: 48)
    var detail = [CChar](repeating: 0, count: 256)
    var pixels = [UInt32](repeating: 0, count: 576)
    guard marketProductRead(Int32(id), &name, &detail, &pixels) else { return nil }
    if id != 0 { icons[id] = pixels.withUnsafeBytes { Data($0) } }
    let result = (String(cString: name), String(cString: detail))
    products[id] = result
    return result
  }

  func sample() {
    var state = MarketState()
    guard marketMenuRead(&state, &items, &text) else {
      reset()
      return
    }
    if state.mode == MarketHandoff {
      cancel()
      if let step = page?.returnStep, step > 0 { page = nil }
      page?.ready = false
      return
    }
    let count = Int(state.count)
    var rows = page?.rows ?? []
    if rows.count != count
      || rows.indices.contains(where: {
        let item = items[$0]
        let row = rows[$0]
        return item.id != row.id || item.price != row.price || item.owned != row.owned
      })
    {
      rows = []
      for item in items.prefix(count) {
        let id = Int(item.id)
        guard let (name, detail) = product(id) else {
          reset()
          return
        }
        rows.append(
          MarketLine(
            id: id, price: Int(item.price), owned: Int(item.owned),
            name: name, detail: detail))
      }
      cancel()
    }
    if state.returnStep > 0 {
      // Carry only focus from the closing Buy list. Sell returns to
      // the same clerk and must never manufacture a Buy presentation.
      guard let old = page, old.mode == MarketBrowse, !old.ready,
        old.rows == rows, old.money == state.money,
        old.returnStep == 0 ? state.returnStep == 1 : state.returnStep >= old.returnStep
      else {
        reset()
        return
      }
      cancel()
      state.cursor = Int32(old.cursor)
    }
    if page?.mode != state.mode {
      // A held fast-forward may have sent A on the printer's final tick.
      // Even an immediate tap on the next view needs a fresh button edge.
      if held { release = true }
      cancel()
    }
    page = MarketPage(
      mode: state.mode, money: Int(state.money), cursor: Int(state.cursor),
      choice: Int(state.choice), quantity: Int(state.quantity), limit: Int(state.limit),
      total: Int(state.total), message: String(cString: text), waiting: state.waiting,
      ready: state.ready, rows: rows, returnStep: Int(state.returnStep))
  }

  private func cancel() {
    target = nil
    tapped = false
    held = false
  }

  func reset() {
    cancel()
    release = false
    page = nil
  }

  func press(_ down: Bool) {
    held = down && page?.talking == true && page?.ready == true
    if held { tapped = true }
  }

  func select(_ request: Request) {
    guard let page, page.ready else { return }
    var request = request
    if case .counter(let i) = request, page.mode == MarketCounter, i == 2 {
      request = .back
    }
    if case .row(let i) = request, page.mode == MarketBrowse, page.rows.indices.contains(i),
      page.rows[i].id == 0
    {
      request = .back
    }
    switch request {
    case .counter(let i): guard page.mode == MarketCounter && (0...2).contains(i) else { return }
    case .row(let i):
      guard page.mode == MarketBrowse && page.rows.indices.contains(i) else { return }
    case .adjust(let n):
      guard page.mode == MarketQuantity && [-10, -1, 1, 10].contains(n) else { return }
    case .review: guard page.mode == MarketQuantity else { return }
    case .answer(let i): guard page.mode == MarketConfirm && (0...1).contains(i) else { return }
    case .back: guard !page.talking else { return }
    }
    target = request
    remaining = 90
  }

  // Navigate the cartridge cursor, including offscreen stock, checking
  // it again after each key-up. A choice is never buffered across prompts.
  func input(_ pad: Pad) -> Pad {
    guard let page, page.ready, pad.keys == 0, pad.taps == 0, pad.digital == 0 else {
      cancel()
      release = false
      return pad
    }
    var result = pad
    if release {
      release = false
      return pad
    }
    if page.talking && (tapped || held) {
      tapped = false
      result.taps = 1
      release = !held
      return result
    }
    guard let target, remaining > 0 else {
      cancel()
      return pad
    }
    remaining -= 1
    release = true
    switch target {
    case .counter(let goal), .row(let goal), .answer(let goal):
      let position = page.mode == MarketConfirm ? page.choice : page.cursor
      if position == goal {
        result.taps = 1
        cancel()
      } else {
        result.taps = goal < position ? 64 : 128
      }
    case .adjust(let n):
      // Exactly one original D-pad pulse. Emerald owns wrap and clamping.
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

#if canImport(UIKit)
import UIKit

private enum MartInk {
  static let navy = UIColor(red: 0.023, green: 0.054, blue: 0.106, alpha: 1)
  static let teal = UIColor(red: 0.046, green: 0.27, blue: 0.32, alpha: 1)
  static let paper = UIColor(red: 1, green: 0.974, blue: 0.902, alpha: 1)
  static let mint = UIColor(red: 0.60, green: 0.93, blue: 0.85, alpha: 1)
  static let gold = UIColor(red: 1, green: 0.813, blue: 0.30, alpha: 1)
  static let red = UIColor(red: 0.82, green: 0.038, blue: 0.155, alpha: 1)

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
    label.font = font
    label.textColor = color
    label.textAlignment = alignment
    label.adjustsFontSizeToFitWidth = true
    label.minimumScaleFactor = 0.63
    label.baselineAdjustment = .alignCenters
    return label
  }

  static func symbol(_ name: String, _ size: CGFloat) -> UIImage? {
    UIImage(
      systemName: name,
      withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .bold))
  }

  static func price(_ amount: Int) -> String {
    "₽" + amount.formatted(.number.locale(Locale(identifier: "en_US")))
  }

  static func wash(_ c: CGContext, _ rect: CGRect, _ from: UIColor, _ to: UIColor) {
    guard
      let gradient = CGGradient(
        colorsSpace: nil, colors: [from.cgColor, to.cgColor] as CFArray,
        locations: nil)
    else { return }
    c.drawLinearGradient(
      gradient, start: rect.origin, end: CGPoint(x: rect.midX, y: rect.maxY),
      options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
  }

  static func swipe(_ c: CGContext, _ rect: CGRect, focused: Bool) {
    let w = rect.width
    let h = rect.height
    c.saveGState()
    c.translateBy(x: rect.minX, y: rect.minY)
    let path = UIBezierPath()
    path.move(to: CGPoint(x: 9, y: 5))
    path.addQuadCurve(to: CGPoint(x: w - 1, y: 1), controlPoint: CGPoint(x: w * 0.42, y: 0))
    path.addLine(to: CGPoint(x: w - 8, y: h * 0.4))
    path.addLine(to: CGPoint(x: w - 5, y: h * 0.36))
    path.addLine(to: CGPoint(x: w - 12, y: h - 5))
    path.addLine(to: CGPoint(x: 1, y: h - 1))
    path.addLine(to: CGPoint(x: 6, y: h * 0.6))
    path.addLine(to: CGPoint(x: 3, y: h * 0.64))
    path.close()
    path.addClip()
    wash(
      c, CGRect(origin: .zero, size: rect.size),
      focused ? .init(red: 1, green: 0.25, blue: 0.15, alpha: 1) : teal,
      focused ? red : navy)
    if focused {
      let stroke = UIBezierPath()
      stroke.move(to: CGPoint(x: 0, y: h))
      stroke.addLine(to: CGPoint(x: w * 0.82, y: h - 5))
      stroke.addLine(to: CGPoint(x: 0, y: h - 4))
      gold.setFill()
      stroke.fill()
    }
    c.restoreGState()
  }
}

private final class MarketStockRow: UIControl {
  private let art = UIImageView()
  private let name = MartInk.label(MartInk.type(21))
  private let count = MartInk.label(MartInk.digits(15), MartInk.mint, .right)
  private let price = MartInk.label(MartInk.digits(17), MartInk.gold, .right)

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    contentMode = .redraw
    isAccessibilityElement = true
    art.contentMode = .scaleAspectFit
    art.layer.magnificationFilter = .nearest
    art.tintColor = MartInk.paper
    for v in [art, name, count, price] { addSubview(v) }
  }
  required init?(coder: NSCoder) { fatalError() }

  func set(_ item: MarketLine, image: UIImage?, focus: Bool, money: Int) {
    let cancel = item.id == 0
    art.image = image
    name.text = item.name
    count.text = cancel ? nil : String(item.owned)
    price.text = cancel ? nil : MartInk.price(item.price)
    price.textColor = focus ? .white : item.price > money ? .systemOrange : MartInk.gold
    count.textColor = focus ? .white : MartInk.mint
    accessibilityLabel = item.name
    accessibilityIdentifier = item.name
    accessibilityValue = cancel ? nil : "\(item.owned) in Bag, \(MartInk.price(item.price))"
    accessibilityHint = item.detail
    accessibilityTraits = focus ? [.selected, .button] : .button
    if isSelected != focus {
      isSelected = focus
      setNeedsDisplay()
    }
  }

  override var isHighlighted: Bool {
    didSet {
      alpha = isHighlighted ? 0.72 : 1
      if !UIAccessibility.isReduceMotionEnabled {
        transform = isHighlighted ? CGAffineTransform(scaleX: 0.98, y: 0.96) : .identity
      }
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let w = bounds.width
    let h = bounds.height
    let size = min(43, h - 6)
    art.frame = CGRect(x: 12, y: (h - size) / 2, width: size, height: size)
    name.frame = CGRect(
      x: art.frame.maxX + 3, y: 0, width: max(1, w - art.frame.maxX - 137), height: h)
    count.frame = CGRect(x: w - 133, y: 0, width: 42, height: h)
    price.frame = CGRect(x: w - 87, y: 0, width: 71, height: h)
  }

  override func draw(_ rect: CGRect) {
    guard let c = UIGraphicsGetCurrentContext() else { return }
    if isSelected {
      MartInk.swipe(c, bounds, focused: true)
    } else {
      c.setFillColor(MartInk.paper.withAlphaComponent(0.13).cgColor)
      c.fill(CGRect(x: 12, y: bounds.height - 1, width: bounds.width - 24, height: 0.7))
    }
  }
}

// The clerk's balloon also carries the item's description while browsing.
private final class MarketBand: UIButton {
  private let words = MartInk.label(.systemFont(ofSize: 17, weight: .semibold))
  private let arrow = UIImageView(image: MartInk.symbol("chevron.down", 14))
  var advance: (() -> Void)?

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    contentMode = .redraw
    words.numberOfLines = 3
    words.minimumScaleFactor = 0.72
    arrow.tintColor = MartInk.gold
    arrow.contentMode = .scaleAspectFit
    addSubview(words)
    addSubview(arrow)
    accessibilityIdentifier = "Mart dialogue"
  }
  required init?(coder: NSCoder) { fatalError() }

  override func accessibilityActivate() -> Bool {
    guard isUserInteractionEnabled else { return false }
    advance?()
    return true
  }

  func display(_ message: String, waiting: Bool, talking: Bool) {
    words.text = message.replacingOccurrences(of: "\n", with: " ")
    accessibilityLabel = words.text
    isUserInteractionEnabled = talking
    accessibilityTraits = talking ? .button : .staticText
    accessibilityHint = talking ? "Hold to read faster. Tap to continue." : nil
    arrow.isHidden = !waiting
    if !waiting {
      arrow.layer.removeAnimation(forKey: "wait")
    } else if !UIAccessibility.isReduceMotionEnabled && arrow.layer.animation(forKey: "wait") == nil
    {
      let pulse = CABasicAnimation(keyPath: "transform.translation.y")
      pulse.fromValue = -2
      pulse.toValue = 2
      pulse.duration = 0.43
      pulse.autoreverses = true
      pulse.repeatCount = .infinity
      arrow.layer.add(pulse, forKey: "wait")
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    words.frame = CGRect(x: 20, y: 6, width: bounds.width - 51, height: bounds.height - 12)
    words.font = .systemFont(
      ofSize: min(19, max(15, (bounds.height - 14) / 2.7)), weight: .semibold)
    arrow.frame = CGRect(x: bounds.width - 33, y: bounds.midY - 8, width: 16, height: 16)
  }

  override func draw(_ rect: CGRect) {
    if let c = UIGraphicsGetCurrentContext() { MartInk.swipe(c, bounds, focused: false) }
  }
}

// A printed ticket stays in the same place through count, Yes/No and
// receipt. The quantity and charge always come from the buy task itself.
private final class MarketTicket: UIView {
  private let icon = UIImageView()
  private let title = MartInk.label(MartInk.type(24), MartInk.navy)
  private let bag = MartInk.label(MartInk.digits(14), MartInk.teal)
  private let units = MartInk.label(MartInk.digits(16), MartInk.teal, .right)
  private let cost = MartInk.label(MartInk.digits(25), MartInk.navy, .right)

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    contentMode = .redraw
    icon.contentMode = .scaleAspectFit
    icon.layer.magnificationFilter = .nearest
    for v in [icon, title, bag, units, cost] { addSubview(v) }
  }
  required init?(coder: NSCoder) { fatalError() }

  func set(_ item: MarketLine, image: UIImage?, page: MarketPage) {
    icon.image = image
    title.text = item.name
    bag.text = "In Bag  × \(item.owned)"
    let n = page.quantity
    units.text = n > 0 ? "\(MartInk.price(item.price)) × \(n)" : "EACH"
    cost.text = MartInk.price(n > 0 ? page.total : item.price)
    cost.accessibilityLabel = n > 0 ? "Total \(cost.text ?? "")" : cost.text
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let h = bounds.height
    let w = bounds.width
    let y = h / 2
    let size = min(w * 0.20, h - 8, 86)
    icon.frame = CGRect(x: 7, y: y - size / 2, width: size, height: size)
    let split = w * 0.63
    let left = icon.frame.maxX + 2
    title.frame = CGRect(x: left, y: y - 26, width: split - left - 6, height: 29)
    bag.frame = CGRect(x: left, y: y + 1, width: split - left - 6, height: 22)
    units.frame = CGRect(x: split + 5, y: y - 24, width: w - split - 22, height: 20)
    cost.frame = CGRect(x: split + 5, y: y - 6, width: w - split - 22, height: 31)
  }

  override func draw(_ rect: CGRect) {
    guard let c = UIGraphicsGetCurrentContext() else { return }
    let w = bounds.width
    let h = bounds.height
    let split = w * 0.63
    let path = UIBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 3), cornerRadius: 9)
    for y in [CGFloat(3), h - 3] {
      path.append(UIBezierPath(ovalIn: CGRect(x: split - 5, y: y - 5, width: 10, height: 10)))
    }
    path.usesEvenOddFillRule = true
    path.addClip()
    c.setFillColor(MartInk.paper.cgColor)
    c.fill(CGRect(x: 2, y: 3, width: w - 4, height: h - 6))
    c.setFillColor(MartInk.gold.withAlphaComponent(0.38).cgColor)
    c.fill(CGRect(x: split, y: 3, width: w - split - 2, height: h - 6))
    c.setStrokeColor(MartInk.teal.withAlphaComponent(0.48).cgColor)
    c.setLineDash(phase: 0, lengths: [3, 3])
    c.move(to: CGPoint(x: split, y: 10))
    c.addLine(to: CGPoint(x: split, y: h - 10))
    c.strokePath()
  }
}

final class MarketHUD: UIView {
  private let store = UIImageView(image: MartInk.symbol("storefront.fill", 21))
  private let name = MartInk.label(MartInk.type(25))
  private let wallet = MartInk.label(MartInk.digits(20), MartInk.gold, .right)
  private let back = UIButton(type: .system)
  private let headings = ["STOCK", "IN BAG", "PRICE"].map { text in
    let label = MartInk.label(MartInk.type(14), MartInk.mint, .right)
    label.text = text
    return label
  }
  private let scroll = UIScrollView()
  private var lines = [MarketStockRow]()
  private let band = MarketBand()
  private let ticket = MarketTicket()
  private let actions = (0..<3).map { _ in StartRow() }
  private let answers = (0..<2).map { _ in StartRow() }
  private let steps = [-10, -1, 1, 10]
  private let adjustments = (0..<4).map { _ in UIButton(type: .custom) }
  private let amount = MartInk.label(MartInk.digits(16), MartInk.gold, .center)
  private let review = StartRow()
  private let feedback = UIImpactFeedbackGenerator(style: .soft)
  private var pictures = [Int: UIImage]()
  private var space = CGRect.zero
  private var page: MarketPage?
  private weak var menu: MarketMenu?
  private var overField = false

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    contentMode = .redraw
    clipsToBounds = true
    isHidden = true
    store.tintColor = MartInk.gold
    store.contentMode = .scaleAspectFit
    name.text = "POKÉ MART"
    back.setImage(MartInk.symbol("arrow.uturn.backward", 19), for: .normal)
    back.tintColor = MartInk.paper
    back.accessibilityLabel = "Back"
    scroll.indicatorStyle = .white
    headings[0].textAlignment = .left
    for v in [store, name, wallet, back, scroll, ticket, band, amount, review] { addSubview(v) }
    for label in headings { addSubview(label) }
    back.addAction(UIAction { [weak self] _ in self?.request(.back) }, for: .touchUpInside)
    band.advance = { [weak self] in
      self?.menu?.press(true)
      self?.menu?.press(false)
    }
    band.addAction(UIAction { [weak self] _ in self?.menu?.press(true) }, for: .touchDown)
    band.addAction(
      UIAction { [weak self] _ in self?.menu?.press(false) },
      for: [.touchDragExit, .touchCancel, .touchUpOutside, .touchUpInside])
    for (i, button) in actions.enumerated() {
      addSubview(button)
      button.addAction(
        UIAction { [weak self] _ in self?.request(i == 2 ? .back : .counter(i)) }, for: .touchUpInside)
    }
    for (i, button) in answers.enumerated() {
      addSubview(button)
      button.addAction(UIAction { [weak self] _ in self?.request(.answer(i)) }, for: .touchUpInside)
    }
    for (step, button) in zip(steps, adjustments) {
      addSubview(button)
      var style = UIButton.Configuration.filled()
      style.cornerStyle = .capsule
      style.baseBackgroundColor = MartInk.teal
      style.baseForegroundColor = MartInk.paper
      style.contentInsets = .init(top: 3, leading: 0, bottom: 3, trailing: 0)
      style.attributedTitle = AttributedString(
        (step < 0 ? "−" : "+") + String(abs(step)),
        attributes: AttributeContainer([.font: MartInk.digits(16)]))
      button.configuration = style
      button.accessibilityLabel = step < 0 ? "Decrease by \(-step)" : "Increase by \(step)"
      button.addAction(
        UIAction { [weak self] _ in self?.request(.adjust(step)) }, for: .touchUpInside)
    }
    review.configure(title: "Review", symbol: "cart.fill", selected: true)
    review.addAction(UIAction { [weak self] _ in self?.request(.review) }, for: .touchUpInside)
  }
  required init?(coder: NSCoder) { fatalError() }

  private func request(_ request: MarketMenu.Request) {
    guard menu?.page?.ready == true else { return }
    feedback.impactOccurred(intensity: 0.5)
    menu?.select(request)
  }

  func arrange(_ layout: Layout, available: CGRect) {
    frame = layout.mode == .field ? available : layout.screen
    space = available.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: 8, dy: 3)
    if space.width > 600 { space = space.insetBy(dx: (space.width - 600) / 2, dy: 0) }
    setNeedsLayout()
    setNeedsDisplay()
  }

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    if !overField { return super.point(inside: point, with: event) }
    return subviews.contains {
      !$0.isHidden && $0.isUserInteractionEnabled && $0.frame.contains(point)
    }
  }

  override func draw(_ rect: CGRect) {
    guard let c = UIGraphicsGetCurrentContext(), !space.isEmpty else { return }
    if !overField {
      MartInk.wash(c, bounds, MartInk.teal, MartInk.navy)
      // Oversize enamel shop insignia, printed behind the stock.
      let radius = min(bounds.width, bounds.height) * 0.43
      c.saveGState()
      c.translateBy(x: bounds.maxX - radius * 0.3, y: bounds.midY)
      c.rotate(by: -0.32)
      c.setStrokeColor(MartInk.mint.withAlphaComponent(0.042).cgColor)
      c.setLineWidth(radius * 0.12)
      for r in [radius, radius * 0.32] {
        c.strokeEllipse(in: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
      }
      for side in [CGFloat(-1), 1] {
        c.move(to: CGPoint(x: side * radius * 0.32, y: 0))
        c.addLine(to: CGPoint(x: side * radius, y: 0))
      }
      c.strokePath()
      c.restoreGState()
    }
    let sign = CGRect(x: space.minX, y: space.minY, width: space.width, height: 46)
    MartInk.swipe(c, sign, focused: false)
    c.setStrokeColor(MartInk.gold.cgColor)
    c.setLineWidth(2)
    c.move(to: CGPoint(x: sign.minX + 10, y: sign.maxY - 1))
    c.addLine(to: CGPoint(x: sign.minX + 113, y: sign.maxY - 4))
    c.strokePath()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let page, !space.isEmpty else { return }
    let x = space.minX
    let top = space.minY
    let w = space.width
    let bottom = space.maxY
    store.frame = CGRect(x: x + 14, y: top + 11, width: 23, height: 23)
    back.frame = CGRect(x: space.maxX - 48, y: top, width: 46, height: 44)
    let right = back.isHidden ? space.maxX - 18 : back.frame.minX
    let walletWidth = min(130, w * 0.38)
    wallet.frame = CGRect(x: right - walletWidth, y: top, width: walletWidth, height: 44)
    name.frame = CGRect(x: x + 44, y: top, width: max(1, wallet.frame.minX - x - 46), height: 44)
    let room = space.height - 48
    let bandHeight = min(84, max(56, room * 0.24))
    band.frame = CGRect(x: x, y: bottom - bandHeight, width: w, height: bandHeight)
    if page.atCounter {
      let h = min(60, (room - bandHeight) / 3)
      let width = min(194, w * 0.57)
      for (i, button) in actions.enumerated() {
        button.frame = CGRect(
          x: space.maxX - width, y: band.frame.minY - CGFloat(3 - i) * h,
          width: width, height: h)
      }
    } else if page.mode == MarketBrowse {
      headings[0].frame = CGRect(x: x + 15, y: top + 48, width: w - 155, height: 22)
      headings[1].frame = CGRect(x: space.maxX - 151, y: top + 48, width: 60, height: 22)
      headings[2].frame = CGRect(x: space.maxX - 88, y: top + 48, width: 72, height: 22)
      let previous = scroll.bounds.size
      scroll.frame = CGRect(x: x, y: top + 71, width: w, height: max(1, band.frame.minY - top - 73))
      let h = min(62, max(44, scroll.bounds.height / CGFloat(page.rows.count)))
      for i in page.rows.indices {
        lines[i].frame = CGRect(x: 0, y: CGFloat(i) * h, width: w, height: h)
      }
      scroll.contentSize = CGSize(width: w, height: h * CGFloat(page.rows.count))
      if previous != scroll.bounds.size {
        scroll.scrollRectToVisible(lines[page.cursor].frame, animated: false)
      }
    } else {
      let buttonHeight = min(60, max(44, room * 0.22))
      let gap = min(14, max(2, (room - buttonHeight - bandHeight - 66) / 5))
      let height = min(123, room - bandHeight - buttonHeight - 2 * gap)
      let y = top + 48 + (room - height - bandHeight - buttonHeight) / 2 - gap
      ticket.frame = CGRect(x: x, y: y, width: w, height: height)
      band.frame.origin.y = ticket.frame.maxY + gap
      let controlsY = band.frame.maxY + gap
      // Leave a full 44 pt touch surface even on the narrow portrait deck.
      // The ticket also shows the multiplier if there's no room for the limit.
      let meter: CGFloat = w >= 358 ? min(96, w * 0.19) : 0
      let step = min(78, max(46, (w - 124 - meter) / 4))
      for (i, button) in adjustments.enumerated() {
        button.frame = CGRect(
          x: x + step * CGFloat(i) + (i >= 2 ? meter : 0),
          y: controlsY + (buttonHeight - 44) / 2,
          width: step - 2, height: 44)
      }
      amount.isHidden = page.mode != MarketQuantity || meter == 0
      amount.frame = CGRect(x: x + step * 2, y: controlsY, width: meter, height: buttonHeight)
      review.frame = CGRect(
        x: x + step * 4 + meter, y: controlsY,
        width: w - step * 4 - meter, height: buttonHeight)
      for (i, button) in answers.enumerated() {
        button.frame = CGRect(
          x: x + CGFloat(i) * w / 2, y: controlsY, width: w / 2, height: buttonHeight)
      }
    }
  }

  private func image(_ id: Int) -> UIImage? {
    if id == 0 { return MartInk.symbol("arrow.uturn.backward", 18) }
    if let image = pictures[id] { return image }
    guard let data = menu?.icons[id], let provider = CGDataProvider(data: data as CFData),
      let cg = CGImage(
        width: 24, height: 24, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: 96, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { return nil }
    let image = UIImage(cgImage: cg)
    pictures[id] = image
    return image
  }

  func update(_ model: MarketMenu?, field: Bool) {
    menu = model
    guard let next = model?.page else {
      page = nil
      isHidden = true
      return
    }
    let prior = page
    let transparent = field && next.atCounter
    guard next != prior || transparent != overField else { return }
    if transparent != overField { setNeedsDisplay() }
    overField = transparent
    isHidden = false
    page = next
    let list = next.mode == MarketBrowse
    let quantity = next.mode == MarketQuantity
      let leaving = next.returnStep > 0
      back.isHidden = leaving || next.talking || next.mode == MarketCounter
      scroll.isUserInteractionEnabled = !leaving
      let step = UIAccessibility.isReduceMotionEnabled ? 0 : CGFloat(next.returnStep)
      scroll.layer.sublayerTransform = CATransform3DMakeTranslation(0, -4 * step, 0)
      scroll.alpha = 1 - 0.1 * step
    wallet.text = MartInk.price(next.money)
    wallet.accessibilityLabel = "Money \(MartInk.price(next.money))"
    band.display(
      list ? next.selected?.detail ?? "" : next.message,
      waiting: next.waiting, talking: next.talking && next.ready)
    scroll.isHidden = !list
    headings.forEach { $0.isHidden = !list }
    ticket.isHidden = next.atCounter || list
    if !ticket.isHidden, let item = next.selected {
      ticket.set(item, image: image(item.id), page: next)
    }
    for button in adjustments { button.isHidden = !quantity }
    review.isHidden = !quantity
    if quantity {
      amount.text = "\(next.quantity) / \(next.limit)"
      amount.accessibilityLabel = "Quantity \(next.quantity) of \(next.limit)"
    } else {
      amount.isHidden = true
    }
    for (i, button) in actions.enumerated() {
      button.isHidden = next.mode != MarketCounter
      if button.isHidden { continue }
      button.configure(
        title: ["Buy", "Sell", "Quit"][i],
        symbol: ["cart.fill", "tag.fill", "arrow.uturn.backward"][i],
        selected: next.cursor == i)
    }
    for (i, button) in answers.enumerated() {
      button.isHidden = next.mode != MarketConfirm
      if button.isHidden { continue }
      button.configure(
        title: i == 0 ? "Yes" : "No", symbol: i == 0 ? "checkmark" : "xmark",
        selected: next.choice == i)
    }
    if list {
      while lines.count < next.rows.count {
        let line = MarketStockRow()
        let index = lines.count
        line.addAction(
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
        scroll.addSubview(line)
        lines.append(line)
      }
      for (i, line) in lines.enumerated() {
        line.isHidden = !next.rows.indices.contains(i)
        if line.isHidden { continue }
        let row = next.rows[i]
        line.set(row, image: image(row.id), focus: next.cursor == i, money: next.money)
      }
    }
    let change = prior?.mode != next.mode
      if change || prior?.rows.count != next.rows.count || next.returnStep == 1 {
      setNeedsLayout()
      layoutIfNeeded()
    }
    if list && (change || prior?.cursor != next.cursor) {
      scroll.scrollRectToVisible(lines[next.cursor].frame, animated: false)
    }
    if change && !UIAccessibility.isReduceMotionEnabled {
      for (i, button) in (actions + answers + [review]).filter({ !$0.isHidden }).enumerated() {
        button.paint(after: Double(i) * 0.022)
      }
      let lift = CABasicAnimation(keyPath: "transform.translation.y")
      lift.fromValue = 7
      lift.toValue = 0
      lift.duration = 0.18
      lift.timingFunction = CAMediaTimingFunction(name: .easeOut)
      if list { scroll.layer.add(lift, forKey: "stock") }
      if prior?.mode == MarketBrowse && !ticket.isHidden {
        ticket.layer.add(lift, forKey: "ticket")
      }
    }
  }
}
#endif
