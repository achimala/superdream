import UIKit

// The bezel lays out its rows inside the safe area. Keep an opaque ink
// background across the entire game surface, including landscape margins.
final class PowderJarHUD: UIView {
  var swipeItems: [UIView] { counter.swipeItems }
  private let counter = PowderCounter()
  private let shade = UIView()

  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    backgroundColor = arcadeInk
    addSubview(counter)
    shade.backgroundColor = .black
    shade.isUserInteractionEnabled = false
    shade.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    shade.frame = bounds
    addSubview(shade)
  }

  required init?(coder: NSCoder) { fatalError() }

  func arrange(_ layout: Layout, available: CGRect) {
    frame = layout.screen
    counter.arrange(layout, available: available)
    counter.frame = counter.frame.offsetBy(dx: -frame.minX, dy: -frame.minY)
  }

  func update(_ model: PowderJar?) {
    isHidden = model?.page == nil
    counter.update(model)
    shade.alpha = CGFloat(model?.dim ?? 0) / 16
    counter.accessibilityElementsHidden = shade.alpha > 0
  }
}

private final class PowderCounter: ArcadeBezel {
  var swipeItems: [UIView] { rows }
  private let prompt = arcadeText(21, arcadeMint)
  private let rows = (0..<6).map { _ in StartRow() }
  private let upRow = StartRow(), downRow = StartRow()
  private var page: PowderJar.Page?
  private weak var menu: PowderJar?

  override init(frame: CGRect) {
    super.init(frame: frame)
    prompt.numberOfLines = 3
    prompt.textAlignment = .center
    addSubview(prompt)
    for (i, row) in rows.enumerated() {
      addSubview(row)
      row.addAction(
        UIAction { [weak self] _ in
          guard let self, let page = self.page else { return }
          self.feedback.impactOccurred(intensity: 0.42)
          self.menu?.select(page.first + i)
        }, for: .touchUpInside)
    }
    upRow.configure(title: "Up", symbol: "chevron.up", selected: false)
    downRow.configure(title: "Down", symbol: "chevron.down", selected: false)
    for button in [upRow, downRow] {
      addSubview(button)
      let forward = button === downRow
      button.addAction(
        UIAction { [weak self] _ in
          self?.menu?.scroll(forward)
        }, for: .touchUpInside)
    }
  }

  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let page, !area.isEmpty else { return }
    let list = page.mode == PowderList
    let split = list && area.height < 410
    let columns = split ? 2 : 1
    let count = list ? 6 / columns : 2
    let footer: CGFloat = list ? 1 : 0
    let line: CGFloat = list ? 50 : 82
    let height = min(60, max(1, (area.height - 35 - line) / (CGFloat(count) + footer)))
    let width = min(440, area.width / CGFloat(columns))
    let top = area.midY + 17.5 - (line + height * (CGFloat(count) + footer)) / 2
    prompt.frame = CGRect(x: area.minX, y: top, width: area.width, height: line)
    for i in page.labels.indices {
      rows[i].frame = CGRect(
        x: area.midX + width * (CGFloat(i % columns) - CGFloat(columns) / 2),
        y: top + line + CGFloat(i / columns) * height, width: width, height: height)
    }
    let bottom = top + line + CGFloat(count) * height
    let half = min(180, area.width / 2)
    upRow.frame = CGRect(x: area.midX - half, y: bottom, width: half, height: height)
    downRow.frame = upRow.frame.offsetBy(dx: half, dy: 0)
  }

  func update(_ model: PowderJar?) {
    menu = model
    guard let p = model?.page else {
      page = nil
      isHidden = true
      return
    }
    guard p != page else { return }
    let old = page
    page = p
    isHidden = false
    title.text = p.title
    ledger.text = p.ledger
    prompt.text = p.prompt
    upRow.isHidden = p.mode != PowderList || p.first == 0
    downRow.isHidden = p.mode != PowderList || p.first + p.labels.count >= p.count
    upRow.isEnabled = p.ready
    downRow.isEnabled = p.ready
    for (i, row) in rows.enumerated() {
      row.isHidden = !p.labels.indices.contains(i)
      guard !row.isHidden else { continue }
      let symbol: String
      switch p.mode {
      case PowderList:
        let last = p.first + i == p.count - 1
        symbol = last ? (p.list == 2 ? "questionmark" : "arrow.uturn.backward") : p.symbol
      case PowderQuestion: symbol = i == 0 ? "checkmark" : "arrow.uturn.backward"
      default: symbol = "chevron.right"
      }
      row.configure(title: p.labels[i], symbol: symbol, selected: p.first + i == p.cursor)
      row.isEnabled = p.ready
      row.alpha = p.ready ? 1 : 0.53
    }
    setNeedsLayout()
    layoutIfNeeded()
    if old?.mode != p.mode || old?.labels.isEmpty == true && !p.labels.isEmpty {
      for (i, row) in rows.enumerated() where !row.isHidden { row.paint(after: Double(i) * 0.02) }
    }
  }
}
