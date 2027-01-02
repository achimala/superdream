import CoreGraphics
import Foundation

private func pcString<T>(_ bytes: T) -> String {
  withUnsafeBytes(of: bytes) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

struct PCStack: Equatable {
  let id, stock: Int
  let name: String
}

struct PCItemsPage: Equatable {
  let mode: PCItemsMode
  let operation: PCOperation
  let rows: [PCStack]
  let first, cursor, moving, choice, quantity: Int
  let used, pocket, pocketUsed, pocketSize, bagLimit: Int
  let stored, carried, room: Int
  let important: Bool
  let detail, message: String
  let revision: Int
  var ready: Bool

  var browsing: Bool { mode == PCList || mode == PCMove }
  var depositing: Bool { operation == PCDeposit }
  var selected: PCStack? {
    let i = moving >= 0 ? moving : cursor
    return rows.indices.contains(i) && rows[i].id != 0 ? rows[i] : nil
  }
  var verb: String {
    if mode == PCMove { return "Move" }
    if depositing { return "Deposit" }
    return operation == PCToss ? "Toss" : "Withdraw"
  }
  var storageTitle: String { cartridgeText(emeraldAddress(0x085e_ab41)).capitalized }
  var stackLimit: Int { depositing ? bagLimit : Int(PCStackLimit) }
  var status: String {
    if mode == PCMove { return "Choose an insertion point" }
    if mode == PCEmpty { return message }
    if mode == PCRefusal { return message }
    if mode == PCReceipt {
      if operation == PCToss { return "Tossed ×\(quantity)" }
      return depositing ? "Now in PC  ·  \(stored)" : "Now in Bag  ·  \(carried)"
    }
    if mode == PCConfirm { return "This cannot be undone." }
    guard let item = selected else {
      if rows.count == 1 { return depositing ? "This pocket is empty." : "The PC is empty." }
      return "Return to " + storageTitle + "."
    }
    if depositing && important { return "Important item  ·  Cannot deposit" }
    if operation == PCToss { return "In PC  ·  \(stored)     Stack limit  ·  \(stackLimit)" }
    if room < (mode == PCQuantity ? quantity : item.stock) {
      let destination = depositing ? "PC" : "Bag"
      return room == 0 ? "No room in \(destination)" : "Space in \(destination)  ·  \(room) more"
    }
    return "PC  \(stored)    Bag  \(carried)    \(depositing ? "Bag" : "PC") stack  ≤ \(stackLimit)"
  }
}

final class PCItems {
  enum Request {
    case pocket(Int)
    case focus(Int)
    case row(Int)
    case move
    case adjust(Int)
    case amount(Int)
    case accept
    case confirm(PCItemsPage)
    case back

    // The ticket is visible before the selecting key has lifted. Queue
    // harmless edits and dismissal, never an early transfer or toss.
    func canQueue(on page: PCItemsPage) -> Bool {
      if page.ready { return true }
      switch self {
      case .back: return true
      case .adjust, .amount: return page.mode == PCQuantity
      case .accept: return page.mode == PCRefusal
      default: return false
      }
    }
  }

  private(set) var page: PCItemsPage?
  private(set) var icons = [Int: Data]()
  private var stacks = [PCItemStack](repeating: PCItemStack(), count: Int(PCRows))
  private var request: Request?
  private var revision = 0, remaining = 0
  private var release = false
  var quantityTarget: Int? {
    if case .amount(let n) = request { return n }
    return nil
  }

  func reset() {
    page = nil
    request = nil
    release = false
    if !icons.isEmpty { icons.removeAll(keepingCapacity: true) }
  }

  private func remember(_ id: Int) {
    guard id > 0, icons[id] == nil else { return }
    var pixels = [UInt32](repeating: 0, count: 576)
    if pcItemsIcon(Int32(id), &pixels) {
      icons[id] = pixels.withUnsafeBytes { Data($0) }
    }
  }

  func sample() {
    var s = PCItemsState()
    guard pcItemsRead(&s, &stacks) else {
      reset()
      return
    }
    if s.mode == PCFlip || s.mode == PCBusy {
      page?.ready = false
      if s.mode == PCFlip {
        switch request {
        case .pocket, .back: return
        default: break
        }
      }
      request = nil
      return
    }
    let rows: [PCStack]
    if let old = page, old.rows.count == Int(s.count), old.operation == s.operation,
      !old.depositing || old.pocket == Int(s.pocket),
      old.rows.indices.allSatisfy({
        old.rows[$0].id == stacks[$0].id && old.rows[$0].stock == stacks[$0].stock
      })
    {
      rows = old.rows
    } else {
      rows = stacks.prefix(Int(s.count)).map {
        remember(Int($0.id))
        return PCStack(id: Int($0.id), stock: Int($0.stock), name: pcString($0.label))
      }
    }
    if s.ready && !rows.isEmpty && s.mode != PCMove { remember(rows[Int(s.cursor)].id) }
    let changed =
      page?.mode != s.mode || page?.operation != s.operation
      || page?.rows != rows || page?.moving != Int(s.moving)
      || (s.operation == PCDeposit && page?.pocket != Int(s.pocket))
    if changed {
      revision += 1
      // Only a pocket request or a direct cancel can survive a pocket flip.
      let flip =
        page?.mode == PCList && page?.depositing == true
        && s.mode == PCList && s.operation == PCDeposit && page?.pocket != Int(s.pocket)
      switch request {
      case .pocket, .back: if !flip { request = nil }
      default: request = nil
      }
    }
    page = PCItemsPage(
      mode: s.mode, operation: s.operation, rows: rows, first: Int(s.first), cursor: Int(s.cursor),
      moving: Int(s.moving), choice: Int(s.choice), quantity: Int(s.quantity),
      used: Int(s.used), pocket: Int(s.pocket), pocketUsed: Int(s.pocketUsed),
      pocketSize: Int(s.pocketSize), bagLimit: Int(s.bagLimit),
      stored: Int(s.stored), carried: Int(s.carried), room: Int(s.room), important: s.important,
      detail: pcString(s.detail), message: pcString(s.message), revision: revision,
      ready: s.ready && !changed)
  }

  func select(_ intent: Request) {
    guard let p = page, intent.canQueue(on: p) else { return }
    if case .back = intent {
      // B replaces unfinished cursor travel even during a neutral step.
      request = .back
      remaining = 90
      return
    }
    // Do not let a second finger submit an intermediate quantity or a
    // different row while the first touch is still moving the cursor.
    switch request {
    case .amount(let n) where p.quantity != n: return
    case .focus(let i) where p.cursor != i: return
    case .pocket(let i) where p.pocket != i: return
    case .row, .move, .confirm, .back, .accept, .adjust: return
    default: break
    }
    switch intent {
    case .focus(let i), .row(let i):
      guard p.browsing && p.rows.indices.contains(i) else { return }
    case .move:
      guard p.mode == PCList && !p.depositing && p.selected != nil else { return }
    case .pocket(let i):
      guard p.mode == PCList && p.depositing && (0..<5).contains(i) else { return }
    case .adjust(let n):
      guard p.mode == PCQuantity && [-10, -1, 1, 10].contains(n) else { return }
    case .amount(let n):
      guard p.mode == PCQuantity, let item = p.selected, (1...item.stock).contains(n) else {
        return
      }
    case .accept:
      guard [PCQuantity, PCReceipt, PCRefusal, PCEmpty].contains(p.mode) else { return }
    case .confirm(let original):
      guard p.mode == PCConfirm && original == p else { return }
    case .back: break
    }
    request = intent
    remaining = 480
  }

  // Only the core changes the cursor and amount. Each pulse waits for a new
  // neutral sample. The final A is never bundled with a directional button.
  func input(_ pad: Pad) -> Pad {
    guard let p = page, pad.keys | pad.taps | pad.digital == 0 else {
      request = nil
      release = true
      return pad
    }
    if release {
      release = false
      return pad
    }
    guard let intent = request, remaining > 0 else {
      request = nil
      return pad
    }
    remaining -= 1
    guard p.ready else { return pad }
    func pulse(_ key: Int32, done: Bool = true) -> Pad {
      if done { request = nil }
      var result = pad
      result.taps = key
      release = key != 0
      return result
    }
    switch intent {
    case .back: return pulse(2)
    case .pocket(let i):
      let distance = (i + 5 - p.pocket) % 5
      if distance == 0 { return pulse(0) }
      return pulse(distance <= 2 ? 16 : 32, done: false)
    case .row(let i), .focus(let i):
      guard p.browsing, p.rows.indices.contains(i) else { return pulse(0) }
      if p.cursor != i { return pulse(p.cursor < i ? 128 : 64, done: false) }
      if case .focus = intent { return pulse(0) }
      return pulse(1)
    case .move: return pulse(4)
    case .adjust(let n): return pulse(n == -10 ? 32 : n == 10 ? 16 : n < 0 ? 128 : 64)
    case .amount(let n):
      guard let item = p.selected, p.mode == PCQuantity else { return pulse(0) }
      let delta = n - p.quantity
      if delta == 0 { return pulse(0) }
      if n == item.stock && p.quantity == 1 { return pulse(128, done: false) }
      if n == 1 && p.quantity == item.stock { return pulse(64, done: false) }
      if abs(delta) >= 10 || n == item.stock || n == 1 {
        return pulse(delta > 0 ? 16 : 32, done: false)
      }
      return pulse(delta > 0 ? 64 : 128, done: false)
    case .accept: return pulse(1)
    case .confirm(let original):
      guard p.mode == PCConfirm, original.revision == p.revision, original.rows == p.rows,
        original.cursor == p.cursor, original.quantity == p.quantity, original.message == p.message
      else { return pulse(0) }
      return p.choice == 0 ? pulse(1) : pulse(64, done: false)
    }
  }
}

// All coordinates are inside the unobstructed pane supplied by App.
// A scrolling list keeps even the shortest landscape pane at 44pt per row.
struct PCItemsLayout {
  let header, tabs, list, preview, actions, ticket, steps: CGRect
  var slider: CGRect {
    CGRect(x: ticket.minX + 6, y: ticket.maxY - 44, width: ticket.width - 78, height: 44)
  }
  let side: Bool
  let row: CGFloat

  init(_ space: CGRect, pockets: Bool, rows: Int) {
    let w = min(710, space.width - 16)
    let x = space.midX - w / 2
    let height = min(750, space.height - 6)
    let y = space.midY - height / 2
    header = CGRect(x: x, y: y, width: w, height: min(62, max(44, height * 0.115)))
    tabs = CGRect(x: x, y: header.maxY, width: w, height: pockets ? 44 : 0)
    let controls = min(58, max(44, height * 0.13))
    actions = CGRect(x: x, y: y + height - controls, width: w, height: controls)
    let room = actions.minY - tabs.maxY - 6
    side = w >= 492 && room < 330
    if side {
      let width = floor(w * 0.54)
      list = CGRect(x: x, y: tabs.maxY + 3, width: width, height: room)
      preview = CGRect(x: list.maxX + 6, y: list.minY, width: w - width - 6, height: room)
    } else {
      let minimum = min(room - 49, min(135, max(68, room * 0.31)))
      let listHeight = min(room - minimum - 5, 62 * CGFloat(max(1, rows)))
      let h = room - listHeight - 5
      list = CGRect(x: x, y: tabs.maxY + 3, width: w, height: listHeight)
      preview = CGRect(x: x, y: list.maxY + 5, width: w, height: h)
    }
    let slots = min(CGFloat(max(1, rows)), max(1, floor(list.height / 49)))
    row = min(63, max(44, floor(list.height / slots)))
    let width = min(w, 510)
    let stepHeight = min(58, max(44, height * 0.12))
    steps = CGRect(
      x: space.midX - width / 2, y: actions.minY - stepHeight - 4,
      width: width, height: stepHeight)
    ticket = CGRect(
      x: steps.minX, y: header.maxY + 4, width: width,
      height: steps.minY - header.maxY - 8)
  }

  func cell(_ band: CGRect, _ index: Int, _ count: Int) -> CGRect {
    let width = band.width / CGFloat(count)
    return CGRect(
      x: band.minX + CGFloat(index) * width, y: band.minY,
      width: width, height: band.height)
  }
}

#if canImport(UIKit)
  import UIKit

  private enum ItemInk {
    static let night = UIColor(red: 0.035, green: 0.076, blue: 0.147, alpha: 1)
    static let sea = UIColor(red: 0.049, green: 0.24, blue: 0.30, alpha: 1)
    static let pale = UIColor(red: 1, green: 0.979, blue: 0.904, alpha: 1)
    static let mint = UIColor(red: 0.49, green: 1, blue: 0.86, alpha: 1)
    static let gold = UIColor(red: 1, green: 0.81, blue: 0.27, alpha: 1)
    static let red = UIColor(red: 0.83, green: 0.045, blue: 0.18, alpha: 1)

    static func type(_ size: CGFloat) -> UIFont {
      UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size) ?? .boldSystemFont(ofSize: size)
    }

    @MainActor static func label(_ size: CGFloat, _ color: UIColor = pale) -> UILabel {
      let view = UILabel()
      view.textColor = color
      view.font = type(size)
      view.adjustsFontSizeToFitWidth = true
      view.minimumScaleFactor = 0.62
      view.baselineAdjustment = .alignCenters
      view.isAccessibilityElement = false
      return view
    }

    @MainActor static func plate(_ rect: CGRect, cut: CGFloat) -> UIBezierPath {
      let path = UIBezierPath()
      path.move(to: CGPoint(x: rect.minX + cut, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.maxX - cut, y: rect.maxY))
      path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
      path.close()
      return path
    }

    @MainActor static func bounce(_ view: UIView, distance: CGFloat) {
      guard !UIAccessibility.isReduceMotionEnabled else { return }
      let spring = CASpringAnimation(keyPath: "transform.translation.y")
      spring.fromValue = distance
      spring.toValue = 0
      spring.stiffness = 330
      spring.damping = 19
      spring.duration = spring.settlingDuration
      view.layer.add(spring, forKey: "settle")
    }
  }

  // The touch target includes the space between the angled edges.
  private final class PCItemKey: UIControl {
    let title = ItemInk.label(19)
    var action: (() -> Void)?
    var fill = ItemInk.sea
    var accent = false

    override init(frame: CGRect) {
      super.init(frame: frame)
      isAccessibilityElement = true
      accessibilityTraits = .button
      backgroundColor = .clear
      contentMode = .redraw
      title.textAlignment = .center
      addSubview(title)
      addAction(UIAction { [weak self] _ in self?.action?() }, for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(
      _ text: String, color: UIColor = ItemInk.sea, ink: UIColor = ItemInk.pale,
      selected: Bool = false
    ) {
      fill = color
      title.text = text
      title.textColor = ink
      accent = selected
      accessibilityIdentifier = "PC Items " + text
      accessibilityLabel = text
      accessibilityTraits = selected ? [.button, .selected] : .button
      setNeedsDisplay()
    }

    override func accessibilityActivate() -> Bool {
      guard isEnabled, let action else { return false }
      action()
      return true
    }

    override var isHighlighted: Bool {
      didSet { alpha = isHighlighted ? 0.67 : 1 }
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      title.frame = bounds.insetBy(dx: bounds.width < 80 ? 5 : 10, dy: 3)
    }

    override func draw(_ rect: CGRect) {
      let r = bounds.insetBy(dx: 1, dy: 3)
      let cut: CGFloat = r.width < 80 ? 5 : 9
      let shape = ItemInk.plate(r, cut: cut)
      fill.setFill()
      shape.fill()
      (accent ? ItemInk.gold : ItemInk.mint.withAlphaComponent(0.26)).setStroke()
      shape.lineWidth = accent ? 2 : 0.8
      shape.stroke()
    }
  }

  private final class PCStackTray: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool { true }
  }

  private final class PCItemRow: UIControl {
    let icon = UIImageView()
    let number = ItemInk.label(14, ItemInk.mint)
    let name = ItemInk.label(21)
    let stock = ItemInk.label(17)
    var choose: (() -> Void)?
    private var carried = false

    override init(frame: CGRect) {
      super.init(frame: frame)
      isAccessibilityElement = true
      backgroundColor = .clear
      contentMode = .redraw
      icon.contentMode = .scaleAspectFit
      icon.layer.magnificationFilter = .nearest
      icon.tintColor = ItemInk.pale
      stock.font = .monospacedDigitSystemFont(ofSize: 16, weight: .heavy)
      stock.textAlignment = .right
      for view in [number, icon, name, stock] { addSubview(view) }
      addAction(UIAction { [weak self] _ in self?.choose?() }, for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func accessibilityActivate() -> Bool {
      guard isEnabled, let choose else { return false }
      choose()
      return true
    }

    func show(_ item: PCStack, index: Int, panel: PCItemsPage, image: UIImage?) {
      let active = index == panel.cursor
      let arriving = active && !isSelected
      let close = item.id == 0
      isSelected = active
      carried = index == panel.moving
      number.text = carried ? "◆" : close ? "" : String(format: "%02d", index + 1)
      number.textColor = active || carried ? ItemInk.gold : ItemInk.mint
      name.text = panel.mode == PCMove && close ? "MOVE TO END" : item.name
      icon.image =
        close
        ? UIImage(
          systemName: panel.mode == PCMove
            ? "arrow.down.to.line" : "arrow.uturn.backward.circle") : image
      stock.text = close ? "" : "×\(item.stock)"
      stock.textColor = item.stock == panel.stackLimit ? ItemInk.gold : ItemInk.pale
      accessibilityIdentifier = "PC Stack \(index+1)"
      accessibilityTraits = active ? [.selected, .button] : .button
      if panel.mode == PCMove {
        accessibilityLabel = close ? "Move to end" : "Insert before \(item.name), slot \(index+1)"
        accessibilityValue = carried ? "Moving this stack" : nil
      } else {
        accessibilityLabel = name.text
        accessibilityValue = close ? nil : "Slot \(index+1), \(item.stock) of \(panel.stackLimit)"
      }
      if arriving { ItemInk.bounce(icon, distance: 5) }
      setNeedsDisplay()
    }

    override var isHighlighted: Bool {
      didSet { alpha = isHighlighted ? 0.65 : 1 }
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let h = bounds.height
      let w = bounds.width
      let edge = min(h - 9, 44)
      number.frame = CGRect(x: 15, y: 0, width: 24, height: h)
      icon.frame = CGRect(x: 37, y: (h - edge) / 2, width: edge, height: edge)
      name.font = ItemInk.type(min(24, h * 0.45))
      name.frame = CGRect(x: icon.frame.maxX + 8, y: 0, width: w - icon.frame.maxX - 82, height: h)
      stock.frame = CGRect(x: w - 74, y: 0, width: 57, height: h)
    }

    override func draw(_ rect: CGRect) {
      let r = bounds.insetBy(dx: 2, dy: 2.5)
      let shape = ItemInk.plate(r, cut: 9)
      (isSelected ? ItemInk.red : ItemInk.sea.withAlphaComponent(0.89)).setFill()
      shape.fill()
      if carried || isSelected {
        ItemInk.gold.setStroke()
        shape.lineWidth = carried ? 2 : 1
        shape.stroke()
        ItemInk.gold.setFill()
        ItemInk.plate(CGRect(x: 2, y: r.minY, width: 14, height: r.height), cut: 9).fill()
      }
    }
  }

  // A live count and a tick per physical PC slot, grouped in fives.
  private final class PCUsage: UIView {
    private let count = ItemInk.label(15)
    private var used = 0
    override init(frame: CGRect) {
      super.init(frame: frame)
      isAccessibilityElement = true
      backgroundColor = .clear
      contentMode = .redraw
      count.textAlignment = .right
      count.font = .monospacedDigitSystemFont(ofSize: 13, weight: .bold)
      addSubview(count)
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ page: PCItemsPage) {
      used = page.used
      count.text = "PC   \(used) / \(PCSlots)"
      accessibilityLabel = "PC storage, \(used) of \(PCSlots) slots used"
      if page.depositing {
        accessibilityValue = "Bag pocket, \(page.pocketUsed) of \(page.pocketSize) slots used"
      } else {
        accessibilityValue = nil
      }
      setNeedsDisplay()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      count.frame = CGRect(x: 0, y: bounds.midY - 15, width: bounds.width, height: 20)
    }

    override func draw(_ rect: CGRect) {
      let dx = bounds.width / CGFloat(PCSlots)
      for i in 0..<Int(PCSlots) {
        let color =
          i < used
          ? (used == PCSlots ? ItemInk.gold : ItemInk.mint)
          : ItemInk.mint.withAlphaComponent(0.2)
        color.setFill()
        UIRectFill(
          CGRect(
            x: CGFloat(i) * dx, y: bounds.midY + 8,
            width: dx * (i % 5 == 4 ? 0.42 : 0.83), height: 5))
      }
    }
  }

  // The receipt shows the credited inventory, never a predicted balance.
  private final class PCItemDetail: UIView {
    private let icon = UIImageView()
    private let headline = ItemInk.label(24, ItemInk.night)
    private let text = ItemInk.label(17, ItemInk.sea)
    private let status = ItemInk.label(15, ItemInk.mint)
    private var page: PCItemsPage?
    private var well = CGRect.zero
    private var strip = CGRect.zero
    var adjust: ((Int) -> Void)?

    override init(frame: CGRect) {
      super.init(frame: frame)
      isAccessibilityElement = true
      backgroundColor = .clear
      contentMode = .redraw
      icon.contentMode = .scaleAspectFit
      icon.layer.magnificationFilter = .nearest
      icon.tintColor = ItemInk.sea
      icon.layer.shadowColor = ItemInk.night.cgColor
      icon.layer.shadowOpacity = 0.20
      icon.layer.shadowOffset = CGSize(width: 0, height: 3)
      icon.layer.shadowRadius = 2
      text.numberOfLines = 0
      status.textAlignment = .center
      for view in [icon, headline, text, status] { addSubview(view) }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func accessibilityIncrement() { adjust?(1) }
    override func accessibilityDecrement() { adjust?(-1) }

    func show(_ p: PCItemsPage, icon image: UIImage?) {
      let changed = page?.selected?.id != p.selected?.id || page?.mode != p.mode
      let counted = p.mode == PCQuantity && page?.quantity != p.quantity
      page = p
      let item = p.selected
      icon.image = item == nil ? UIImage(systemName: "externaldrive.fill") : image
      headline.text = item?.name ?? (p.depositing ? "BAG" : cartridgeText(emeraldAddress(0x085e_ab41)))
      text.text = p.message
      status.text = p.status
      status.textColor = p.mode == PCConfirm || p.important ? ItemInk.gold : ItemInk.mint
      accessibilityTraits = .staticText
      accessibilityValue = nil
      switch p.mode {
      case PCList:
        text.text = p.detail.isEmpty ? p.status : p.detail
        if item == nil { status.text = p.depositing ? "BAG   →   PC" : cartridgeText(emeraldAddress(0x085e_ab41)) }
      case PCQuantity:
        headline.text = "\(p.quantity) / \(item?.stock ?? 0)"
        accessibilityTraits = .adjustable
        accessibilityValue = "\(p.quantity) of \(item?.stock ?? 0)"
      case PCReceipt: headline.text = p.operation == PCToss ? "TOSSED" : "TRANSFER COMPLETE"
      case PCRefusal:
        headline.text = item?.name
        status.text = "NO ITEMS MOVED"
      case PCEmpty: status.text = "0 / \(PCSlots) SLOTS"
      default: break
      }
      accessibilityLabel = [p.mode == PCQuantity ? nil : headline.text, text.text, status.text]
        .compactMap { $0 }.joined(separator: ". ")
      if changed { ItemInk.bounce(icon, distance: p.mode == PCReceipt ? -18 : 9) }
      if counted { ItemInk.bounce(headline, distance: 4) }
      setNeedsLayout()
      setNeedsDisplay()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      guard let p = page else { return }
      let w = bounds.width
      let h = bounds.height
      let foot = min(38, max(21, h * 0.18))
      strip = CGRect(x: 0, y: h - foot, width: w, height: foot)
      status.frame = strip.insetBy(dx: 7, dy: 1)
      status.font = .monospacedDigitSystemFont(ofSize: min(16, foot * 0.58), weight: .bold)
      let body = h - foot
      let vertical = body >= 186 || (w < 275 && body >= 166)
      let margin: CGFloat = vertical ? 12 : 9
      let size = vertical ? min(144, body * 0.48) : min(85, min(w * 0.24, body - 7))
      let left = vertical ? (w - size) / 2 : margin
      well = CGRect(x: left, y: vertical ? 6 : (body - size) / 2, width: size, height: size)
      icon.frame = well.insetBy(dx: size * 0.1, dy: size * 0.1)
      let x = vertical ? margin : well.maxX + 10
      let y = vertical ? well.maxY + 2 : 2
      let width = w - x - margin
      let available = body - y - 3
      let compact = p.browsing && (available < 70 || (width < 225 && available < 99))
      let titleHeight = compact ? 0 : min(available * 0.50, p.mode == PCQuantity ? 73 : 44)
      headline.frame = CGRect(x: x, y: y, width: width, height: titleHeight)
      headline.isHidden = compact
      headline.textAlignment = vertical ? .center : .left
      headline.textColor = p.mode == PCConfirm || p.mode == PCRefusal ? ItemInk.red : ItemInk.night
      headline.font =
        p.mode == PCQuantity
        ? .monospacedDigitSystemFont(ofSize: titleHeight * 0.78, weight: .black)
        : ItemInk.type(max(12, min(33, titleHeight * 0.83)))
      text.textAlignment = vertical ? .center : .left
      text.frame = CGRect(x: x, y: y + titleHeight, width: width, height: available - titleHeight)
      // Reserve enough lines for the longest cartridge descriptions in a
      // short landscape pane, including the larger accessibility font sizes.
      let scaled = UIFontMetrics(forTextStyle: .body).scaledValue(for: 16)
      var fontSize = min(22, scaled, max(12, text.frame.height * 0.44))
      while true {
        text.font = .systemFont(ofSize: fontSize, weight: .semibold)
        let fit = text.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        if fit.height <= text.frame.height || fontSize <= 11 { break }
        fontSize = max(11, fontSize - 1)
      }
    }

    override func draw(_ rect: CGRect) {
      guard let p = page, let c = UIGraphicsGetCurrentContext() else { return }
      let shape = UIBezierPath(roundedRect: bounds, cornerRadius: 13)
      shape.addClip()
      ItemInk.pale.setFill()
      shape.fill()
      let center = CGPoint(x: well.midX, y: well.midY)
      let warning = p.mode == PCConfirm || p.mode == PCRefusal
      let color = warning ? ItemInk.red : ItemInk.sea
      c.saveGState()
      c.translateBy(x: center.x, y: center.y)
      c.setStrokeColor(color.withAlphaComponent(0.055).cgColor)
      c.setLineWidth(2)
      for _ in 0..<36 {
        c.strokeLineSegments(between: [
          CGPoint(x: well.width * 0.48, y: 0),
          CGPoint(x: well.width * 0.67, y: 0),
        ])
        c.rotate(by: .pi / 18)
      }
      c.restoreGState()
      color.withAlphaComponent(0.10).setFill()
      UIBezierPath(ovalIn: well).fill()
      if p.mode == PCQuantity, let item = p.selected {
        let arc = UIBezierPath(
          arcCenter: center, radius: well.width / 2 - 2, startAngle: -.pi / 2,
          endAngle: -.pi / 2 + .pi * 2 * CGFloat(p.quantity) / CGFloat(item.stock), clockwise: true)
        arc.lineWidth = 3
        arc.lineCapStyle = .round
        ItemInk.red.setStroke()
        arc.stroke()
      }
      ItemInk.sea.setFill()
      UIRectFill(strip)
      ItemInk.gold.setFill()
      ItemInk.plate(CGRect(x: 0, y: strip.minY, width: 9, height: strip.height), cut: 5).fill()
    }
  }

  // A brief tap cannot discard anything. The hold and the named accessibility
  // action both bind to the prompt as it was shown, including the exact stack.
  private final class PCTossKey: UIControl {
    private let title = ItemInk.label(20)
    private let progress = CALayer()
    private let hold = UILongPressGestureRecognizer()
    private var candidate: PCItemsPage?
    private var shown: PCItemsPage?
    var send: ((PCItemsPage) -> Void)?

    override init(frame: CGRect) {
      super.init(frame: frame)
      isAccessibilityElement = true
      accessibilityIdentifier = "PC Hold to toss"
      accessibilityHint = "Use the Confirm toss action to discard these items."
      backgroundColor = .clear
      contentMode = .redraw
      title.textAlignment = .center
      title.text = "YES  ·  HOLD TO TOSS"
      progress.backgroundColor = ItemInk.gold.cgColor
      layer.addSublayer(progress)
      addSubview(title)
      hold.minimumPressDuration = 1.1
      hold.cancelsTouchesInView = false
      hold.allowableMovement = 14
      hold.addTarget(self, action: #selector(finish(_:)))
      addGestureRecognizer(hold)
      addAction(UIAction { [weak self] _ in self?.begin() }, for: .touchDown)
      addAction(
        UIAction { [weak self] _ in self?.cancel() },
        for: [.touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ page: PCItemsPage?) {
      cancel()
      shown = page
      isHidden = page == nil
      hold.isEnabled = page?.ready == true
      accessibilityCustomActions = nil
      guard let p = page, let item = p.selected else { return }
      accessibilityTraits = p.choice == 0 ? [.button, .selected] : .button
      accessibilityLabel = "Yes, toss \(p.quantity) \(item.name)"
      if p.ready {
        accessibilityCustomActions = [
          UIAccessibilityCustomAction(name: "Confirm toss of \(p.quantity) \(item.name)") {
            [weak self] _ in
            guard let self, self.shown == p else { return false }
            self.send?(p)
            return true
          }
        ]
      }
      setNeedsDisplay()
    }

    private func begin() {
      guard let shown, shown.ready else { return }
      candidate = shown
      let animation = CABasicAnimation(keyPath: "transform.scale.x")
      animation.fromValue = 0
      animation.toValue = 1
      animation.duration = hold.minimumPressDuration
      animation.fillMode = .forwards
      animation.isRemovedOnCompletion = false
      progress.isHidden = false
      progress.add(animation, forKey: "hold")
    }

    private func cancel() {
      candidate = nil
      progress.removeAnimation(forKey: "hold")
      progress.isHidden = true
    }

    @objc private func finish(_ gesture: UILongPressGestureRecognizer) {
      defer { cancel() }
      guard gesture.state == .began, let original = candidate, shown == original,
        bounds.contains(gesture.location(in: self))
      else { return }
      send?(original)
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      title.frame = bounds.insetBy(dx: 10, dy: 3)
      progress.frame = CGRect(x: 9, y: bounds.maxY - 8, width: bounds.width - 21, height: 4)
    }

    override func draw(_ rect: CGRect) {
      let plate = ItemInk.plate(bounds.insetBy(dx: 2, dy: 3), cut: 9)
      ItemInk.red.setFill()
      plate.fill()
      if shown?.choice == 0 {
        ItemInk.gold.setStroke()
        plate.lineWidth = 2
        plate.stroke()
      }
    }
  }

  final class PCItemsHUD: UIView {
    private weak var model: PCItems?
    private var shown: PCItemsPage?
    private var space = CGRect.zero
    private let heading = ItemInk.label(28)
    private let back = UIButton(type: .system)
    private let usage = PCUsage()
    private let tray = PCStackTray()
    private var rows: [PCItemRow] = []
    private let preview = PCItemDetail()
    private let primary = PCItemKey(), secondary = PCItemKey()
    private let toss = PCTossKey()
    private let pocketNames = ["Items", "Balls", "TM / HM", "Berries", "Key"]
    private let tabs = (0..<5).map { _ in PCItemKey() }
    private let steps = (0..<6).map { _ in PCItemKey() }
    private let slider = UISlider()
    private let target = ItemInk.label(17, ItemInk.gold)
    private let feedback = UISelectionFeedbackGenerator()
    private var images = [Int: UIImage]()
    private var reveal = false

    override init(frame: CGRect) {
      super.init(frame: frame)
      isHidden = true
      clipsToBounds = true
      backgroundColor = ItemInk.night
      contentMode = .redraw
      heading.isAccessibilityElement = true
      heading.accessibilityTraits = .header
      back.setImage(
        UIImage(
          systemName: "arrow.uturn.backward.circle.fill",
          withConfiguration: UIImage.SymbolConfiguration(pointSize: 27, weight: .bold)),
        for: .normal)
      back.tintColor = ItemInk.pale
      back.accessibilityIdentifier = "PC Items Back"
      back.addAction(UIAction { [weak self] _ in self?.send(.back) }, for: .touchUpInside)
      tray.indicatorStyle = .white
      tray.contentInsetAdjustmentBehavior = .never
      tray.delaysContentTouches = false
      tray.canCancelContentTouches = true
      for view in [back, heading, usage] { addSubview(view) }
      for (i, tab) in tabs.enumerated() {
        addSubview(tab)
        tab.title.font = ItemInk.type(17)
        tab.action = { [weak self] in self?.send(.pocket(i)) }
      }
      addSubview(tray)
      addSubview(preview)
      preview.adjust = { [weak self] n in self?.send(.adjust(n)) }
      addSubview(slider)
      addSubview(target)
      slider.minimumValue = 1
      slider.minimumTrackTintColor = ItemInk.mint
      slider.maximumTrackTintColor = ItemInk.sea
      slider.thumbTintColor = ItemInk.gold
      slider.isContinuous = false
      slider.accessibilityLabel = "Target quantity"
      slider.accessibilityHint = "Adjusts the count without confirming the transfer."
      target.textAlignment = .center
      target.font = .monospacedDigitSystemFont(ofSize: 16, weight: .heavy)
      slider.addAction(
        UIAction { [weak self] _ in
          guard let self else { return }
          self.target.text = "→ \(Int(self.slider.value.rounded()))"
        }, for: [.touchDragInside, .touchDragOutside])
      slider.addAction(
        UIAction { [weak self] _ in
          guard let self else { return }
          self.send(.amount(Int(self.slider.value.rounded())))
        }, for: .valueChanged)
      let labels = ["1", "−10", "−1", "+1", "+10", "ALL"]
      for (i, button) in steps.enumerated() {
        addSubview(button)
        button.set(labels[i], ink: i == 0 || i == 5 ? ItemInk.gold : ItemInk.pale)
        button.title.font = .monospacedDigitSystemFont(ofSize: 16, weight: .heavy)
        button.action = { [weak self] in
          guard let self, let stock = self.shown?.selected?.stock else { return }
          switch i {
          case 0: self.send(.amount(1))
          case 5: self.send(.amount(stock))
          default: self.send(.adjust([-10, -1, 1, 10][i - 1]))
          }
        }
      }
      steps[0].accessibilityLabel = "Set quantity to one"
      steps[5].accessibilityLabel = "Select entire stack"
      for view in [secondary, primary, toss] { addSubview(view) }
      primary.action = { [weak self] in self?.activate() }
      secondary.action = { [weak self] in
        guard let self else { return }
        self.send(self.shown?.mode == PCList ? .move : .back)
      }
      toss.send = { [weak self] original in self?.send(.confirm(original)) }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func accessibilityPerformEscape() -> Bool {
      guard shown != nil else { return false }
      send(.back)
      return true
    }

    private func send(_ request: PCItems.Request) {
      guard let model, let shown, model.page == shown, request.canQueue(on: shown) else { return }
      if slider.isTracking {
        if case .amount = request {
          model.select(request)
          return
        }
        guard case .back = request else { return }
        slider.cancelTracking(with: nil)
      }
      feedback.selectionChanged()
      model.select(request)
    }

    private func activate() {
      guard let p = shown else { return }
      if p.mode == PCList && p.selected == nil {
        send(.back)
      } else if p.browsing {
        send(.row(p.cursor))
      } else {
        send(.accept)
      }
    }

    private func image(_ id: Int) -> UIImage? {
      if let image = images[id] { return image }
      guard let pixels = model?.icons[id], pixels.count == 24 * 24 * 4,
        let provider = CGDataProvider(data: pixels as CFData),
        let cg = CGImage(
          width: 24, height: 24, bitsPerComponent: 8, bitsPerPixel: 32,
          bytesPerRow: 96, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
          provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
      else { return nil }
      let image = UIImage(cgImage: cg)
      images[id] = image
      return image
    }

    private func showRows(_ p: PCItemsPage) {
      while rows.count < p.rows.count {
        let row = PCItemRow()
        let i = rows.count
        row.choose = { [weak self] in
          guard let self, let p = self.shown, p.rows.indices.contains(i) else { return }
          if p.mode == PCMove {
            self.send(.row(i))
          } else if p.rows[i].id == 0 {
            self.send(.back)
          } else {
            self.send(.focus(i))
          }
        }
        rows.append(row)
        tray.addSubview(row)
      }
      for (i, row) in rows.enumerated() {
        row.isHidden = !p.rows.indices.contains(i)
        if !row.isHidden {
          row.show(p.rows[i], index: i, panel: p, image: image(p.rows[i].id))
        }
      }
    }

    private func controls(_ p: PCItemsPage) {
      let showTabs = p.depositing && p.mode == PCList
      for (i, tab) in tabs.enumerated() {
        tab.isHidden = !showTabs
        if showTabs {
          let selected = p.pocket == i
          tab.set(
            pocketNames[i], color: selected ? ItemInk.mint : ItemInk.sea,
            ink: selected ? ItemInk.night : ItemInk.pale, selected: selected)
          tab.accessibilityLabel =
            ["Items", "Poké Balls", "TMs and HMs", "Berries", "Key Items"][i]
        }
      }
      for key in steps { key.isHidden = p.mode != PCQuantity }
      back.accessibilityLabel =
        p.mode == PCReceipt
        ? "Dismiss receipt"
        : (p.browsing && p.mode != PCMove ? "Back to " + p.storageTitle : "Cancel")
      secondary.isHidden = true
      primary.isHidden = p.mode == PCConfirm
      var title = "DONE"
      switch p.mode {
      case PCList:
        if let item = p.selected {
          secondary.isHidden = p.depositing || p.used < 2
          secondary.set("MOVE")
          if item.stock > 1 {
            title = "QUANTITY  ·  \(item.name)"
          } else if p.operation == PCToss {
            title = "REVIEW TOSS"
          } else {
            title = "\(p.verb.uppercased())  ·  \(item.name)"
          }
        } else {
          title = "BACK TO PC"
        }
      case PCMove:
        title = p.cursor == p.rows.count - 1 ? "MOVE TO END" : "INSERT HERE"
        secondary.isHidden = false
        secondary.set("CANCEL")
      case PCQuantity:
        secondary.isHidden = false
        secondary.set("CANCEL")
        title =
          p.operation == PCToss
          ? "REVIEW  ×\(p.quantity)" : "\(p.verb.uppercased())  ×\(p.quantity)"
      case PCConfirm:
        secondary.isHidden = false
        secondary.set("NO  ·  KEEP", selected: p.choice == 1)
      default: break
      }
      primary.set(title, color: ItemInk.gold, ink: ItemInk.night)
      if let item = p.selected, p.mode == PCList {
        primary.accessibilityLabel = "\(p.verb) \(item.name), stack of \(item.stock)"
      }
    }

    func arrange(_ layout: Layout, available: CGRect) {
      frame = layout.mode == .field ? available : layout.screen
      space = available.offsetBy(dx: -frame.minX, dy: -frame.minY)
      reveal = true
      setNeedsLayout()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      guard let p = shown, !space.isEmpty else { return }
      let g = PCItemsLayout(space, pockets: p.depositing && p.browsing, rows: p.rows.count)
      let h = g.header
      back.frame = CGRect(x: h.minX, y: h.midY - 22, width: 44, height: 44)
      let meter = min(148, max(86, h.width * 0.30))
      usage.frame = CGRect(x: h.maxX - meter - 5, y: h.midY - 22, width: meter, height: 44)
      heading.frame = CGRect(
        x: back.frame.maxX + 4, y: h.minY,
        width: usage.frame.minX - back.frame.maxX - 10, height: h.height)
      for (i, key) in tabs.enumerated() { key.frame = g.cell(g.tabs, i, tabs.count) }
      let scrub = p.mode == PCQuantity && (p.selected?.stock ?? 0) > 10
      slider.isHidden = !scrub
      target.isHidden = !scrub
      if scrub {
        slider.frame = g.slider
        target.frame = CGRect(x: g.slider.maxX + 4, y: g.slider.minY, width: 64, height: 44)
        preview.frame = g.ticket.divided(atDistance: 44, from: .maxYEdge).remainder
      } else if p.browsing {
        tray.frame = g.list
        let height = g.row * CGFloat(p.rows.count)
        tray.contentSize = CGSize(width: g.list.width, height: height)
        for i in p.rows.indices {
          rows[i].frame = CGRect(
            x: 0, y: CGFloat(i) * g.row, width: g.list.width - 3, height: g.row)
        }
        if reveal {
          reveal = false
          let row = rows[p.cursor].frame
          if height <= g.list.height {
            tray.setContentOffset(.zero, animated: false)
          } else if !tray.isDragging {
            tray.scrollRectToVisible(row, animated: !UIAccessibility.isReduceMotionEnabled)
          }
        }
        preview.frame = g.preview
      } else {
        preview.frame = p.mode == PCQuantity ? g.ticket : g.ticket.union(g.steps)
      }
      for (i, key) in steps.enumerated() { key.frame = g.cell(g.steps, i, steps.count) }
      secondary.frame = g.cell(g.actions, 0, 2)
      primary.frame = secondary.isHidden ? g.actions : g.cell(g.actions, 1, 2)
      toss.frame = g.cell(g.actions, 1, 2)
    }

    func update(_ model: PCItems?) {
      self.model = model
      guard let p = model?.page else {
        if shown != nil {
          shown = nil
          slider.cancelTracking(with: nil)
          toss.show(nil)
          images.removeAll(keepingCapacity: true)
          tray.setContentOffset(.zero, animated: false)
        }
        isHidden = true
        return
      }
      let old = shown
      // The ticket always shows Emerald's value. The slider is only a
      // destination for the same directional pulses as the step buttons.
      if old?.revision != p.revision { slider.cancelTracking(with: nil) }
      if p.mode == PCQuantity, let item = p.selected, item.stock > 10, !slider.isTracking {
        let goal = model?.quantityTarget ?? p.quantity
        slider.maximumValue = Float(item.stock)
        slider.value = Float(goal)
        slider.accessibilityValue = "\(goal) of \(item.stock)"
        slider.isEnabled = goal == p.quantity && p.ready
        target.text = goal == p.quantity ? "×\(goal)" : "→ \(goal)"
        primary.isEnabled = goal == p.quantity
      } else if p.mode != PCQuantity {
        primary.isEnabled = true
      }
      guard old != p else { return }
      shown = p
      isHidden = false
      toss.show(p.mode == PCConfirm ? p : nil)
      let changed = old?.revision != p.revision
      let cursorMoved = old?.cursor != p.cursor
      // Keep scrolling and active touches intact through key-up frames.
      var previous = old
      previous?.ready = p.ready
      if previous == p {
        guard let id = p.selected?.id, images[id] == nil, model?.icons[id] != nil else { return }
      }
      if changed || cursorMoved || old?.quantity != p.quantity {
        primary.cancelTracking(with: nil)
        secondary.cancelTracking(with: nil)
      }
      if changed {
        for control in rows where control.isTracking { control.cancelTracking(with: nil) }
        for control in tabs + steps where control.isTracking { control.cancelTracking(with: nil) }
      }
      heading.text = p.mode == PCConfirm ? "CONFIRM TOSS" : p.verb.uppercased() + " ITEM"
      usage.show(p)
      tray.isHidden = !p.browsing
      if p.browsing {
        showRows(p)
        reveal = reveal || changed || cursorMoved
      }
      preview.show(p, icon: p.selected.flatMap { image($0.id) })
      controls(p)
      setNeedsLayout()
      if changed {
        if !UIAccessibility.isReduceMotionEnabled {
          let fade = CATransition()
          fade.type = .fade
          fade.duration = 0.14
          layer.add(fade, forKey: "panel")
        }
        if UIAccessibility.isVoiceOverRunning {
          UIAccessibility.post(
            notification: .layoutChanged, argument: p.browsing ? heading : preview)
        }
      }
    }

    override func draw(_ rect: CGRect) {
      guard let context = UIGraphicsGetCurrentContext() else { return }
      let colors = [ItemInk.sea.cgColor, ItemInk.night.cgColor] as CFArray
      if let gradient = CGGradient(colorsSpace: nil, colors: colors, locations: nil) {
        context.drawLinearGradient(
          gradient, start: .zero,
          end: CGPoint(x: bounds.maxX * 0.67, y: bounds.midY), options: .drawsAfterEndLocation)
      }
      context.saveGState()
      context.translateBy(x: bounds.maxX * 0.81, y: bounds.midY)
      context.rotate(by: -0.32)
      let r = min(bounds.width, bounds.height) * 0.48
      context.setStrokeColor(ItemInk.mint.withAlphaComponent(0.052).cgColor)
      context.setLineWidth(r * 0.11)
      for radius in [r, r * 0.33] {
        context.strokeEllipse(
          in: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
      }
      context.strokeLineSegments(between: [
        CGPoint(x: -r, y: 0), CGPoint(x: -r * 0.34, y: 0),
        CGPoint(x: r * 0.34, y: 0), CGPoint(x: r, y: 0),
      ])
      context.restoreGState()
    }
  }
#endif
