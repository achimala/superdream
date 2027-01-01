import UIKit

final class PartyTacticsHUD: UIView {
  var swipeItems: [UIView] { rows }
  private let caption = UILabel()
  private let close = UIButton(type: .system)
  private let rows = (0..<4).map { _ in StartRow() }
  private let pressure = UIImpactFeedbackGenerator(style: .light)
  private var page: PartyTactics.Page?
  private weak var menu: PartyTactics?

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = UIColor(red: 0.033, green: 0.078, blue: 0.13, alpha: 1)
    layer.shadowOpacity = 0.28
    layer.shadowRadius = 7
    layer.shadowOffset = CGSize(width: 0, height: -2)
    isHidden = true
    caption.textColor = UIColor(red: 1, green: 0.82, blue: 0.28, alpha: 1)
    caption.font = UIFont(name: "AvenirNextCondensed-HeavyItalic", size: 21)
    caption.adjustsFontSizeToFitWidth = true
    close.tintColor = .white
    close.setImage(UIImage(systemName: "arrow.uturn.backward"), for: .normal)
    close.accessibilityLabel = "Back"
    close.addAction(UIAction { [weak self] _ in self?.menu?.select(-1) }, for: .touchUpInside)
    addSubview(caption)
    addSubview(close)
    for (i, row) in rows.enumerated() {
      row.addAction(
        UIAction { [weak self] _ in
          guard let self, let page, page.choices.indices.contains(i) else { return }
          pressure.impactOccurred()
          menu?.select(page.choices[i].index)
        }, for: .touchUpInside)
      addSubview(row)
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  func arrange(available: CGRect) {
    // Match the Metal viewport. Leave the upper 112 scanlines visible and
    // use the lower letterbox for comfortable touch targets on a phone.
    let scale = min(available.width / 240, available.height / 160) * 0.96
    let width = min(610, available.width)
    let y = min(available.maxY - 132, available.midY + 31 * scale)
    frame = CGRect(
      x: available.midX - width / 2, y: y, width: width, height: min(176, available.maxY - y))
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let w = bounds.width
    let h = bounds.height
    caption.frame = CGRect(x: 14, y: 0, width: w - 60, height: 44)
    close.frame = CGRect(x: w - 44, y: 0, width: 44, height: 44)
    let rowHeight = (h - 44) / 2
    for (i, button) in rows.enumerated() {
      let centered = i == 2 && page?.choices.count == 3
      let x = centered ? w / 4 : CGFloat(i % 2) * w / 2
      button.frame = CGRect(
        x: x, y: 44 + CGFloat(i / 2) * rowHeight, width: w / 2, height: rowHeight)
    }
  }

  func update(_ model: PartyTactics?) {
    menu = model
    guard let next = model?.page else {
      isHidden = true
      page = nil
      return
    }
    guard page != next else { return }
    let entering = next.mode != page?.mode || next.owner != page?.owner
    page = next
    isHidden = false
    caption.text = next.title
    close.isHidden = next.mode == .action && next.owner == 0
    for (i, button) in rows.enumerated() {
      button.isHidden = !next.choices.indices.contains(i)
      if button.isHidden { continue }
      let option = next.choices[i]
      button.configure(
        title: option.title, symbol: option.symbol, selected: option.index == next.cursor)
      if next.mode == .target {
        button.accessibilityIdentifier = "Target \(option.index)"
      }
    }
    guard entering else { return }
    setNeedsLayout()
    layoutIfNeeded()
    for i in next.choices.indices { rows[i].paint(after: Double(i) * 0.015) }
  }
}
