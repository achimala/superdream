import CoreGraphics
import Foundation

private func hallText<T>(_ text: T) -> String {
  withUnsafeBytes(of: text) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

struct HallCard: Equatable {
  let species, number, gender, level: Int32
  let personality, trainer: UInt32
  let name, nick: String

  init(_ record: HallRecord) {
    species = record.species
    number = record.number
    level = record.level
    gender = record.gender
    trainer = record.trainer
    personality = record.personality
    name = hallText(record.name)
    nick = hallText(record.nick)
  }
}

struct HallPage {
  let signal: HallSignal
  let labels: HallLabels
  let team: [HallCard]
  let age, phaseAge: Int
  var phase: Int { Int(signal.phase) }
  var title: String { hallText(labels.title) }
  var heading: String {
    switch phase {
    case HallSaving: return hallText(labels.saving)
    case HallMember:
      let card = team[Int(signal.index)]
      let mark = card.gender == 0 ? "" : card.gender == 1 ? " ♂" : " ♀"
      return card.nick + mark
    case HallTeam: return hallText(labels.welcome)
    case HallTrainer: return hallText(labels.champion)
    case HallCongrats, HallLeave: return hallText(labels.congrats)
    default: return ""
    }
  }
  var detail: String {
    switch phase {
    case HallSaving: return hallText(labels.power)
    case HallMember:
      let card = team[Int(signal.index)]
      let num = card.number == 0 ? "???" : String(format: "%03d", card.number)
      let id = String(format: "%05d", card.trainer & 65535)
      return
        "\(hallText(labels.number))\(num)  \(card.name)   \(hallText(labels.level))\(card.level)   \(hallText(labels.identifier))\(id)"
    case HallCongrats, HallLeave: return hallText(labels.champion)
    default: return ""
    }
  }
  var trainer: String { hallText(labels.trainer) }
  var caption: String { hallText(labels.name) }
  var rows: [(String, String)] {
    [
      (hallText(labels.identifier), String(format: "%05d", labels.id)),
      (hallText(labels.time), String(format: "%d:%02d", signal.hours, signal.minutes)),
    ]
  }
}

struct CreditFrame {
  struct Line {
    let text: String
    let heading: Bool
  }
  let signal: CreditSignal
  // Fade up the empty road from black while the task builds both riders.
  // The next cartridge palette step after the setup is 2/16.
  let dawn: UInt32?
  var shade: CGFloat {
    guard let dawn else { return CGFloat(signal.fade) / 16 }
    return 1 - min(0.125, (CGFloat(signal.frame &- dawn) + 1) / 64)
  }
  let lines: [Line]
  let roll: [Int32]
  var portraits: [CreditPortrait] {
    let p = signal.portraits
    return [p.0, p.1, p.2].filter { $0.opacity > 0 && $0.scale > 0 }
  }
  // Keep three current portraits and warm the next three. Never upload
  // the entire end-game collection merely to show a pair of creatures.
  var needed: [Int32] {
    let n = min(roll.count, Int(signal.shown))
    return Array(roll[max(0, n - 3)..<min(n + 3, roll.count)])
  }

  init?(_ s: CreditSignal, previous: CreditFrame?) {
    signal = s
    let old = previous.flatMap { s.frame &- $0.signal.frame <= 4 ? $0 : nil }
    if s.loading {
      dawn = old?.dawn ?? s.frame
      lines = []
      roll = []
      return
    }
    dawn = old?.signal.loading == true && s.fade == 16 ? old?.dawn : nil
    if s.page == 0 {
      lines = []
    } else if let old, old.signal.page == s.page {
      lines = old.lines
    } else {
      var records = [CreditLine](repeating: .init(), count: CreditLines)
      guard creditsPage(s.page, &records) else { return nil }
      lines = records.map { Line(text: hallText($0.text), heading: $0.heading) }
    }
    if let old, !old.signal.loading {
      roll = old.roll
    } else if s.shown == CreditSlides && s.cycling {
      roll = []  // the game frees the list during the final ride
    } else {
      var list = [Int32](repeating: 0, count: CreditSlides)
      guard creditsRoll(&list) else { return nil }
      roll = list
    }
    guard portraits.allSatisfy({ roll.indices.contains(Int($0.slide)) }) else { return nil }
  }
}

final class HallOfFame {
  private(set) var page: HallPage?
  private(set) var credits: CreditFrame?
  private(set) var ending: HallFinale?
  private(set) var gate: HallGateSignal?
  var painting: (any HallPainting)? {
    if let gate { return gate }
    return ending
  }
  var visible: Bool { gate != nil || page != nil || credits != nil || ending != nil }
  var ready: Bool { page?.signal.ready == true || ending?.state.ready == true }
  private var tapped = false

  func reset() {
    gate = nil
    page = nil
    credits = nil
    ending = nil
    tapped = false
  }

  func sample() {
    var entrance = HallGateSignal()
    if hallEntrance(&entrance) {
      reset()
      gate = entrance
      return
    }
    gate = nil
    var s = HallSignal()
    guard hallRead(&s) else {
      page = nil
      var final = HallEnding()
      if hallEnding(&final), let scene = HallFinale(final, previous: ending) {
        credits = nil
        if !final.ready || ending?.state.ready != true { tapped = false }
        ending = scene
        return
      }
      ending = nil
      tapped = false
      var live = CreditSignal()
      credits = creditsRead(&live) ? CreditFrame(live, previous: credits) : nil
      return
    }
    ending = nil
    credits = nil
    if let old = page?.signal,
      old.count != s.count || s.frame &- old.frame > 1
        || s.phase < old.phase && s.index <= old.index
    {
      reset()
    }
    var labels = HallLabels()
    if let old = page {
      labels = old.labels
    } else if !hallLabels(&labels) {
      reset()
      return
    }
    var team = page?.team ?? []
    if s.phase >= HallSaving && team.isEmpty {
      var records = [HallRecord](repeating: .init(), count: 6)
      guard hallRecords(&records) else {
        reset()
        return
      }
      team = records.prefix(Int(s.count)).map(HallCard.init)
    }
    guard s.phase < HallSummon || team.indices.contains(Int(s.index)) else {
      reset()
      return
    }
    let delta = Int(s.frame &- (page?.signal.frame ?? s.frame))
    let age = (page?.age ?? 0) + delta
    let same = s.phase == page?.signal.phase && s.index == page?.signal.index
    var phaseAge = same ? (page?.phaseAge ?? 0) + delta : 0
    if s.phase == HallRegister {
      // Ball sprites are removed just before the registration flash.
      s.loaded = max(s.loaded, page?.signal.loaded ?? 0)
    } else if s.phase == HallMember || s.phase == HallTrainer || s.phase == HallTeam {
      phaseAge = Int(s.elapsed)
    } else if page == nil && s.phase == HallSummon {
      phaseAge = 60
    }
    if let old = page?.signal, old.phase >= HallCongrats {
      s.hours = old.hours
      s.minutes = old.minutes
    }
    if !s.ready { tapped = false }
    page = HallPage(signal: s, labels: labels, team: team, age: age, phaseAge: phaseAge)
  }

  func advance() { tapped = ready }

  func input(_ pad: Pad) -> Pad {
    defer { tapped = false }
    guard tapped, ready, pad.keys == 0, pad.taps == 0, pad.digital == 0
    else { return pad }
    return Pad(taps: 1)
  }
}

// Keep the team and the card in the unobscured space. The arena itself
// continues behind the controls and all the way to the edge of the display.
struct HallLayout {
  let bounds, stage, title, ribbon, card, advance: CGRect
  let journey, lines: CGRect
  init(bounds: CGRect, area: CGRect) {
    self.bounds = bounds
    let textHeight = min(174, max(72, area.height * 0.39))
    lines = CGRect(x: area.minX, y: area.maxY - textHeight, width: area.width, height: textHeight)
    journey = CGRect(x: area.minX, y: area.minY, width: area.width, height: lines.minY - area.minY)
    let width = min(590, area.width * 0.95)
    let header = min(66, max(26, area.height * 0.14))
    let footer = min(108, max(60, area.height * 0.23))
    title = CGRect(x: area.midX - width / 2, y: area.minY, width: width, height: header)
    ribbon = CGRect(x: title.minX, y: area.maxY - footer, width: width, height: footer)
    advance = CGRect(x: ribbon.maxX - 48, y: ribbon.midY - 24, width: 48, height: 48)
    stage = CGRect(x: area.minX, y: title.maxY, width: area.width, height: ribbon.minY - title.maxY)
    let w = min(222, stage.width * 0.48, stage.height * 1.36)
    let h = min(w * 0.79, stage.height * 0.92)
    card = CGRect(x: stage.midX - w, y: stage.midY - h / 2, width: w, height: h)
  }
}

// The pause between the last ride and the wordmark belongs to the team.
// One jewel per party member, cut and positioned from its personality.
struct HallFinale {
  let state: HallEnding
  let mark: CGPath?

  init?(_ s: HallEnding, previous: HallFinale?) {
    state = s
    guard s.title else {
      mark = nil
      return
    }
    if let old = previous, s.frame &- old.state.frame <= 1, let path = old.mark {
      mark = path
      return
    }
    let ink = withUnsafeBytes(of: s.ink) { Array($0) }
    let path = CGMutablePath()
    for y in 0..<40 {
      var start: Int?
      for x in 0...192 {
        let lit = x < 192 && ink[y * 24 + x / 8] & (1 << (x % 8)) != 0
        if lit && start == nil { start = x }
        if !lit, let left = start {
          path.addRect(CGRect(x: left, y: y, width: x - left, height: 1))
          start = nil
        }
      }
    }
    guard !path.isEmpty else { return nil }
    mark = path
  }

  // Draw in top-left coordinates, both on the phone and in the replay.
  func draw(_ c: CGContext, layout g: HallLayout, reduced: Bool) {
    let area = g.journey.union(g.lines)
    let w = g.bounds.width
    let h = g.bounds.height
    let cx = area.midX
    let span = min(area.width * 0.79, area.height * 1.72, 520)
    let horizon = area.midY + area.height * 0.19
    let t = reduced ? 0 : CGFloat(state.frame) / 60
    func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
      CGColor(
        red: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
        blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
    func wash(_ colors: [Int], _ top: CGFloat, _ bottom: CGFloat) {
      let ramp = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: colors.map { color($0) } as CFArray, locations: nil)!
      c.drawLinearGradient(
        ramp, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom), options: [])
    }
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    func facet(_ points: [CGPoint], _ ink: CGColor) {
      c.setFillColor(ink)
      c.addLines(between: points)
      c.fillPath()
    }
    c.saveGState()
    c.setFillColor(color(0x071329))
    c.fill(g.bounds)
    wash([0x060e26, 0x11294a, 0x166066, 0x69cead, 0xffdb95], 0, horizon)
    wash([0x267577, 0x103553, 0x060e26], horizon, h)
    for i in 1...84 {
      let x = CGFloat(i * 163 % 257) / 257 * w
      let y = CGFloat(i * i * 29 % 233) / 233 * horizon
      let r = CGFloat(i % 3 + 1) * 0.32
      c.setFillColor(color(0xfff1ce, 0.52 + 0.28 * sin(t + CGFloat(i))))
      c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }
    for layer in 0...2 {
      var ridge = [point(0, horizon)]
      for i in 0...28 {
        let x = CGFloat(i) / 28 * w
        let depth = abs(x - cx) / w
        let peak = 0.62 + 0.19 * sin(CGFloat(i * 7 + layer * 2)) + 0.11 * cos(CGFloat(i * 17))
        ridge.append(point(x, horizon - depth * peak * area.height * CGFloat(3 - layer) * 0.21))
      }
      facet(ridge + [point(w, horizon)], color([0x478885, 0x235465, 0x102d44][layer]))
    }
    for i in 1...45 {
      let f = CGFloat(i) / 46
      let x = cx + span * (0.04 + 0.28 * f) * sin(CGFloat(i * 11) + t * 0.5)
      let width = span * (0.03 + 0.13 * f)
      c.setFillColor(color(0xffe7ac, (1 - f) * 0.53))
      c.fill(CGRect(x: x - width / 2, y: horizon + f * f * (h - horizon), width: width, height: 1))
    }
    let center = area.midY - area.height * 0.065
    let team = withUnsafeBytes(of: state.party) {
      Array($0.bindMemory(to: UInt32.self).prefix(Int(state.count)))
    }
    let radius = min(span * 0.052, 19) * (state.title ? 0.42 : 1)
    let gems = team.enumerated().map { i, seed in
      let f = CGFloat(2 * i + 1 - team.count) / CGFloat(team.count)
      let offset = CGFloat(seed & 255) / 255 - 0.5
      return point(
        cx + f * span * (state.title ? 0.24 : 0.48),
        center + radius * (abs(f) * 1.6 + offset - 0.8) - (state.title ? span * 0.19 : 0))
    }
    c.setStrokeColor(color(0xffdf94, 0.55))
    c.setLineWidth(0.8)
    c.addLines(between: gems)
    c.strokePath()
    for (i, p) in gems.enumerated() {
      let r = radius * (1 + 0.06 * sin(1.5 * t + CGFloat(i)))
      let a = point(p.x, p.y - 1.5 * r)
      let b = point(p.x + r, p.y)
      let d = point(p.x, p.y + 1.5 * r)
      let e = point(p.x - r, p.y)
      let cut = point(p.x + r * (CGFloat(team[i] >> 8 & 15) / 22 - 0.34), p.y - r * 0.18)
      facet([a, b, cut], color(0x6afadd))
      facet([b, d, cut], color(0x138b88))
      facet([d, e, cut], color(0x31d9ad))
      facet([e, a, cut], color(0xfff5cd))
    }
    if let mark {
      c.saveGState()
      c.translateBy(x: cx - span / 2, y: center - span * 20 / 192)
      c.scaleBy(x: span / 192, y: span / 192)
      c.addPath(mark)
      c.setFillColor(color(0x062738))
      c.fillPath()
      c.translateBy(x: 0, y: -1.5)
      c.addPath(mark)
      c.clip()
      wash([0xfffbe3, 0xffe2a0, 0xe5ab52], 0, 40)
      c.restoreGState()
    }
    let shade = state.loading > 0 ? 1 - CGFloat(state.loading) / 24 : CGFloat(state.fade) / 16
    c.setFillColor(color(state.leaving ? 0xffffff : 0, shade))
    c.fill(g.bounds)
    c.restoreGState()
  }
}

// Both full-screen paintings sit behind the ordinary cartridge controls.
protocol HallPainting {
  func draw(_ c: CGContext, layout: HallLayout, reduced: Bool)
}

extension HallFinale: HallPainting {}

extension HallGateSignal: HallPainting {
  // The League seal closes with the outgoing palette. The new map's
  // loader opens its center, ringed by the same party jewels as the finale.
  func draw(_ c: CGContext, layout g: HallLayout, reduced: Bool) {
    let area = g.journey.union(g.lines)
    let r = min(area.width, area.height) * 0.32
    let center = CGPoint(x: area.midX, y: area.midY)
    let close = CGFloat(fade) / 16
    let open = reduced ? 0 : min(1, CGFloat(stage) / 9)
    let gold = CGColor(red: 1, green: 0.81, blue: 0.44, alpha: 1)
    let ink = CGColor(red: 0.025, green: 0.05, blue: 0.13, alpha: 1)
    let jade = CGColor(red: 0.06, green: 0.54, blue: 0.51, alpha: 1)
    let light = CGColor(red: 0.42, green: 0.98, blue: 0.87, alpha: 1)
    let ivory = CGColor(red: 1, green: 0.96, blue: 0.83, alpha: 1)
    c.saveGState()
    c.setFillColor(ink)
    c.fill(g.bounds)
    let glow = CGGradient(
      colorsSpace: CGColorSpaceCreateDeviceRGB(),
      colors: [jade, ink] as CFArray, locations: nil)!
    c.drawRadialGradient(
      glow, startCenter: center, startRadius: 0, endCenter: center,
      endRadius: r * (1.5 + close - open), options: [])
    c.translateBy(x: center.x, y: center.y)
    c.scaleBy(x: r, y: r)
    func ring(_ radius: CGFloat, _ width: CGFloat, _ color: CGColor) {
      c.setStrokeColor(color)
      c.setLineWidth(width)
      c.strokeEllipse(in: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
    }
    ring(1.17, 0.009, gold)
    ring(1.12, 0.025, ink)
    ring(0.82, 0.012, gold)
    let gap = reduced ? 0 : 0.18 * (1 - close)
    for side in [CGFloat(1), -1] {
      c.saveGState()
      c.scaleBy(x: 1, y: side)
      c.translateBy(x: 0, y: gap)
      c.addArc(
        center: .zero, radius: 0.57, startAngle: 0.08, endAngle: .pi - 0.08, clockwise: false)
      c.closePath()
      c.setFillColor(side > 0 ? ink : jade)
      c.setStrokeColor(gold)
      c.setLineWidth(0.026)
      c.drawPath(using: .fillStroke)
      c.restoreGState()
    }
    ring(0.18, 0.14, ink)
    ring(0.18, 0.028, gold)
    let core = 0.1 + open * 0.05
    c.setFillColor(loading ? ivory : light)
    c.fillEllipse(in: CGRect(x: -core, y: -core, width: 2 * core, height: 2 * core))
    let seeds = withUnsafeBytes(of: party) { Array($0.bindMemory(to: UInt32.self)) }
    for i in 0..<Int(count) {
      c.saveGState()
      c.rotate(by: 2 * .pi * CGFloat(i) / CGFloat(count))
      c.translateBy(x: 0, y: -0.97)
      let cut = CGPoint(x: CGFloat(seeds[i] >> 8 & 15) / 200 - 0.0375, y: -0.025)
      let edges = [
        CGPoint(x: 0, y: -0.14), CGPoint(x: 0.1, y: 0),
        CGPoint(x: 0, y: 0.14), CGPoint(x: -0.1, y: 0),
      ]
      for (j, color) in [light, jade, ink, ivory].enumerated() {
        c.setFillColor(color)
        c.addLines(between: [edges[j], edges[(j + 1) % 4], cut])
        c.fillPath()
      }
      c.restoreGState()
    }
    c.restoreGState()
  }
}
