import UIKit

final class DecorationHUD: UIView {
  var swipeItems: [UIView] { buttons }
  private let caption = UILabel()
  private let buttons = (0..<9).map { _ in StartRow() }
  private var page: Decorations.Page?
  private weak var model: Decorations?
  private let feedback = UISelectionFeedbackGenerator()

  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    caption.textColor = .white
    caption.backgroundColor = UIColor(red: 0.03, green: 0.06, blue: 0.13, alpha: 0.94)
    caption.layer.cornerRadius = 14
    caption.clipsToBounds = true
    caption.textAlignment = .center
    caption.font =
      UIFont(name: "AvenirNextCondensed-HeavyItalic", size: 20) ?? .boldSystemFont(ofSize: 19)
    caption.numberOfLines = 3
    caption.adjustsFontSizeToFitWidth = true
    caption.minimumScaleFactor = 0.58
    addSubview(caption)
    for (i, button) in buttons.enumerated() {
      addSubview(button)
      button.addAction(
        UIAction { [weak self] _ in
          guard let self, let page, page.rows.indices.contains(i) else { return }
          feedback.selectionChanged()
          model?.select(page.rows[i].index)
        }, for: .touchUpInside)
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    buttons.contains { !$0.isHidden && $0.frame.contains(point) }
  }

  func arrange(_ layout: Layout, available: CGRect) {
    frame = available.insetBy(dx: 5, dy: 4)
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let page, !bounds.isEmpty else { return }
    let n = page.rows.count
    let split = n > 4 && bounds.width >= 350 && bounds.height < 440
    let columns = split || (page.editing && n == 2) ? 2 : 1
    let lines = (n + columns - 1) / columns
    let head: CGFloat =
      caption.isHidden ? 0 : min(page.detail.isEmpty ? 42 : 74, bounds.height * 0.30)
    let h = min(57, (bounds.height - head) / CGFloat(max(1, lines)))
    let w = min(bounds.width, CGFloat(columns) * 354)
    let x = bounds.midX - w / 2
    let y = page.editing ? 0 : (bounds.height - head - h * CGFloat(lines)) / 2
    caption.frame = CGRect(x: x, y: y, width: w, height: max(0, head - 4))
    for i in 0..<n {
      let cell = w / CGFloat(columns)
      let top = page.editing ? bounds.height - h : y + head + CGFloat(i % lines) * h
      buttons[i].frame = CGRect(
        x: x + CGFloat(i / lines) * cell, y: top,
        width: cell, height: h
      ).insetBy(dx: 2, dy: 1)
    }
  }

  func update(_ model: Decorations?) {
    self.model = model
    let old = page
    page = model?.page
    isHidden = page == nil || page?.mode == DecorWait
    guard let page, old != page else { return }
    caption.text = [page.title, page.detail].filter { !$0.isEmpty }.joined(separator: "   ·   ")
    caption.isHidden = caption.text?.isEmpty != false
    for (i, button) in buttons.enumerated() {
      button.isHidden = !page.rows.indices.contains(i)
      guard !button.isHidden else { continue }
      let row = page.rows[i]
      button.configure(title: row.title, symbol: row.symbol, selected: row.index == page.cursor)
      button.isEnabled = page.ready
    }
    setNeedsLayout()
    if old?.mode != page.mode {
      layoutIfNeeded()
      for (i, button) in buttons.enumerated() where !button.isHidden {
        button.paint(after: 0.018 * Double(i))
      }
    } else if old?.cursor != page.cursor {
      feedback.selectionChanged()
    }
  }
}
