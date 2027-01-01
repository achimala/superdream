import UIKit

final class StoreLiftHUD: UIView {
  var swipeItems: [UIView] { bezel.swipeItems }
  private let bezel = LiftBezel()

  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    backgroundColor = arcadeInk
    addSubview(bezel)
  }
  required init?(coder: NSCoder) { fatalError() }

  func arrange(_ layout: Layout, available: CGRect) {
    frame = layout.screen
    bezel.arrange(layout, available: available)
    bezel.frame = bezel.frame.offsetBy(dx: -frame.minX, dy: -frame.minY)
  }

  func update(_ model: StoreLift?) {
    isHidden = model?.page == nil
    bezel.update(model)
  }
}

private final class LiftIndicator: UIView {
  var position: CGFloat = 0 {
    didSet { if position != oldValue { setNeedsDisplay() } }
  }

  override func draw(_ rect: CGRect) {
    guard let context = UIGraphicsGetCurrentContext() else { return }
    LiftLayout.drawCar(in: context, bounds: bounds, position: position)
  }
}

private final class LiftBezel: ArcadeBezel {
  var swipeItems: [UIView] { rows }
  private let shaft = LiftIndicator()
  private let stops = (0..<5).map { _ in arcadeText(23) }
  private let prompt = arcadeText(22, arcadeMint)
  private let rows = (0..<6).map { _ in StartRow() }
  private weak var model: StoreLift?
  private var page: StoreLift.Page?

  override init(frame: CGRect) {
    super.init(frame: frame)
    title.text = "Elevator"
    shaft.isOpaque = false
    shaft.contentMode = .redraw
    addSubview(shaft)
    for stop in stops { addSubview(stop) }
    prompt.numberOfLines = 3
    prompt.textAlignment = .center
    addSubview(prompt)
    for (index, row) in rows.enumerated() {
      addSubview(row)
      row.addAction(
        UIAction { [weak self] _ in
          guard let self, let page = self.page, page.actions.indices.contains(index) else { return }
          self.feedback.impactOccurred(intensity: 0.42)
          self.model?.select(page.actions[index])
        }, for: .touchUpInside)
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let page, !area.isEmpty else { return }
    let layout = LiftLayout(area: area, page: page)
    shaft.frame = layout.shaft
    if page.destination >= 0 {
      for (i, stop) in stops.enumerated() {
        let y = LiftLayout.stopY(in: layout.shaft, position: CGFloat(i))
        stop.frame = CGRect(x: shaft.frame.maxX + 5, y: y - 15, width: 56, height: 30)
      }
    }
    prompt.frame = layout.prompt
    for (i, frame) in layout.buttons.enumerated() { rows[i].frame = frame }
  }

  func update(_ model: StoreLift?) {
    self.model = model
    guard let p = model?.page else {
      isHidden = true
      page = nil
      return
    }
    guard p != page else { return }
    let entering = p.cursor >= 0 && (page?.cursor ?? -1) < 0
    page = p
    isHidden = false
    ledger.text = p.ledger
    shaft.position = p.position
    prompt.text = p.prompt
    for (i, stop) in stops.enumerated() {
      stop.isHidden = p.destination < 0
      stop.text = p.labels[i]
      stop.textColor = i == p.destination ? arcadeGold : arcadePaper
      stop.alpha = i == p.destination || i == p.origin ? 1 : 0.5
    }
    for (i, row) in rows.enumerated() {
      row.isHidden = !p.actions.indices.contains(i)
      guard !row.isHidden else { continue }
      let symbol =
        i == 5
        ? "arrow.uturn.backward"
        : (i == p.origin ? "circle.fill" : (i < p.origin ? "arrow.up" : "arrow.down"))
      row.configure(
        title: p.advance ? "Continue" : p.labels[i],
        symbol: p.advance ? "chevron.right" : symbol, selected: p.advance || p.cursor == i)
    }
    setNeedsLayout()
    layoutIfNeeded()
    if entering {
      for (i, row) in rows.enumerated() { row.paint(after: Double(i) * 0.02) }
    }
  }
}
