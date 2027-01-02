import UIKit

final class FeedingHUD: UIView {
  private let ink = FeedingInk()
  private let strip = UIScrollView(), back = UIButton(type: .system), caption = UILabel()
  private let buttons = (0..<7).map { _ in StartRow() }
  private weak var model: Feeding?
  private var page: Feeding.Page?
  private var area = CGRect.zero
  private let feedback = UISelectionFeedbackGenerator()

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = UIColor(red: 0.028, green: 0.06, blue: 0.12, alpha: 1)
    isHidden = true
    contentMode = .redraw
    for view in [back, caption, strip] { addSubview(view) }
    caption.textColor = UIColor(red: 0.34, green: 0.94, blue: 0.78, alpha: 1)
    caption.font = UIFont(name: "AvenirNextCondensed-HeavyItalic", size: 18)
    caption.numberOfLines = 2
    caption.adjustsFontSizeToFitWidth = true
    caption.textAlignment = .center
    back.setImage(UIImage(systemName: "xmark"), for: .normal)
    back.tintColor = .white
    back.accessibilityLabel = "Back"
    back.addAction(UIAction { [weak self] _ in self?.model?.select(.back) }, for: .touchUpInside)
    for (i, button) in buttons.enumerated() {
      strip.addSubview(button)
      button.addAction(UIAction { [weak self] _ in self?.press(i) }, for: .touchUpInside)
    }
  }

  required init?(coder: NSCoder) { fatalError() }

  private func press(_ i: Int) {
    guard let page else { return }
    feedback.selectionChanged()
    switch page.mode {
    case .pick: model?.select(i == page.party.count ? .back : .row(i))
    case .confirm: model?.select(i == 0 ? .yes : .no)
    default: model?.select(.next)
    }
  }

  func arrange(_ layout: Layout, available: CGRect) {
    frame = layout.mode == .field ? available : layout.screen
    area = available.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: 10, dy: 4)
    if area.width > 510 { area = area.insetBy(dx: (area.width - 510) / 2, dy: 0) }
    setNeedsLayout()
    setNeedsDisplay()
  }

  override func draw(_ rect: CGRect) {
    guard let page, let c = UIGraphicsGetCurrentContext() else { return }
    var stage = area
    stage.size.height -= 100
    ink.draw(page, in: stage, context: c)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let page, !area.isEmpty else { return }
    back.frame = CGRect(x: area.maxX - 44, y: area.minY, width: 44, height: 44)
    strip.frame = CGRect(x: area.minX, y: area.maxY - 54, width: area.width, height: 54)
    caption.frame = CGRect(x: area.minX, y: strip.frame.minY - 46, width: area.width, height: 46)
    let visible = buttons.filter { !$0.isHidden }
    let width = max(128, area.width / CGFloat(max(1, visible.count)))
    for (i, button) in visible.enumerated() {
      button.frame = CGRect(x: CGFloat(i) * width, y: 0, width: width, height: 52)
    }
    strip.contentSize = CGSize(width: width * CGFloat(visible.count), height: 54)
    if page.rows && visible.indices.contains(page.index) {
      strip.scrollRectToVisible(visible[page.index].frame, animated: false)
    } else {
      strip.contentOffset = .zero
    }
  }

  func update(_ current: Feeding?) {
    model = current
    guard page != current?.page else { return }
    page = current?.page
    isHidden = page == nil
    guard let page else { return }
    back.isHidden = true
    caption.text = page.caption
    var titles: [String] = []
    var selected = 0
    var symbol = "chevron.forward"
    switch page.mode {
    case .pick, .busy:
      back.isHidden = page.mode != .pick
      titles = page.party.map(\.name) + ["Cancel"]
      selected = page.index
      symbol = "pawprint.fill"
      if page.mode == .pick {
        caption.text = cartridgeText(emeraldAddress(0x085e_9e43), until: 0xad).replacingOccurrences(
          of: "POKéMON", with: "Pokémon")
      }
    case .confirm(let choice):
      back.isHidden = false
      titles = ["Yes", "No"]
      selected = choice
      symbol = "diamond.fill"
    case .flight, .updating: break
    case .advance, .refusal, .result, .reaction:
      titles = ["Next"]
    }
    for (i, button) in buttons.enumerated() {
      button.isHidden = i >= titles.count
      button.isEnabled = page.mode != .busy
      if !button.isHidden {
        button.configure(title: titles[i], symbol: symbol, selected: i == selected)
      }
    }
    setNeedsLayout()
    setNeedsDisplay()
  }
}
