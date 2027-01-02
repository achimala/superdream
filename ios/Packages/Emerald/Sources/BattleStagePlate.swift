import UIKit

private func tone(_ value: Int, _ alpha: CGFloat = 1) -> UIColor {
  UIColor(red: CGFloat(value >> 16) / 255, green: CGFloat(value >> 8 & 255) / 255,
          blue: CGFloat(value & 255) / 255, alpha: alpha)
}
private func plateFont(_ size: CGFloat) -> UIFont {
  UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size) ?? .boldSystemFont(ofSize: size)
}

// What the cartridge prints in one health box.
struct StageCard: Equatable {
  var name = ""
  var owner: String?       // named only when four trainers share the field
  var gender: Int32 = 0
  var level: Int32 = 1, hp: Int32 = 1, maxHP: Int32 = 1
  var condition = ""
  var experience: Float?   // the player's own fighters
  var ally = true
  var caught = false
  var seat: String?        // spoken place in a double battle

  static func condition(_ status: UInt32) -> String {
    if status & 7 != 0 { return "SLP" }
    if status & 0x88 != 0 { return "PSN" }
    if status & 16 != 0 { return "BRN" }
    if status & 32 != 0 { return "FRZ" }
    if status & 64 != 0 { return "PAR" }
    return ""
  }
  var spokenValue: String {
    var parts = [seat ?? (ally ? "Ally" : "Opponent")]
    if gender > 0 { parts.append(gender == 1 ? "male" : "female") }
    if caught { parts.append("caught") }
    parts.append("level \(level)")
    parts.append("\(hp) of \(maxHP) HP")
    let words = ["SLP": "asleep", "PSN": "poisoned", "BRN": "burned", "FRZ": "frozen", "PAR": "paralyzed",
                 "CNF": "confused", "BIDE": "biding", "FOCUS": "focused"]
    if !condition.isEmpty { parts.append(words[condition] ?? condition) }
    if let experience { parts.append("\(Int(experience * 100)) percent to the next level") }
    return parts.joined(separator: ", ")
  }
}

// One stroke of ink above a fighter, with a flick of the brush toward it.
final class StagePlate: UIControl {
  static let height: CGFloat = 41
  private let caughtMark = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))
  private let ink = CAShapeLayer(), tail = CAShapeLayer()
  private let name = UILabel(), sex = UILabel(), level = UILabel(), score = UILabel(), flag = UILabel()
  private let channel = CALayer(), lag = CALayer(), fill = CALayer()
  private let road = CALayer(), distance = CALayer()
  private(set) var card = StageCard()
  private var struck = -10.0
  // Someone is losing or regaining health here right now.
  var stirring: Bool { CACurrentMediaTime() - struck < 1.4 }
  private var identity = ""
  private var lit = false
  private var fraction: CGFloat = 1
  var press: (() -> Void)?

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    isAccessibilityElement = true
    for shape in [tail, ink] {
      shape.fillColor = tone(0x08141e, 0.88).cgColor
      layer.addSublayer(shape)
    }
    layer.shadowOpacity = 0.35
    layer.shadowOffset = CGSize(width: 0, height: 3)
    layer.shadowRadius = 5
    for v in [name, sex, level, score, flag] {
      v.isUserInteractionEnabled = false
      addSubview(v)
    }
    caughtMark.tintColor = tone(0xffdc8e)
    caughtMark.isAccessibilityElement = false
    caughtMark.isHidden = true
    addSubview(caughtMark)
    name.font = plateFont(18)
    name.textColor = tone(0xfffcf2)
    name.adjustsFontSizeToFitWidth = true
    name.minimumScaleFactor = 0.6
    sex.font = .systemFont(ofSize: 11, weight: .black)
    level.font = plateFont(13)
    level.textColor = tone(0xffdc8e)
    level.textAlignment = .right
    score.font = .monospacedDigitSystemFont(ofSize: 10, weight: .bold)
    score.textColor = tone(0xe2eff4)
    score.textAlignment = .right
    flag.font = plateFont(12)
    flag.textColor = tone(0xffca70)
    let slant = CGAffineTransform(a: 1, b: 0, c: -0.32, d: 1, tx: 0, ty: 0)
    for (track, bars) in [(channel, [lag, fill]), (road, [distance])] {
      track.backgroundColor = tone(0x02080f).cgColor
      track.masksToBounds = true
      track.setAffineTransform(slant)
      layer.addSublayer(track)
      for bar in bars {
        bar.anchorPoint = CGPoint(x: 0, y: 0.5)
        track.addSublayer(bar)
      }
    }
    lag.backgroundColor = tone(0xff9558).cgColor
    distance.backgroundColor = tone(0x68baff).cgColor
    addAction(UIAction { [weak self] _ in self?.press?() }, for: .touchUpInside)
    isUserInteractionEnabled = false
  }
  required init?(coder: NSCoder) { fatalError() }

  override func accessibilityActivate() -> Bool {
    guard isUserInteractionEnabled, let press else { return false }
    press()
    return true
  }

  var width: CGFloat { card.owner == nil ? 140 : 156 }

  func show(_ next: StageCard, identity key: String, selected: Bool = false) {
    let fresh = key != identity
    guard fresh || next != card || selected != lit else { return }
    let old = card
    identity = key
    card = next
    lit = selected
    let title = NSMutableAttributedString(string: next.name.uppercased())
    if let owner = next.owner {
      title.append(NSAttributedString(string: "  " + owner, attributes: [
        .font: plateFont(13), .foregroundColor: tone(next.ally ? 0x93efd0 : 0xffb29a)]))
    }
    caughtMark.isHidden = !next.caught
    name.attributedText = title
    name.textColor = tone(selected ? 0xffdc82 : 0xfffcf2)
    sex.text = next.gender == 1 ? "♂" : next.gender == 2 ? "♀" : nil
    sex.textColor = tone(next.gender == 1 ? 0x7cc4ff : 0xff9db4)
    level.text = "Lv. \(next.level)"
    score.text = "\(next.hp)/\(next.maxHP)"
    flag.text = next.condition
    accessibilityLabel = next.name
    accessibilityValue = next.spokenValue
    accessibilityTraits = isUserInteractionEnabled ? .button : .staticText
    if selected { accessibilityTraits.insert(.selected) }
    fraction = CGFloat(next.hp) / CGFloat(max(1, next.maxHP))
    fill.backgroundColor = tone(fraction < 0.24 ? 0xff504e : fraction < 0.5 ? 0xffbf44 : 0x7bf7bd).cgColor
    let from = fill.presentation()?.bounds.width ?? fill.bounds.width
    let trace = max(from, lag.presentation()?.bounds.width ?? from)
    let walked = distance.presentation()?.bounds.width ?? distance.bounds.width
    setNeedsLayout()
    layoutIfNeeded()
    fill.removeAnimation(forKey: "drain")
    lag.removeAnimation(forKey: "drain")
    if !fresh, next.hp != old.hp { struck = CACurrentMediaTime() }
    guard !fresh, !UIAccessibility.isReduceMotionEnabled else {
      distance.removeAnimation(forKey: "drain")
      return
    }
    if from != fill.bounds.width {
      // The cartridge moves its bar a point at a time. Follow such steps as
      // they come, only the pale trace behind them takes its time.
      if abs(next.hp - old.hp) > max(2, next.maxHP / 40) { run(fill, from, 0.16) }
      run(lag, max(trace, fill.bounds.width), 0.52)
    }
    if let now = next.experience, let then = old.experience, now != then || next.level != old.level {
      run(distance, next.level > old.level ? 0 : walked, 0.8)
    }
  }
  private func run(_ bar: CALayer, _ from: CGFloat, _ time: Double) {
    let sweep = CABasicAnimation(keyPath: "bounds.size.width")
    sweep.fromValue = from
    sweep.toValue = bar.bounds.width
    sweep.duration = time
    sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    bar.add(sweep, forKey: "drain")
  }
  func settle() {
    for bar in [fill, lag, distance] { bar.removeAllAnimations() }
  }

  // Horizontal position of the flick and how far it reaches, in this view.
  func point(at x: CGFloat, reach: CGFloat) {
    let w = bounds.width, h = bounds.height
    guard w > 40 else { return }
    let foot = min(w - 26, max(24, x))
    let tip = CGPoint(x: min(w - 6, max(4, x)), y: h + min(9, max(3, reach)))
    let p = CGMutablePath()
    p.move(to: CGPoint(x: foot - 9, y: h - 5))
    p.addQuadCurve(to: tip, control: CGPoint(x: foot - 3, y: h - 1))
    p.addQuadCurve(to: CGPoint(x: foot + 8, y: h - 6), control: CGPoint(x: foot + 4, y: h - 1))
    p.closeSubpath()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    tail.path = p
    CATransaction.commit()
  }

  private static func stroke(_ w: CGFloat, _ h: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 9, y: 3.5))
    p.addCurve(to: CGPoint(x: w - 1, y: 0.5), control1: CGPoint(x: w * 0.3, y: 1.4),
               control2: CGPoint(x: w * 0.7, y: 0.2))
    p.addLine(to: CGPoint(x: w - 5.5, y: h * 0.30))
    p.addLine(to: CGPoint(x: w - 3, y: h * 0.33))
    p.addCurve(to: CGPoint(x: w - 12, y: h - 4.5), control1: CGPoint(x: w - 6, y: h * 0.55),
               control2: CGPoint(x: w - 8, y: h * 0.8))
    p.addCurve(to: CGPoint(x: 1, y: h - 1.5), control1: CGPoint(x: w * 0.66, y: h - 3.4),
               control2: CGPoint(x: w * 0.3, y: h - 2.6))
    p.addLine(to: CGPoint(x: 5, y: h * 0.72))
    p.addLine(to: CGPoint(x: 2.4, y: h * 0.69))
    p.closeSubpath()
    // Two dry bristles off the loaded end, one off the lift.
    for (x, y, len, drop) in [(CGFloat(0.02), CGFloat(1.2), CGFloat(0.27), CGFloat(1.6)),
                              (0.60, h + 0.4, 0.31, -1.1), (0.05, h + 1.1, 0.20, -0.8)] {
      p.move(to: CGPoint(x: w * x, y: y))
      p.addQuadCurve(to: CGPoint(x: w * (x + len), y: y - drop),
                     control: CGPoint(x: w * (x + len * 0.5), y: y - drop * 0.2 - 0.9))
      p.addLine(to: CGPoint(x: w * (x + len * 0.3), y: y + 1.1))
      p.closeSubpath()
    }
    return p
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let w = bounds.width, h = bounds.height
    guard w > 40 else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    ink.path = Self.stroke(w, h)
    ink.fillColor = tone(lit ? 0x1d3149 : 0x08141e, lit ? 0.95 : 0.88).cgColor
    tail.fillColor = ink.fillColor
    layer.shadowPath = ink.path
    let left: CGFloat = 13, right = w - 14
    let nameStart = left + (card.caught ? 14 : 0)
    caughtMark.frame = CGRect(x: left, y: 7, width: 12, height: 12)
    let mark: CGFloat = card.gender > 0 ? 12 : 0
    let lv = min(46, level.intrinsicContentSize.width + 2)
    level.frame = CGRect(x: right - lv + 1, y: 6, width: lv, height: 15)
    let room = right - lv - 4 - nameStart - mark
    let size = min(room, name.intrinsicContentSize.width + 1)
    name.frame = CGRect(x: nameStart, y: 3, width: size, height: 20)
    sex.frame = CGRect(x: nameStart + size + 2, y: 5, width: 13, height: 16)
    let numbers = score.intrinsicContentSize.width + 2
    score.frame = CGRect(x: right - 3 - numbers, y: 22, width: numbers, height: 13)
    let tag: CGFloat = card.condition.isEmpty ? 0 : min(38, flag.intrinsicContentSize.width + 6)
    flag.frame = CGRect(x: left - 1, y: 21, width: tag, height: 15)
    let span = right - 3 - numbers - 6 - left - tag
    channel.bounds = CGRect(x: 0, y: 0, width: span, height: 6)
    channel.position = CGPoint(x: left + tag + span / 2, y: 28.5)
    for bar in [lag, fill] {
      bar.position = CGPoint(x: 0, y: 3)
      bar.bounds = CGRect(x: 0, y: 0, width: span * fraction, height: 6)
    }
    road.isHidden = card.experience == nil
    let run = right - 6 - left
    road.bounds = CGRect(x: 0, y: 0, width: run, height: 2)
    road.position = CGPoint(x: left + run / 2 - 2, y: 35.6)
    distance.position = CGPoint(x: 0, y: 1)
    distance.bounds = CGRect(x: 0, y: 0, width: run * CGFloat(card.experience ?? 0), height: 2)
    CATransaction.commit()
  }
}

// Settles the plates over their owners. Works from resting marks and the
// already damped camera, so breathing and recoil never reach the lettering.
final class StageBoard {
  struct Item {
    var plate: StagePlate
    var crown: CGPoint?     // top of the resting body
    var face: CGRect?       // what must stay clear
    var body: CGRect?       // kept clear of everyone else's plate
    var visible = true
    var home: CGRect?       // fixed place, when there is no body to follow
  }
  /// Whole plates fade with a staged move, on top of their own coming and going.
  var veil: CGFloat = 1
  private struct Rest { var center: CGPoint; var alpha: CGFloat }
  private var rests = [ObjectIdentifier: Rest]()
  private static let air: CGFloat = 9

  /// Where the bodies and their plates are, for whoever writes over the picture.
  static private(set) var taken = [CGRect]()

  func reset() {
    if !rests.isEmpty { Self.taken = [] }
    rests.removeAll()
  }

  func settle(_ items: [Item], in area: CGRect, avoiding: [CGRect] = [], calm: Bool, quiet: Bool) {
    guard area.width > 120, area.height > 60 else { return }
    let margin: CGFloat = 5
    var boxes = items.map { item -> CGRect in
      let size = CGSize(width: item.plate.width, height: StagePlate.height)
      let p = item.crown ?? CGPoint(x: area.midX, y: area.minY)
      return CGRect(x: p.x - size.width / 2, y: p.y - Self.air - size.height,
                    width: size.width, height: size.height)
    }
    let live = items.indices.filter { items[$0].visible && items[$0].crown != nil }
    let field = area.insetBy(dx: 2, dy: 0)
    func clamp(_ r: CGRect) -> CGRect {
      CGRect(x: min(max(r.minX, field.minX), field.maxX - r.width),
             y: min(max(r.minY, field.minY), field.maxY - r.height - 8), width: r.width, height: r.height)
    }
    for i in live { boxes[i] = clamp(boxes[i]) }
    for _ in 0..<14 {
      for a in live {
        for b in live where b > a {
          let over = boxes[a].insetBy(dx: -margin, dy: -margin).intersection(boxes[b])
          guard !over.isNull, over.width > 0, over.height > 0 else { continue }
          // Whoever stands further up the screen keeps the higher plate.
          let high = items[a].crown!.y < items[b].crown!.y ? a : b
          let low = high == a ? b : a
          if over.height <= over.width * 0.8 {
            boxes[high].origin.y -= over.height * 0.5
            boxes[low].origin.y += over.height * 0.5
          } else {
            let west = boxes[a].midX < boxes[b].midX ? a : b
            boxes[west].origin.x -= over.width * 0.5
            boxes[west == a ? b : a].origin.x += over.width * 0.5
          }
        }
      }
      for a in live {
        // Lean away from another body, but stay over your own.
        for b in items.indices where b != a {
          guard let body = items[b].body else { continue }
          let over = boxes[a].insetBy(dx: -3, dy: -3).intersection(body)
          guard !over.isNull, over.width > 0, over.height > 0 else { continue }
          let crown = items[a].crown!.x, room = boxes[a].width * 0.5 - 16
          let way: CGFloat = boxes[a].midX < body.midX ? -1 : 1
          let x = boxes[a].midX + way * over.width
          boxes[a].origin.x = min(crown + room, max(crown - room, x)) - boxes[a].width / 2
        }
        let faces = items.indices.compactMap { items[$0].face } + avoiding
        for face in faces {
          let over = boxes[a].intersection(face)
          guard !over.isNull, over.width > 1, over.height > 1 else { continue }
          if over.height <= over.width {
            boxes[a].origin.y += boxes[a].midY < face.midY ? -over.height : over.height
          } else {
            boxes[a].origin.x += boxes[a].midX < face.midX ? -over.width : over.width
          }
        }
        boxes[a] = clamp(boxes[a])
      }
    }
    Self.taken = live.map { boxes[$0] } + items.filter { $0.visible }.compactMap(\.body)
    for (i, item) in items.enumerated() {
      let key = ObjectIdentifier(item.plate)
      var shown = item.visible && item.crown != nil
      if let crown = item.crown, !area.insetBy(dx: -46, dy: -70).contains(crown) { shown = false }
      let goal = CGPoint(x: boxes[i].midX, y: boxes[i].midY)
      var rest = rests[key] ?? Rest(center: goal, alpha: 0)
      if rest.alpha < 0.02 || quiet {
        rest.center = goal
      } else {
        let k: CGFloat = calm ? 0.11 : 0.16
        rest.center.x += (goal.x - rest.center.x) * k
        rest.center.y += (goal.y - rest.center.y) * k
      }
      let target: CGFloat = shown ? 1 : 0
      rest.alpha += quiet ? target - rest.alpha : max(-0.09, min(0.07, target - rest.alpha))
      rests[key] = rest
      let size = CGSize(width: item.plate.width, height: StagePlate.height)
      if item.plate.bounds.size != size { item.plate.bounds = CGRect(origin: .zero, size: size) }
      let scale = UIScreen.main.scale
      item.plate.center = CGPoint(x: (rest.center.x * scale).rounded() / scale,
                                  y: (rest.center.y * scale).rounded() / scale + 0.5)
      item.plate.alpha = rest.alpha * veil
      item.plate.isHidden = rest.alpha < 0.01
      if let crown = item.crown {
        item.plate.point(at: crown.x - rest.center.x + size.width / 2,
                         reach: crown.y - rest.center.y - size.height / 2)
      }
    }
  }
}
