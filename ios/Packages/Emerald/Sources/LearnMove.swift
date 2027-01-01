import CoreGraphics
import Foundation

private func learnText<T>(_ buffer: T) -> String {
  withUnsafeBytes(of: buffer) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

final class LearnMove {
  struct Recipient: Equatable {
    let name: String
    let status: LearnAbility
    let level, species: Int

    var ability: String {
      if status == CanLearn { return "ABLE!" }
      return status == AlreadyLearned ? "LEARNED" : "NOT ABLE!"
    }
  }

  struct Move: Equatable {
    let id, pp, boosts, maxPP, power, accuracy, appeal, jam: Int
    let name, type, effect, category, contestEffect: String
    let hm: Bool

    init?(_ slot: LearnSlot) {
      var detail = LearnMoveDetail()
      guard learnMoveDetail(slot.id, slot.pp, slot.boosts, &detail) else { return nil }
      let m = detail.move
      id = Int(m.id)
      pp = Int(m.pp)
      boosts = Int(slot.boosts)
      maxPP = Int(m.maxPP)
      power = Int(m.power)
      accuracy = Int(m.accuracy)
      appeal = Int(m.appeal)
      jam = Int(m.jam)
      name = learnText(m.name)
      type = learnText(m.type)
      effect = learnText(m.description)
      category = learnText(detail.contest)
      contestEffect = learnText(m.effect)
      hm = detail.hm
    }
  }

  struct Page: Equatable {
    let mode: LearnMode
    let step: UInt32
    let evolution, reminder, tutor: Bool
    let name: String
    let level, species, slot: Int
    let moves: [Move]  // Summary's five moves, the reminder list, or the current dialogue offer.
    let candidate: Int  // No offer yet at the reminder's recipient and exit prompts.
    let cursor: Int
    let contest: Bool
    let message: String
    let dim, fadeFrame: UInt32
    let machine: Int
    let members: [Recipient]
    var ready, waiting: Bool

    var picker: Bool { mode == LearnPicker || mode == LearnBlocked }
    var recall: Bool { mode == LearnRecall }
    var browsing: Bool { picker || recall }
    var question: Bool {
      mode == LearnReplace || mode == LearnStop || mode == LearnTeach
        || mode == LearnRecallOffer || mode == LearnRecallExit
    }
    var team: Bool { mode == LearnTeam }
    var badge: String {
      if tutor { return "Tutor" }
      if machine == 0 { return "" }
      return String(
        format: machine > 50 ? "HM%02d" : "TM%02d", machine > 50 ? machine - 50 : machine)
    }
    var offered: Move { moves[moves.count - 1] }
    var focus: Move { browsing ? moves[cursor] : offered }
  }

  enum Request {
    case inspect(Int)
    case contest(Bool)
    case forget(Int)
    case recall(Int)
    case highlight(Int)
    case teach(Int)
    case cancel
    case answer(Int)
    case advance
  }

  private(set) var page: Page?
  private var target: Request?
  private var budget = 0
  private var held = false
  private var release = false
  private var keysHeld = false

  func reset() {
    cancel()
    release = false
    page = nil
  }

  private func cancel() {
    if held { release = true }
    held = false
    target = nil
  }

  func sample() {
    var s = LearnMoveState()
    guard learnMoveRead(&s) else {
      // Once the task is gone, only a panel that actually reached black
      // can carry it through the return callbacks. A cold sample owns nothing.
      if let page, page.dim == 16,
        learnMoveReturning(Int32(page.candidate), page.fadeFrame) { return }
      reset()
      return
    }
    keysHeld = s.keysHeld
    let same =
      page?.evolution == s.evolution && page?.reminder == s.reminder && page?.tutor == s.tutor
      && page?.machine == Int(s.machine) && (page?.candidate == Int(s.candidate)
        || (page?.recall == true && s.mode == LearnRecall))
    if s.mode == LearnTransition {
      guard same || (s.reminder && page?.reminder == true) else {
        reset()
        return
      }
      cancel()
      page?.ready = false
      page?.waiting = false
      return
    }

    var moves = [Move]()
    if s.mode == LearnRecall {
      let ids = withUnsafeBytes(of: s.recall) {
        Array($0.bindMemory(to: UInt16.self).prefix(Int(s.recallCount)))
      }
      if let page, page.recall, ids.elementsEqual(page.moves, by: { $0 == $1.id }) {
        moves = page.moves
      } else {
        moves = ids.compactMap { Move(LearnSlot(id: Int32($0), pp: -1, boosts: 0)) }
      }
      guard moves.count == ids.count else { reset(); return }
    } else if s.candidate != 0 {
      let offer = LearnSlot(id: s.candidate, pp: -1, boosts: 0)
      let cached = same && page?.recall == false ? page?.moves.last : nil
      guard let incoming = cached ?? Move(offer) else { reset(); return }
      moves = [incoming]
    }
    if s.mode == LearnPicker || s.mode == LearnBlocked {
      let slots = [s.known.0, s.known.1, s.known.2, s.known.3]
      if same, let page, page.picker, page.species == s.species, page.slot == s.slot,
        slots.indices.allSatisfy({
          let slot = slots[$0]
          let move = page.moves[$0]
          return slot.id == move.id && slot.pp == move.pp && slot.boosts == move.boosts
        })
      {
        moves = page.moves
      } else {
        let known = slots.compactMap(Move.init)
        guard known.count == 4 && moves.count == 1 else {
          reset()
          return
        }
        moves = known + moves
      }
    }
    let members = [s.team.0, s.team.1, s.team.2, s.team.3, s.team.4, s.team.5]
      .prefix(Int(s.teamCount)).map {
        Recipient(
          name: learnText($0.name), status: $0.status, level: Int($0.level),
          species: Int($0.species))
      }
    let next = Page(
      mode: s.mode, step: s.step, evolution: s.evolution, reminder: s.reminder, tutor: s.tutor,
      name: learnText(s.nickname),
      level: Int(s.level), species: Int(s.species), slot: Int(s.slot), moves: moves,
      candidate: Int(s.candidate), cursor: Int(s.cursor), contest: s.contest, message: learnText(s.message),
      dim: s.dim, fadeFrame: s.frame,
      machine: Int(s.machine), members: members,
      ready: s.ready, waiting: s.waiting)
    // A scroll can span several quiet frames while the game redraws. Keep
    // only the pending navigation through those frames, never a commit.
    let scrolling: Bool
    if case .inspect = target { scrolling = next.recall } else { scrolling = false }
    if !same || page?.mode != next.mode || page?.step != next.step || page?.moves != moves
      || page?.contest != next.contest || page?.slot != next.slot || page?.name != next.name
      || page?.species != next.species || page?.members != members || (!next.ready && !scrolling)
      || (next.waiting && page?.waiting != true)
    {
      cancel()
    }
    page = next
  }

  func press(_ down: Bool) {
    guard down else {
      if held { release = true }
      held = false
      return
    }
    guard let page, page.mode == LearnMessage, page.ready else { return }
    held = !page.waiting
    select(.advance)
  }

  func select(_ request: Request) {
    guard let page, page.ready else { return }
    switch request {
    case .inspect(let row):
      guard page.mode == LearnPicker || page.recall, page.moves.indices.contains(row) else { return }
    case .contest(let value):
      guard page.mode == LearnPicker || page.recall, page.contest != value else { return }
    case .forget(let row):
      guard page.mode == LearnPicker, row == page.cursor, row < 4, !page.focus.hm,
        target == nil, !release
      else { return }
    case .recall(let row):
      guard page.recall, page.cursor == row, page.moves.indices.contains(row),
        target == nil, !release else { return }
    case .highlight(let row):
      guard page.team, page.members.indices.contains(row) else { return }
    case .teach(let row):
      guard page.team, page.cursor == row, page.members.indices.contains(row),
        target == nil, !release
      else { return }
    case .cancel: guard page.mode == LearnPicker || page.recall || page.team else { return }
    case .answer(let row): guard page.question, (0...1).contains(row) else { return }
    case .advance: guard page.mode == LearnMessage || page.mode == LearnBlocked else { return }
    }
    target = request
    budget = 48
  }

  // Each navigation pulse must be acknowledged by the live cursor. A
  // VBlank can split the key handler across two samples. Never synthesize
  // A at the end of an inspection, even when the destination is row five.
  func input(_ pad: Pad) -> Pad {
    guard pad.keys == 0, pad.digital == 0, pad.taps == 0 else {
      cancel()
      release = true
      return pad
    }
    if release {
      release = false
      return pad
    }
    guard let page, page.ready else { return pad }
    var result = pad
    if held && page.mode == LearnMessage {
      result.taps = 1
      target = nil
      return result
    }
    guard let target else { return pad }
    guard budget > 0 else {
      cancel()
      return pad
    }
    budget -= 1
    if keysHeld { return pad }
    switch target {
    case .highlight(let row):
      if page.cursor != row {
        result.taps = page.cursor == 7 || page.cursor > row ? 64 : 128
        release = true
        return result
      }
    case .teach(let row):
      if page.team && page.cursor == row { result.taps = 1 }
    case .recall(let row):
      if page.recall && page.cursor == row { result.taps = 1 }
    case .inspect(let row), .answer(let row):
      if page.cursor != row {
        let distance = row - page.cursor
        let down = page.picker ? (1...2).contains((distance + 5) % 5) : distance > 0
        result.taps = down ? 128 : 64
        release = true
        return result
      }
      if page.question { result.taps = 1 }
    case .contest(let value): result.taps = value ? 16 : 32
    case .cancel: result.taps = 2
    case .forget(let row):
      if page.cursor == row && !page.focus.hm { result.taps = 1 }
    case .advance: result.taps = 1
    }
    cancel()
    release = result.taps != 0
    return result
  }
}

// Party slots keep their cartridge order in book, tabletop and portrait.
// The second touch always names the recipient, even for a free move slot.
private struct TeachSheet {
  let size: CGSize
  let head, left, right: CGRect
  let cards: [CGRect]

  init(_ viewport: CGSize, count: Int) {
    let w = min(680, max(282, viewport.width))
    let h = min(520, max(270, viewport.height))
    let headHeight = min(94, max(61, h * 0.22))
    let footer = min(68, max(46, h * 0.135))
    let columns = count > 3 || (count > 1 && w > 460) ? 2 : 1
    let rows = max(1, (count + columns - 1) / columns)
    let width = w / CGFloat(columns)
    let height = min(118, (h - headHeight - footer) / CGFloat(rows))
    let top = headHeight + (h - headHeight - footer - height * CGFloat(rows)) / 2
    size = CGSize(width: w, height: h)
    head = CGRect(x: 0, y: 0, width: w, height: headHeight)
    let backWidth = min(w * 0.34, 128)
    left = CGRect(x: 0, y: h - footer, width: backWidth, height: footer)
    right = CGRect(x: backWidth, y: h - footer, width: w - backWidth, height: footer)
    cards = (0..<count).map { i in
      CGRect(
        x: CGFloat(i % columns) * width, y: top + CGFloat(i / columns) * height, width: width,
        height: height)
    }
  }
}

// Local coordinates inside the unobstructed part of the game screen.
// Tabletop and landscape keep the five targets in cartridge order, with
// the description and actions alongside them. Small windows can scroll.
struct LearnSheet {
  let size: CGSize
  let head, detail, speech, left, right: CGRect
  let rows: [CGRect]
  let split: Bool

  init(_ viewport: CGSize, picker: Bool) {
    split = picker && viewport.width >= 372 && (viewport.height < 420 || viewport.width >= 600)
    let w = min(split ? 780 : 516, max(282, viewport.width))
    let h = min(610, max(split ? 264 : picker ? 388 : 270, viewport.height))
    size = CGSize(width: w, height: h)
    let button = min(62, max(46, h * 0.119))
    let top = min(86, max(44, h * 0.14), h - 220 - (split ? 0 : button + 76))
    if split {
      let wide = (w * 0.528).rounded()
      head = CGRect(x: 0, y: 0, width: w, height: top)
      let line = (h - top) / 5
      rows = (0..<5).map { CGRect(x: 0, y: top + CGFloat($0) * line, width: wide, height: line) }
      let x = wide + 8
      let text = w - x
      detail = CGRect(x: x, y: top, width: text, height: h - top - button * 2)
      left = CGRect(x: x, y: h - button, width: text, height: button)
      right = left.offsetBy(dx: 0, dy: -button)
      speech = .zero
    } else {
      let back = picker ? min(150, w * 0.36) : w / 2
      left = CGRect(x: 0, y: h - button, width: back, height: button)
      right = CGRect(x: back, y: h - button, width: w - back, height: button)
      if picker {
        let header = max(44, top)
        head = CGRect(x: 0, y: 0, width: w, height: header)
        let line = min(69, max(44, (h - header - button - max(78, h * 0.205)) / 5))
        rows = (0..<5).map { CGRect(x: 0, y: header + CGFloat($0) * line, width: w, height: line) }
        let y = header + 5 * line
        detail = CGRect(x: 0, y: y, width: w, height: h - button - y)
        speech = .zero
      } else {
        rows = []
        head = CGRect(x: 0, y: 0, width: w, height: h * 0.25)
        detail = CGRect(x: 0, y: head.maxY, width: w, height: h * 0.30)
        speech = CGRect(x: 0, y: detail.maxY, width: w, height: h - button - detail.maxY)
      }
    }
  }
}

#if canImport(UIKit)
  import UIKit

  private let paper = UIColor(red: 1, green: 0.977, blue: 0.916, alpha: 1)
  private let gold = UIColor(red: 1, green: 0.826, blue: 0.305, alpha: 1)
  private let ink = UIColor(red: 0.027, green: 0.052, blue: 0.10, alpha: 1)
  private let jade = UIColor(red: 0.36, green: 0.98, blue: 0.77, alpha: 1)

  private func headline(_ size: CGFloat) -> UIFont {
    UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size) ?? .boldSystemFont(ofSize: size)
  }

  private func label(_ font: UIFont, _ tint: UIColor = paper) -> UILabel {
    let v = UILabel()
    v.font = font
    v.textColor = tint
    v.adjustsFontSizeToFitWidth = true
    v.minimumScaleFactor = 0.62
    v.isAccessibilityElement = false
    return v
  }

  // A broad loaded stroke, then two dry trails on the lower edge. The cut
  // in the trailing edge stays transparent against the screen beneath it.
  private func stroke(_ box: CGRect) -> UIBezierPath {
    let path = UIBezierPath()
    let x = box.minX
    let y = box.minY
    let w = box.width
    let h = box.height
    let d = min(13, w * 0.08)
    path.move(to: CGPoint(x: x + d, y: y + 5))
    path.addQuadCurve(
      to: CGPoint(x: x + w, y: y + 1), controlPoint: CGPoint(x: x + w * 0.3, y: y + 1))
    path.addLine(to: CGPoint(x: x + w - 7, y: y + h * 0.44))
    path.addLine(to: CGPoint(x: x + w - 3, y: y + h * 0.33))
    path.addLine(to: CGPoint(x: x + w - d, y: y + h - 6))
    path.addQuadCurve(
      to: CGPoint(x: x, y: y + h - 2), controlPoint: CGPoint(x: x + w * 0.6, y: y + h - 5))
    path.addLine(to: CGPoint(x: x + 8, y: y + h * 0.44))
    path.addLine(to: CGPoint(x: x + 3, y: y + h * 0.57))
    path.close()
    return path
  }

  private func paint(_ view: UIView, delay: Double = 0) {
    guard !UIAccessibility.isReduceMotionEnabled, !view.bounds.isEmpty else { return }
    let w = view.bounds.width
    let h = view.bounds.height
    let mask = CAShapeLayer()
    let path = UIBezierPath()
    path.move(to: CGPoint(x: -w - 40, y: -2))
    for (i, dx) in [4, 11, 7, 20, 16, 34, 22, 26, 13, 16, 2].enumerated() {
      path.addLine(to: CGPoint(x: CGFloat(dx), y: (h + 4) * CGFloat(i) / 10 - 2))
    }
    path.addLine(to: CGPoint(x: -w - 40, y: h + 2))
    path.close()
    mask.path = path.cgPath
    mask.position.x = w + 2
    let swipe = CABasicAnimation(keyPath: "position.x")
    swipe.fromValue = -36
    swipe.toValue = mask.position.x
    swipe.timingFunction = CAMediaTimingFunction(controlPoints: 0.18, 0.45, 0.52, 1)
    swipe.duration = 0.235
    swipe.beginTime = CACurrentMediaTime() + delay
    swipe.fillMode = .backwards
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    CATransaction.setCompletionBlock { [weak view] in
      if view?.layer.mask === mask { view?.layer.mask = nil }
    }
    view.layer.mask = mask
    mask.add(swipe, forKey: "brush")
    CATransaction.commit()
  }

  private final class TeachCard: UIButton {
    private let portrait = UIImageView()
    private let name = label(headline(22))
    private let note = label(.systemFont(ofSize: 14, weight: .heavy))
    private var id = 0

    override init(frame: CGRect) {
      super.init(frame: frame)
      isAccessibilityElement = true
      contentMode = .redraw
      isOpaque = false
      portrait.contentMode = .scaleAspectFit
      for view in [portrait, name, note] { addSubview(view) }
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.7 : 1 } }

    private func image(_ slot: Int, species: Int) -> UIImage? {
      for path in ["dex/\(species)/face.png", "rescue/face\(species).png"] {
        if let image = UIImage(contentsOfFile: content.appendingPathComponent(path).path) {
          portrait.layer.magnificationFilter = .linear
          return image
        }
      }
      var pixels = [UInt32](repeating: 0, count: 1024)
      guard learnMemberIcon(Int32(slot), &pixels),
        let data = CGDataProvider(data: pixels.withUnsafeBytes { Data($0) } as CFData),
        let image = CGImage(
          width: 32, height: 32, bitsPerComponent: 8, bitsPerPixel: 32,
          bytesPerRow: 128, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
          provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
      else { return nil }
      portrait.layer.magnificationFilter = .nearest
      return UIImage(cgImage: image)
    }

    func show(_ member: LearnMove.Recipient, slot: Int, selected: Bool) {
      if id != member.species || portrait.image == nil {
        id = member.species
        portrait.image = image(slot, species: id)
      }
      isSelected = selected
      name.text = member.name
      note.text = "Lv \(member.level)   ·   \(member.ability)"
      note.textColor =
        selected ? gold : member.status == CanLearn ? jade : paper.withAlphaComponent(0.72)
      accessibilityIdentifier = "Recipient \(slot+1)"
      accessibilityLabel = "\(member.name), level \(member.level), \(member.ability)"
      accessibilityHint = "Selects this Pokémon."
      accessibilityTraits = selected ? [.button, .selected] : .button
      setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
      let body = bounds.insetBy(dx: 2, dy: 2)
      (isSelected ? gold : jade.withAlphaComponent(0.27)).setFill()
      stroke(body.offsetBy(dx: 0, dy: 2)).fill()
      (isSelected ? UIColor(red: 0.87, green: 0.08, blue: 0.19, alpha: 1) : ink).setFill()
      stroke(body).fill()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let h = bounds.height
      let w = bounds.width
      let side = min(w * 0.29, h - 9)
      portrait.frame = CGRect(x: 8, y: (h - side) / 2, width: side, height: side)
      let start = side + 12
      let room = w - start - 14
      let line = min(33, h * 0.42)
      name.font = headline(min(27, line * 0.87))
      note.font = .systemFont(ofSize: min(16, line * 0.6), weight: .heavy)
      name.frame = CGRect(x: start, y: h / 2 - line + 1, width: room, height: line)
      note.frame = CGRect(x: start, y: h / 2, width: room, height: line * 0.82)
    }
  }

  final class TechniqueRow: UIButton {
    func reveal(after delay: Double) { paint(self, delay: delay) }
    private let index = label(headline(15), gold)
    private let title = label(headline(21))
    private let type = label(.systemFont(ofSize: 13, weight: .heavy), gold)
    private let stock = label(.monospacedDigitSystemFont(ofSize: 14, weight: .bold))
    private var offer = false
    private var fraction: CGFloat = 0

    override init(frame: CGRect) {
      super.init(frame: frame)
      contentMode = .redraw
      isOpaque = false
      isAccessibilityElement = true
      stock.textAlignment = .right
      index.textAlignment = .center
      for v in [index, title, type, stock] { addSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.73 : 1 } }

    func show(_ move: LearnMove.Move, row: Int, contest: Bool, selected: Bool, recall: Bool = false) {
      offer = !recall && row == 4
      isSelected = selected
      let tag = contest ? move.category : move.type
      index.text = offer ? "NEW" : move.hm ? "HM" : String(format: "%02d", row + 1)
      title.text = move.name
      type.text = tag
      stock.text = "\(move.pp)/\(move.maxPP) PP"
      fraction = CGFloat(move.pp) / CGFloat(move.maxPP)
      stock.textColor = move.pp == 0 ? gold : paper
      type.textColor = selected ? paper : offer ? jade : gold
      index.textColor = offer && !selected ? jade : gold
      accessibilityIdentifier = move.name
      accessibilityLabel = (offer ? "New move, " : "Move \(row+1), ") + move.name
      accessibilityValue = "\(tag), \(move.pp) of \(move.maxPP) PP" + (move.hm ? ", HM" : "")
      accessibilityHint = "Shows details without changing any moves."
      accessibilityTraits = selected ? [.button, .selected] : .button
      setNeedsDisplay()
      setNeedsLayout()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let w = bounds.width
      let h = bounds.height
      let compact = w < 312
      let x: CGFloat = offer ? 44 : 39
      let end = w - 18
      let pp = min(93, max(63, w * 0.24))
      index.frame = CGRect(x: 9, y: -1, width: x - 12, height: h)
      stock.frame = CGRect(x: end - pp, y: -2, width: pp, height: h)
      let space = stock.frame.minX - x - 4
      let fontSize = min(26, h * 0.458)
      title.font = headline(compact ? min(21, fontSize) : fontSize)
      if compact {
        title.frame = CGRect(x: x, y: h * 0.5 - 19, width: end - x, height: 21)
        type.frame = CGRect(x: x, y: h * 0.5, width: space, height: 15)
        type.font = .systemFont(ofSize: 11, weight: .heavy)
        stock.frame = CGRect(x: end - pp, y: h * 0.5 - 1, width: pp, height: 15)
        stock.font = .monospacedDigitSystemFont(ofSize: 12, weight: .bold)
      } else {
        stock.font = .monospacedDigitSystemFont(ofSize: 14, weight: .bold)
        let badge = min(96, space * 0.36)
        title.frame = CGRect(x: x, y: 0, width: space - badge - 3, height: h)
        type.frame = CGRect(x: x + space - badge, y: 0, width: badge, height: h)
        type.font = .systemFont(ofSize: 13, weight: .heavy)
      }
    }

    override func draw(_ rect: CGRect) {
      guard let ctx = UIGraphicsGetCurrentContext() else { return }
      let w = bounds.width
      let h = bounds.height
      let colors: [UIColor]
      if isSelected {
        colors = [
          UIColor(red: 0.92, green: 0.14, blue: 0.20, alpha: 1),
          UIColor(red: 0.64, green: 0.026, blue: 0.17, alpha: 1),
        ]
      } else if offer {
        colors = [
          UIColor(red: 0.02, green: 0.39, blue: 0.34, alpha: 1),
          UIColor(red: 0.04, green: 0.20, blue: 0.25, alpha: 1),
        ]
      } else {
        colors = [paper.withAlphaComponent(0.14), paper.withAlphaComponent(0.065)]
      }
      let wash = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: colors.map(\.cgColor) as CFArray, locations: nil)!
      ctx.saveGState()
      stroke(bounds).addClip()
      ctx.drawLinearGradient(wash, start: .zero, end: CGPoint(x: w, y: h), options: [])
      let rail = CGRect(
        x: stock.frame.minX, y: stock.frame.midY + (w < 312 ? 7 : 10),
        width: stock.bounds.width, height: w < 312 ? 1.5 : 2)
      ink.withAlphaComponent(0.54).setFill()
      ctx.fill(rail)
      (fraction <= 0.25 ? gold : jade).setFill()
      ctx.fill(
        CGRect(x: rail.minX, y: rail.minY, width: rail.width * fraction, height: rail.height))
      ctx.restoreGState()
      if isSelected || offer {
        (isSelected ? gold : jade).setFill()
        let trail = UIBezierPath()
        trail.move(to: CGPoint(x: 1, y: h))
        trail.addLine(to: CGPoint(x: 21, y: h - 4))
        trail.addLine(to: CGPoint(x: w * 0.58, y: h - 5))
        trail.addLine(to: CGPoint(x: w * 0.31, y: h - 3))
        trail.addLine(to: CGPoint(x: w - 5, y: h - 5))
        trail.addLine(to: CGPoint(x: 39, y: h - 1))
        trail.close()
        trail.fill()
      }
    }
  }

  final class MoveFacts: UIView {
    private let first = label(headline(19), gold), second = label(headline(19), gold)
    private let copy = label(.systemFont(ofSize: 16, weight: .semibold))
    private let focus = label(headline(22))
    var side = false

    override init(frame: CGRect) {
      super.init(frame: frame)
      isAccessibilityElement = true
      for v in [first, second, copy, focus] { addSubview(v) }
      copy.numberOfLines = 0
      copy.lineBreakMode = .byWordWrapping
      second.textAlignment = .right
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ p: LearnMove.Page) {
      show(p.focus, contest: p.contest, message: p.mode == LearnBlocked ? p.message : nil)
    }

    func show(_ m: LearnMove.Move, contest: Bool, message: String? = nil) {
      let power = m.power > 1 ? String(m.power) : "—"
      let accuracy = m.accuracy == 0 ? "—" : "\(m.accuracy)%"
      first.text = contest ? "APPEAL   \(m.appeal)" : "POWER   \(power)"
      second.text = contest ? "JAM   \(m.jam)" : "ACCURACY   \(accuracy)"
      focus.text = m.name
      let description = contest ? m.contestEffect : m.effect
      copy.text = message ?? description
      accessibilityLabel = [focus.text, first.text, second.text, copy.text].compactMap { $0 }
        .joined(
          separator: ", ")
      setNeedsLayout()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let width = bounds.width - 16
      let h = bounds.height
      let top: CGFloat = side && h >= 152 ? 30 : 0
      focus.isHidden = top == 0
      focus.frame = CGRect(x: 8, y: 0, width: width, height: top)
      let line = min(34, max(24, (h - top) * 0.30))
      let middle = width * 0.46
      first.frame = CGRect(x: 8, y: top, width: middle - 2, height: line)
      second.frame = CGRect(x: 8 + middle, y: top, width: width - middle, height: line)
      let area = CGRect(x: 8, y: line + top, width: width, height: h - line - top - 2)
      // Measure with the actual ROM string. A wide table and a narrow
      // half-screen can wrap the very same description quite differently.
      var size = min(19, max(15, h * 0.21))
      repeat {
        copy.font = .systemFont(ofSize: size, weight: .semibold)
        size -= 0.5
      } while size >= 11
        && copy.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
          > area.height
      copy.frame = area
    }
  }

  private final class LearnCaption: UIButton {
    let copy = label(.systemFont(ofSize: 21, weight: .bold))
    let arrow = UIImageView(image: UIImage(systemName: "chevron.forward.2"))
    weak var model: LearnMove?

    override init(frame: CGRect) {
      super.init(frame: frame)
      contentMode = .redraw
      isOpaque = false
      isAccessibilityElement = true
      copy.numberOfLines = 3
      copy.textAlignment = .center
      arrow.contentMode = .scaleAspectFit
      arrow.tintColor = gold
      addSubview(copy)
      addSubview(arrow)
      addAction(UIAction { [weak self] _ in self?.model?.press(true) }, for: .touchDown)
      addAction(
        UIAction { [weak self] _ in self?.model?.press(false) },
        for: [.touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])
    }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityActivate() -> Bool {
      guard let model, model.page?.mode == LearnMessage, model.page?.ready == true else {
        return false
      }
      model.select(.advance)
      return true
    }
    override func draw(_ rect: CGRect) {
      ink.withAlphaComponent(0.8).setFill()
      stroke(bounds).fill()
      gold.setFill()
      stroke(CGRect(x: 8, y: -1, width: bounds.width * 0.56, height: 10)).fill()
    }
    override func layoutSubviews() {
      super.layoutSubviews()
      let h = bounds.height
      let w = bounds.width
      copy.font = .systemFont(ofSize: min(24, max(16, h * 0.21)), weight: .bold)
      copy.frame = bounds.insetBy(dx: 24, dy: 8)
      arrow.frame = CGRect(x: w - 31, y: h - 27, width: 17, height: 16)
    }
  }

  final class LearnMoveHUD: UIView {
    var swipeItems: [UIView] { rows }
    var swipeCards: [UIView] { recipients }
    var swipeAnswers: [UIView] { answers }
    private let scroll = UIScrollView(), panel = UIView()
    private let shade = UIView()
    private let face = UIImageView()
    private let name = label(headline(25)),
      sub = label(.systemFont(ofSize: 13, weight: .heavy), gold)
    private let tabs = [UIButton(type: .system), UIButton(type: .system)]
    private let marker = CAShapeLayer()
    private let rows = (0..<5).map { _ in TechniqueRow() }
    private let choices = UIScrollView()
    private var recallRows: [TechniqueRow] = []
    private let recipients = (0..<6).map { _ in TeachCard() }
    private let facts = MoveFacts()
    private let speech = LearnCaption()
    private let back = StartRow(), commit = StartRow()
    private let answers = [StartRow(), StartRow()]
    private let feedback = UIImpactFeedbackGenerator(style: .light)
    private weak var menu: LearnMove?
    private var page: LearnMove.Page?
    private var space = CGRect.zero

    override init(frame: CGRect) {
      super.init(frame: frame)
      isHidden = true
      clipsToBounds = true
      backgroundColor = ink
      contentMode = .redraw
      scroll.indicatorStyle = .white
      scroll.contentInsetAdjustmentBehavior = .never
      scroll.delaysContentTouches = false
      addSubview(scroll)
      // Fade the entire sheet to black without exposing the video beneath it.
      shade.backgroundColor = .black
      shade.isUserInteractionEnabled = false
      addSubview(shade)
      scroll.addSubview(panel)
      face.contentMode = .scaleAspectFit
      choices.indicatorStyle = .white
      choices.delaysContentTouches = false
      choices.contentInsetAdjustmentBehavior = .never
      panel.addSubview(choices)
      panel.layer.addSublayer(marker)
      marker.fillColor = gold.cgColor
      for view in [face, name, sub, facts, speech, back, commit] { panel.addSubview(view) }
      name.isAccessibilityElement = true
      name.accessibilityTraits = .header
      for (i, button) in tabs.enumerated() {
        let title = i == 0 ? "Battle" : "Contest"
        button.setTitle(title.uppercased(), for: .normal)
        button.titleLabel?.font = headline(17)
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.accessibilityLabel = title + " moves"
        button.addAction(
          UIAction { [weak self] _ in self?.send(.contest(i == 1)) }, for: .touchUpInside)
        panel.addSubview(button)
      }
      for (i, row) in rows.enumerated() {
        row.addAction(UIAction { [weak self] _ in self?.send(.inspect(i)) }, for: .touchUpInside)
        panel.addSubview(row)
      }
      for (i, card) in recipients.enumerated() {
        card.addAction(UIAction { [weak self] _ in self?.send(.highlight(i)) }, for: .touchUpInside)
        panel.addSubview(card)
      }
      for (i, button) in answers.enumerated() {
        button.addAction(UIAction { [weak self] _ in self?.send(.answer(i)) }, for: .touchUpInside)
        panel.addSubview(button)
      }
      back.configure(title: "Cancel", symbol: "arrow.uturn.backward", selected: false)
      back.accessibilityHint = "Asks whether to stop learning the new move."
      back.addAction(UIAction { [weak self] _ in self?.send(.cancel) }, for: .touchUpInside)
      commit.addAction(
        UIAction { [weak self] _ in
          guard let self, let page else { return }
          if page.team {
            send(.teach(page.cursor))
          } else if page.recall {
            send(.recall(page.cursor))
          } else if page.mode == LearnBlocked {
            send(.advance)
          } else if page.cursor == 4 {
            send(.cancel)
          } else {
            send(.forget(page.cursor))
          }
        }, for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func send(_ action: LearnMove.Request) {
      guard let menu, let page, page.ready, menu.page == page else { return }
      feedback.impactOccurred(intensity: 0.48)
      menu.select(action)
    }

    override func accessibilityPerformEscape() -> Bool {
      guard let page, page.ready else { return false }
      if page.browsing || page.team {
        send(page.mode == LearnBlocked ? .advance : .cancel)
      } else if page.question {
        send(.answer(1))
      } else {
        return false
      }
      return true
    }

    // Slanted registration rings carry the party motif into the battle
    // palette. The radius follows the panel, never the other side of a hinge.
    override func draw(_ rect: CGRect) {
      guard let ctx = UIGraphicsGetCurrentContext(), !space.isEmpty else { return }
      let top = UIColor(red: 0.046, green: 0.302, blue: 0.325, alpha: 1)
      let fade = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [top.cgColor, ink.cgColor] as CFArray, locations: nil)!
      ctx.drawLinearGradient(
        fade, start: .zero, end: CGPoint(x: bounds.midX, y: bounds.maxY),
        options: .drawsAfterEndLocation)
      ctx.translateBy(x: space.midX + space.width * 0.14, y: space.midY - space.height * 0.08)
      ctx.rotate(by: -0.36)
      let radius = min(space.height, space.width) * 0.51
      ctx.setStrokeColor(paper.withAlphaComponent(0.053).cgColor)
      ctx.setLineWidth(radius * 0.12)
      for offset: CGFloat in [0, .pi] {
        ctx.addArc(
          center: .zero, radius: radius, startAngle: offset + 0.09,
          endAngle: offset + .pi - 0.09, clockwise: false)
        ctx.strokePath()
      }
      ctx.strokeEllipse(
        in: CGRect(
          x: -radius * 0.32, y: -radius * 0.32, width: radius * 0.64, height: radius * 0.64))
      for direction: CGFloat in [-1, 1] {
        ctx.move(to: CGPoint(x: direction * radius * 0.38, y: 0))
        ctx.addLine(to: CGPoint(x: direction * radius * 1.15, y: 0))
        ctx.strokePath()
      }
    }

    func arrange(_ layout: Layout, available: CGRect) {
      frame = layout.mode == .field ? available : layout.screen
      space = available.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: 8, dy: 3)
      setNeedsDisplay()
      setNeedsLayout()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      shade.frame = bounds
      guard let page, !space.isEmpty else { return }
      if page.team {
        let s = TeachSheet(space.size, count: page.members.count)
        scroll.frame = space
        scroll.contentSize = s.size
        panel.frame = CGRect(
          x: max(0, (space.width - s.size.width) / 2),
          y: max(0, (space.height - s.size.height) / 2),
          width: s.size.width, height: s.size.height)
        let h = s.head.height
        let w = s.head.width
        name.font = headline(min(36, h * 0.44))
        name.textAlignment = .center
        name.frame = CGRect(x: 8, y: 0, width: w - 16, height: h * 0.62)
        sub.textAlignment = .center
        sub.frame = CGRect(x: 8, y: h * 0.62, width: w - 16, height: h * 0.33)
        for i in s.cards.indices { recipients[i].frame = s.cards[i] }
        back.frame = s.left
        commit.frame = s.right
        return
      }
      let sheet = LearnSheet(space.size, picker: page.browsing)
      scroll.frame = space
      scroll.contentSize = sheet.size
      panel.frame = CGRect(
        x: max(0, (space.width - sheet.size.width) / 2),
        y: max(0, (space.height - sheet.size.height) / 2),
        width: sheet.size.width, height: sheet.size.height)
      let h = sheet.head.height
      let w = sheet.head.width
      if page.browsing {
        let tabWidth = min(116, w * 0.216)
        for (i, tab) in tabs.enumerated() {
          tab.frame = CGRect(x: w - CGFloat(2 - i) * tabWidth, y: 0, width: tabWidth, height: h)
        }
        let active = tabs[page.contest ? 1 : 0].frame
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        marker.path = stroke(CGRect(x: active.minX, y: h - 11, width: tabWidth, height: 11)).cgPath
        CATransaction.commit()
        let side = page.recall ? 0 : min(h, w * 0.16)
        face.frame = CGRect(x: 0, y: (h - side) / 2, width: side, height: side)
        let room = w - 2 * tabWidth - side - 11
        name.font = headline(min(29, h * 0.46))
        name.textAlignment = .left
        name.frame = CGRect(x: side + 4, y: h / 2 - 22, width: room, height: 26)
        sub.textAlignment = .left
        sub.frame = CGRect(x: side + 5, y: h / 2 + 3, width: room, height: 18)
        if page.recall {
          // Keep the description and confirmation fixed while scrolling long lists.
          choices.frame = sheet.rows[0].union(sheet.rows[4])
          let h = sheet.rows[0].height
          choices.contentSize = CGSize(width: choices.bounds.width, height: CGFloat(page.moves.count) * h)
          for i in page.moves.indices {
            recallRows[i].frame = CGRect(x: 0, y: CGFloat(i)*h, width: choices.bounds.width, height: h)
          }
        } else {
          for (i, row) in rows.enumerated() { row.frame = sheet.rows[i] }
        }
        back.frame = sheet.left
        commit.frame = sheet.right
      } else {
        name.font = headline(min(53, h * 0.48))
        name.textAlignment = .center
        name.frame = CGRect(x: 10, y: h * 0.04, width: w - 20, height: h * 0.60)
        sub.textAlignment = .center
        sub.frame = CGRect(x: 10, y: h * 0.64, width: w - 20, height: h * 0.27)
        let copy = page.moves.isEmpty ? sheet.detail.union(sheet.speech) : sheet.speech
        speech.frame = page.question ? copy : copy.union(sheet.left).union(sheet.right)
        answers[0].frame = sheet.left
        answers[1].frame = sheet.right
      }
      facts.side = sheet.split
      facts.frame = sheet.detail
      facts.setNeedsLayout()
    }

    private func portrait(_ species: Int, entering: Bool) -> UIImage? {
      if entering {
        for path in ["rescue/face\(species).png", "dex/\(species)/face.png"] {
          if let image = UIImage(contentsOfFile: content.appendingPathComponent(path).path) {
            face.layer.magnificationFilter = .linear
            return image
          }
        }
      }
      var pixels = [UInt32](repeating: 0, count: 4096)
      guard learnMovePortrait(&pixels),
        let data = CGDataProvider(data: pixels.withUnsafeBytes { Data($0) } as CFData),
        let image = CGImage(
          width: 64, height: 64, bitsPerComponent: 8, bitsPerPixel: 32,
          bytesPerRow: 256, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
          provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
      else { return nil }
      face.layer.magnificationFilter = .nearest
      return UIImage(cgImage: image)
    }

    private func showTeam(_ p: LearnMove.Page) {
      name.text = p.message
      if p.reminder {
        sub.text = "Move Tutor"
        name.accessibilityLabel = "Move Tutor. \(p.message)"
      } else {
        sub.text = "\(p.badge)   ·   \(p.offered.name)   ·   \(p.offered.type)   ·   \(p.offered.pp) PP"
        name.accessibilityLabel = "\(p.offered.name). \(p.message)"
      }
      for (i, card) in recipients.enumerated() {
        card.isHidden = !p.members.indices.contains(i)
        guard !card.isHidden else { continue }
        card.show(p.members[i], slot: i, selected: p.cursor == i)
        card.isEnabled = p.ready
      }
      back.configure(title: "Cancel", symbol: "arrow.uturn.backward", selected: p.cursor == 7)
      back.accessibilityHint =
        (p.reminder || p.tutor) ? "Return to the Move Tutor." : "Return to the Bag."
      back.isEnabled = p.ready
      commit.alpha = 1
      if p.members.indices.contains(p.cursor) {
        let member = p.members[p.cursor]
        let teach = member.status == CanLearn
        let action = p.reminder ? "Choose " : teach ? "Teach " : "Check "
        commit.configure(
          title: action + member.name, symbol: teach ? "checkmark" : "info.circle", selected: true)
        if p.reminder {
          commit.accessibilityHint = "Ask about this Pokémon’s moves."
        } else {
          commit.accessibilityHint =
            teach
            ? "Teaches \(p.offered.name) if a move slot is free. Otherwise, asks which move to forget."
            : "Shows the game's explanation."
        }
        commit.isEnabled = p.ready
      } else {
        commit.configure(title: "Select a Pokémon", symbol: "person.fill", selected: false)
        commit.isEnabled = false
      }
    }

    private func showPicker(_ p: LearnMove.Page) {
      name.text = p.name
      let blocked = p.mode == LearnBlocked
      for (i, tab) in tabs.enumerated() {
        let active = p.contest == (i == 1)
        tab.tintColor = active ? gold : paper
        tab.accessibilityTraits = active ? [.button, .selected] : .button
        tab.isEnabled = p.ready && !blocked
      }
      if p.recall {
        showRecall(p)
        return
      }
      sub.text = "Lv \(p.level)   ·   Learn \(p.offered.name)?"
      name.accessibilityLabel =
        "\(p.name), level \(p.level). Choose a move to forget for \(p.offered.name)."
      for (i, row) in rows.enumerated() {
        row.show(p.moves[i], row: i, contest: p.contest, selected: p.cursor == i)
        row.isEnabled = p.ready && !blocked
      }
      back.configure(title: "Cancel", symbol: "arrow.uturn.backward", selected: false)
      back.accessibilityHint = "Asks whether to stop learning the new move."
      back.isEnabled = p.ready && !blocked
      back.isHidden = blocked
      let protected = p.cursor != 4 && p.focus.hm && !blocked
      let title: String
      let symbol: String
      if blocked {
        title = "OK"
        symbol = "checkmark"
      } else if protected {
        title = "HM move"
        symbol = "lock.fill"
      } else if p.cursor == 4 {
        title = "Keep moves"
        symbol = "arrow.uturn.backward"
      } else {
        title = "Forget " + p.focus.name
        symbol = "arrow.triangle.swap"
      }
      commit.configure(title: title, symbol: symbol, selected: !protected)
      commit.isEnabled = p.ready && !protected
      commit.alpha = protected ? 0.65 : 1
      if blocked {
        commit.accessibilityHint = "Dismisses the message."
      } else if protected {
        commit.accessibilityHint = cartridgeText(0x085e_a4cb)
      } else if p.cursor == 4 {
        commit.accessibilityHint = back.accessibilityHint
      } else {
        commit.accessibilityHint = "Replaces \(p.focus.name) with \(p.offered.name) immediately."
      }
    }

    private func showRecall(_ p: LearnMove.Page) {
      sub.text = "Lv \(p.level)   ·   Move Tutor"
      name.accessibilityLabel = "\(p.name), level \(p.level). Choose a move to learn."
      while recallRows.count < p.moves.count {
        let i = recallRows.count
        let row = TechniqueRow()
        row.addAction(UIAction { [weak self] _ in self?.send(.inspect(i)) }, for: .touchUpInside)
        choices.addSubview(row)
        recallRows.append(row)
      }
      for (i,row) in recallRows.enumerated() {
        row.isHidden = !p.moves.indices.contains(i)
        guard !row.isHidden else { continue }
        row.show(p.moves[i], row: i, contest: p.contest, selected: p.cursor == i, recall: true)
        row.isEnabled = p.ready
      }
      let exit = p.cursor == p.moves.count
      back.configure(title: "Cancel", symbol: "arrow.uturn.backward", selected: exit)
      back.accessibilityHint = "Ask whether to leave without learning a move."
      back.isEnabled = p.ready
      commit.configure(
        title: exit ? "Select a move" : "Learn " + p.focus.name,
        symbol: "checkmark", selected: !exit)
      commit.accessibilityHint = "Confirm this choice with the Move Tutor."
      commit.isEnabled = p.ready && !exit
      commit.alpha = exit ? 0.65 : 1
    }

    private func showDialogue(_ p: LearnMove.Page) {
      if let offer = p.moves.last {
        name.text = offer.name
        let prefix = !p.badge.isEmpty ? p.badge + "   ·   " : ""
        sub.text = prefix + "\(offer.type)   ·   \(offer.pp) PP"
        name.accessibilityLabel = "\(offer.name), \(offer.type), \(offer.pp) PP"
      } else {
        name.text = p.name
        sub.text = "Move Tutor"
        name.accessibilityLabel = "\(p.name), Move Tutor"
      }
      speech.copy.text = p.message
      speech.arrow.isHidden = !p.waiting
      speech.accessibilityLabel = p.message
      speech.accessibilityTraits = p.question || !p.ready ? .staticText : .button
      speech.accessibilityHint =
        p.question || !p.ready ? nil : p.waiting ? "Continue." : "Hold to read faster."
      speech.isUserInteractionEnabled = p.mode == LearnMessage
      if p.question {
        let stop = p.mode == LearnStop
        for (i, button) in answers.enumerated() {
          button.configure(
            title: i == 0 ? "Yes" : "No", symbol: i == 0 ? "checkmark" : "xmark",
            selected: i == p.cursor)
          button.isEnabled = p.ready
          if p.mode == LearnRecallExit {
            button.accessibilityHint = i == 0 ? "Leave without teaching." : "Return to the move list."
          } else if p.mode == LearnRecallOffer {
            button.accessibilityHint = i == 0 ? "Teach if a move slot is free." : "Return to the move list."
          } else if p.mode == LearnTeach {
            button.accessibilityHint =
              i == 0
              ? cartridgeText(0x085e_9e43).replacingOccurrences(of: "POKéMON", with: "Pokémon")
              : "Return to the Bag."
          } else if i == 0 {
            button.accessibilityHint =
              stop ? "Gives up learning \(p.offered.name)." : "Choose a move to forget."
          } else {
            button.accessibilityHint =
              stop ? "Try learning \(p.offered.name) again." : "Keep all four moves."
          }
        }
      }
    }

    func update(_ model: LearnMove?) {
      menu = model
      speech.model = model
      guard let p = model?.page else {
        guard page != nil else { return }
        isHidden = true
        page = nil
        face.image = nil
        return
      }
      let previous = page
      let entering =
        previous?.picker != p.picker || previous?.recall != p.recall || previous?.species != p.species
        || (!p.recall && previous?.candidate != p.candidate)
      // The move list can stay identical while the core fills the OBJ tiles.
      if p.picker && (entering || face.image == nil) {
        face.image = portrait(p.species, entering: entering)
        if !entering && face.image != nil { paint(face) }
      }
      guard p != previous else { return }
      page = p
      isHidden = false
      shade.alpha = CGFloat(p.dim) / 16
      scroll.isUserInteractionEnabled = p.dim == 0
      scroll.accessibilityElementsHidden = p.dim == 16
      let change = previous?.cursor != p.cursor || previous?.contest != p.contest
      let modeChange = p.mode != previous?.mode
      if modeChange || change || !p.ready {
        // A held finger must not activate an action whose label just changed.
        commit.cancelTracking(with: nil)
        for answer in answers { answer.cancelTracking(with: nil) }
      }
      if entering || modeChange {
        face.isHidden = !p.picker
        marker.isHidden = !p.browsing
        choices.isHidden = !p.recall
        for v in rows { v.isHidden = !p.picker }
        for tab in tabs { tab.isHidden = !p.browsing }
        for v in answers { v.isHidden = !p.question }
        commit.isHidden = !p.browsing && !p.team
        back.isHidden = !p.browsing && !p.team
        speech.isHidden = p.browsing || p.team
        for card in recipients { card.isHidden = !p.team }
        scroll.setContentOffset(.zero, animated: false)
      }
      let detailsChanged = facts.isHidden != (p.team || p.candidate == 0)
      facts.isHidden = p.team || p.candidate == 0
      if p.browsing { showPicker(p) } else if p.team { showTeam(p) } else { showDialogue(p) }
      // A custom accessibility container must drop the old controls when
      // switching surfaces, including the now-hidden Forget action.
      if entering || modeChange || detailsChanged || previous?.moves.count != p.moves.count {
        var readingOrder: [UIView] = [name]
        readingOrder.append(contentsOf: tabs)
        readingOrder.append(contentsOf: p.recall ? recallRows : rows)
        readingOrder.append(contentsOf: recipients)
        readingOrder += [facts, speech, back, commit]
        readingOrder.append(contentsOf: answers)
        panel.accessibilityElements = readingOrder.filter { !$0.isHidden }
      }
      if entering || modeChange || change || previous?.moves != p.moves {
        if !facts.isHidden { facts.show(p) }
        setNeedsLayout()
        layoutIfNeeded()
        if p.recall {
          if p.moves.indices.contains(p.cursor) {
            choices.scrollRectToVisible(recallRows[p.cursor].frame, animated: false)
          }
          if entering || previous?.contest != p.contest {
            for row in recallRows where !row.isHidden && choices.bounds.intersects(row.frame) {
              paint(row)
            }
          }
          if entering {
            back.paint(after: 0.10)
            commit.paint(after: 0.12)
          } else if !facts.isHidden { paint(facts) }
        } else if modeChange && p.team {
          for (i, card) in recipients.enumerated() where !card.isHidden {
            paint(card, delay: Double(i) * 0.025)
          }
          commit.paint(after: 0.10)
        } else if entering && p.picker {
          if face.image != nil { paint(face) }
          for (i, row) in rows.enumerated() { paint(row, delay: Double(i) * 0.022) }
          back.paint(after: 0.10)
          commit.paint(after: 0.12)
        } else if p.picker && change {
          if previous?.contest != p.contest {
            for (i, row) in rows.enumerated() { paint(row, delay: Double(i) * 0.012) }
          }
          paint(facts)
          let item = rows[p.cursor].convert(rows[p.cursor].bounds, to: scroll)
          if !scroll.bounds.contains(item) {
            scroll.scrollRectToVisible(item, animated: !UIAccessibility.isReduceMotionEnabled)
          }
        } else if modeChange && p.question {
          for (i, button) in answers.enumerated() { button.paint(after: Double(i) * 0.035) }
        } else if entering && p.dim == 0 {
          paint(name)
          paint(facts, delay: 0.04)
        }
      }
      guard p.dim == 0, UIAccessibility.isVoiceOverRunning else { return }
      if entering {
        UIAccessibility.post(notification: .screenChanged, argument: name)
      } else if modeChange && p.question || (p.waiting && previous?.waiting != true) {
        UIAccessibility.post(notification: .layoutChanged, argument: speech)
      } else if p.mode == LearnBlocked && modeChange {
        UIAccessibility.post(notification: .announcement, argument: p.message)
      }
    }
  }
#endif
