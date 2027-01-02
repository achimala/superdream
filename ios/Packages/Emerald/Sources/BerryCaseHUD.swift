import UIKit

private let navy = UIColor(red: 0.028, green: 0.06, blue: 0.12, alpha: 1)
private let butter = UIColor(red: 1, green: 0.8, blue: 0.30, alpha: 1)
private let sea = UIColor(red: 0.34, green: 0.94, blue: 0.78, alpha: 1)
private func caseText(_ size: CGFloat) -> UILabel {
  let v = UILabel()
  v.font =
    UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size) ?? .boldSystemFont(ofSize: size)
  v.textColor = .white
  v.adjustsFontSizeToFitWidth = true
  v.minimumScaleFactor = 0.56
  return v
}

private final class CaseGem: UIView {
  var color = 0 { didSet { if color != oldValue { setNeedsDisplay() } } }
  override func draw(_ rect: CGRect) {
    if color != 0, let context = UIGraphicsGetCurrentContext() {
      BerryCaseInk.draw(context, color: color)
    }
  }
}

private final class CaseSlot: UIControl {
  private let gem = CaseGem(), title = caseText(18), rank = caseText(16), feel = caseText(13)
  override init(frame: CGRect) {
    super.init(frame: frame)
    isAccessibilityElement = true
    layer.cornerRadius = 12
    layer.cornerCurve = .continuous
    for v in [gem, title, rank, feel] {
      v.isUserInteractionEnabled = false
      addSubview(v)
    }
    gem.isOpaque = false
    gem.backgroundColor = .clear
    rank.textAlignment = .right
    feel.textAlignment = .right
    rank.textColor = butter
    feel.textColor = sea
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layoutSubviews() {
    super.layoutSubviews()
    gem.bounds = CGRect(x: 0, y: 0, width: 30, height: 30)
    gem.center = CGPoint(x: 24, y: bounds.midY)
    title.frame = CGRect(x: 44, y: 0, width: bounds.width - 122, height: bounds.height)
    rank.frame = CGRect(x: bounds.width - 76, y: bounds.midY - 19, width: 62, height: 20)
    feel.frame = rank.frame.offsetBy(dx: 0, dy: 17)
  }
  func show(_ block: BerryCase.Block?, selected: Bool, source: Bool, moving: Bool) {
    gem.color = block?.color ?? 0
    if selected && !accessibilityTraits.contains(.selected)
      && !UIAccessibility.isReduceMotionEnabled
    {
      let pop = CAKeyframeAnimation(keyPath: "transform.rotation.z")
      pop.values = [-0.24, 0.12, -0.04, 0]
      pop.duration = 0.24
      gem.layer.add(pop, forKey: "pick")
    }
    title.text = block?.name ?? (moving ? "Move to end" : "Stow CASE.")
    rank.text = block.map { "Lv\($0.level)" }
    feel.text = block.map { "FEEL  \($0.feel)" }
    accessibilityLabel = title.text
    accessibilityValue = block.map { "Level \($0.level), feel \($0.feel). " + $0.details }
    accessibilityTraits = selected ? [.button, .selected] : .button
    backgroundColor =
      selected
      ? UIColor(red: 0.76, green: 0.065, blue: 0.16, alpha: 1)
      : UIColor.white.withAlphaComponent(0.064)
    layer.borderColor = butter.cgColor
    layer.borderWidth = source ? 2 : 0
  }
}

final class BerryCaseHUD: UIView {
  private let scroll = UIScrollView(), title = caseText(23), line = caseText(16),
    hint = caseText(20), detail = caseText(16)
  private let shade = UIControl(), move = UIButton(type: .system), back = UIButton(type: .system)
  private let rows = (0...40).map { _ in CaseSlot() }
  private let actions = (0..<3).map { _ in StartRow() }
  private var area = CGRect.zero
  private weak var menu: BerryCase?
  private var page: BerryCase.Page?
  private let feedback = UISelectionFeedbackGenerator()

  override init(frame: CGRect) {
    super.init(frame: frame)
    clipsToBounds = true
    backgroundColor = navy
    isHidden = true
    for v in [scroll, title, line, move, back, shade, hint, detail] { addSubview(v) }
    line.numberOfLines = 2
    line.textColor = sea
    line.textAlignment = .center
    for (button, name, icon, intent) in [
      (move, "Move", "arrow.up.arrow.down", BerryCase.Request.move),
      (back, "Back", "xmark", .back),
    ] {
      button.setImage(
        UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(weight: .heavy)),
        for: .normal)
      button.tintColor = butter
      button.accessibilityLabel = name
      button.addAction(UIAction { [weak self] _ in self?.request(intent) }, for: .touchUpInside)
    }
    for (index, row) in rows.enumerated() {
      scroll.addSubview(row)
      row.addAction(UIAction { [weak self] _ in self?.chooseRow(index) }, for: .touchUpInside)
    }
    shade.backgroundColor = navy.withAlphaComponent(0.93)
    shade.addAction(UIAction { [weak self] _ in self?.request(.back) }, for: .touchUpInside)
    hint.textAlignment = .center
    hint.numberOfLines = 2
    hint.textColor = butter
    detail.textAlignment = .center
    detail.numberOfLines = 3
    detail.textColor = sea
    for (i, v) in actions.enumerated() {
      addSubview(v)
      v.addAction(UIAction { [weak self] _ in self?.chooseCommand(i) }, for: .touchUpInside)
    }
  }
  required init?(coder: NSCoder) { fatalError() }
  private func request(_ req: BerryCase.Request) {
    feedback.selectionChanged()
    menu?.select(req)
  }

  private func chooseRow(_ index: Int) {
    guard let page else { return }
    request(!page.moving && index == page.blocks.count ? .back : .row(index))
  }

  private func chooseCommand(_ index: Int) {
    guard let page, page.action >= 0, page.message.isEmpty,
      page.actionIDs.indices.contains(index), page.actionIDs[index] == 2
    else {
      request(.command(index))
      return
    }
    request(.back)
  }
  func arrange(_ layout: Layout, available: CGRect) {
    frame = layout.mode == .field ? available : layout.screen
    area = available.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: 10, dy: 4)
    if area.width > 510 { area = area.insetBy(dx: (area.width - 510) / 2, dy: 0) }
    setNeedsLayout()
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    guard let page, !area.isEmpty else { return }
    title.frame = CGRect(x: area.minX + 4, y: area.minY, width: area.width - 96, height: 44)
    back.frame = CGRect(x: area.maxX - 44, y: area.minY, width: 44, height: 44)
    move.frame = back.frame.offsetBy(dx: -48, dy: 0)
    line.frame = CGRect(x: area.minX, y: area.maxY - 45, width: area.width, height: 45)
    scroll.frame = area.insetBy(dx: 0, dy: 46)
    let stride = min(62, max(52, scroll.bounds.height / 7))
    for i in 0...page.blocks.count {
      rows[i].frame = CGRect(x: 0, y: CGFloat(i) * stride, width: area.width, height: stride - 4)
    }
    scroll.contentSize = CGSize(width: area.width, height: stride * CGFloat(page.blocks.count + 1))
    shade.frame = bounds
    let layout = BerryCaseLayout(
      area: area, count: page.commands.count, showDetails: page.selectionDetails != nil)
    hint.frame = layout.hint
    detail.frame = layout.detail
    for (i, frame) in layout.commands.enumerated() { actions[i].frame = frame }
  }
  func update(_ current: BerryCase?) {
    menu = current
    guard let next = current?.page else {
      page = nil
      isHidden = true
      return
    }
    let old = page
    guard old != next else { return }
    page = next
    isHidden = false
    title.text = next.heading
    move.isHidden = next.current == nil || next.moving
    back.accessibilityLabel = next.moving ? "Cancel move" : "Stow Case"
    for v in [scroll, move, back, title, line] { v.accessibilityElementsHidden = next.modal }
    if next.moving {
      line.text = "Move " + next.blocks[next.source].name + " before…"
    } else if let block = next.current {
      line.text = block.details
    } else {
      line.text = next.blocks.isEmpty ? "No POKéBLOCKS" : "Stow CASE."
    }
    for (i, row) in rows.enumerated() {
      row.isHidden = i > next.blocks.count
      if !row.isHidden {
        row.show(
          i == next.blocks.count ? nil : next.blocks[i], selected: i == next.cursor,
          source: i == next.source, moving: next.moving)
      }
    }
    shade.isHidden = !next.modal
    hint.isHidden = !next.modal
    hint.text = next.prompt
    detail.text = next.selectionDetails
    detail.isHidden = detail.text == nil
    let commands = next.commands
    for (i, v) in actions.enumerated() {
      v.isHidden = !commands.indices.contains(i)
      guard !v.isHidden else { continue }
      let title = commands[i]
      let icon =
        [
          "Use": "sparkles", "Give": "gift.fill", "Toss": "trash.fill",
          "Cancel": "arrow.uturn.backward",
          "Yes": "checkmark", "No": "xmark",
        ][title] ?? "chevron.right"
      v.configure(title: title, symbol: icon, selected: i == next.action)
    }
    setNeedsLayout()
    layoutIfNeeded()
    if old?.cursor != next.cursor {
      scroll.scrollRectToVisible(rows[next.cursor].frame, animated: false)
    }
    if old?.commands != commands {
      for (i, v) in actions.enumerated() where !v.isHidden { v.paint(after: 0.018 * Double(i)) }
    }
  }
}
