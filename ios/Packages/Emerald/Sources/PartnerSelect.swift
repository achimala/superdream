import CoreGraphics
import CoreText
import Foundation
import ImageIO

#if canImport(UIKit)
  import UIKit
#endif

private func partnerText<T>(_ value: T) -> String {
  withUnsafeBytes(of: value) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

final class PartnerSelect {
  struct Member: Equatable {
    let mon: PartyMember
    let mark: String
    let rank: Int
    let eligible: Bool

    init(_ m: PartnerMember) {
      mon = PartyMember(
        name: partnerText(m.name), level: m.level, icon: m.icon, hp: m.hp, maxHP: m.maxHP,
        status: m.status, held: m.held)
      mark = partnerText(m.mark)
      rank = Int(m.rank)
      eligible = m.eligible
    }

    var description: String {
      if mon.egg { return mon.name }
      let health = "\(mon.hp) of \(mon.maxHP) HP"
      return "\(mon.name), level \(mon.level), \(health)" + (mon.condition.map { ", " + $0 } ?? "")
        + (mon.held ? ", holding an item" : "")
    }
  }

  struct Action: Equatable {
    let id: Int32
    let title: String
  }

  struct Page: Equatable {
    let phase: PartnerPhase
    let members: [Member]
    let slot, cursor, limit: Int
    let partner, prompt, confirm, cancel: String
    let tower: Bool
    var roster: Bool { phase == PartnerRoster || phase == PartnerArriving }
    var heading: String { tower ? partner : "WITH " + partner }
    let actions: [Action]
    var departing = false

    var order: [Int] {
      (1...limit).compactMap { rank in members.firstIndex { $0.rank == rank } }
    }
  }

  private let directory: URL
  private var rows = [PartnerMember](repeating: PartnerMember(), count: 6)
  private(set) var portraits = [UInt32: CGImage]()
  private(set) var page: Page?
  struct Formation: Equatable {
    let members: [Member]
    let partner, challenge: String
    let spread: CGFloat
  }

  private(set) var formation: Formation?
  var visible: Bool { page != nil || formation != nil }
  private var suspended = false, ready = false
  private var target: Int?
  private var remaining = 0

  // The live picker can also be sampled independently of the automatic
  // registration screens, which have no menu task or selectable commands.
  private let includeRegistrationTransitions: Bool

  init(directory: URL = content, includeRegistrationTransitions: Bool = false) {
    self.directory = directory
    self.includeRegistrationTransitions = includeRegistrationTransitions
  }

  private func portrait(_ icon: UInt32, slot: Int) -> CGImage? {
    for path in ["rescue/face\(icon).png", "dex/\(icon)/face.png"] where icon != 412 {
      let url = directory.appendingPathComponent(path)
      if FileManager.default.fileExists(atPath: url.path),
        let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
      {
        return image
      }
    }
    // An Egg or a missing portrait pack still has the actual Party OBJ.
    var pixels = [UInt32](repeating: 0, count: 1024)
    guard partnerSelectIcon(Int32(slot), &pixels), pixels.contains(where: { $0 != 0 }),
      let provider = CGDataProvider(data: pixels.withUnsafeBytes { Data($0) } as CFData)
    else { return nil }
    return CGImage(
      width: 32, height: 32, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 128,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  private func loadPortraits(_ members: [Member]) -> Bool {
    for (slot, member) in members.enumerated() where portraits[member.mon.icon] == nil {
      guard let image = portrait(member.mon.icon, slot: slot) else {
        reset()
        return false
      }
      portraits[member.mon.icon] = image
    }
    return true
  }

  func sample() {
    var lineup = PartnerLineup()
    if partnerLineupRead(&lineup, &rows) {
      target = nil
      page = nil
      let members = rows.prefix(Int(lineup.count)).map(Member.init)
      guard loadPortraits(members) else { return }
      let challenge =
        members.count == 3
        ? "Battle order"
        : "VS  " + partnerText(lineup.opponent) + "  &  " + partnerText(lineup.opponentB)
      formation = Formation(
        members: members, partner: partnerText(lineup.partner),
        challenge: challenge, spread: CGFloat(lineup.spread) / 256)
      return
    }
    var s = PartnerSelectState()
    if !partnerSelectRead(&s, &rows) {
      guard includeRegistrationTransitions, partnerRegistrationRead(&s, &rows),
        s.phase != PartnerRedraw
          || (page?.phase == PartnerArriving && page?.members.count == Int(s.count)
            && page?.slot == Int(s.slot))
      else {
        if visible { reset() }
        return
      }
    }
    if s.phase == PartnerConfirmed {
      target = nil
      page = nil
      let entries = rows.prefix(Int(s.count)).filter { $0.rank > 0 }.sorted { $0.rank < $1.rank }
      let members = entries.map(Member.init)
      guard loadPortraits(members) else { return }
      formation = Formation(
        members: members, partner: "", challenge: partnerText(s.partner), spread: 0)
      return
    }
    if formation != nil { reset() }
    ready = s.ready
    suspended = s.phase == PartnerArriving || s.phase == PartnerRedraw || s.phase == PartnerLeaving
    if s.phase == PartnerRedraw || s.phase == PartnerLeaving {
      target = nil
      if s.phase == PartnerLeaving { page?.departing = true }
      return
    }
    let members = rows.prefix(Int(s.count)).map(Member.init)
    guard loadPortraits(members) else { return }
    let actions = [s.actions.0, s.actions.1, s.actions.2].prefix(Int(s.actionCount)).map {
      Action(id: $0.id, title: partnerText($0.title))
    }
    if page?.phase != s.phase || page?.members != members || page?.actions != actions
      || (s.phase != PartnerRoster && page?.slot != Int(s.slot))
    {
      target = nil
    }
    page = Page(
      phase: s.phase, members: members, slot: Int(s.slot), cursor: Int(s.cursor), limit: Int(s.limit),
      partner: partnerText(s.partner), prompt: partnerText(s.prompt),
      confirm: partnerText(s.confirm),
      cancel: partnerText(s.cancel), tower: s.tower, actions: actions)
  }

  func reset() {
    formation = nil
    target = nil
    ready = false
    suspended = false
    page = nil
    portraits.removeAll()
  }

  // Roster addresses are cartridge slots. Inside a sheet only its own rows
  // may be activated. Back (-1) always means the physical B button.
  func select(_ index: Int) {
    guard let page, !suspended else { return }
    var index = index
    if page.phase == PartnerActions, page.actions.indices.contains(index),
      page.actions[index].id == 2
    {
      index = -1
    }
    switch page.phase {
    case PartnerRoster:
      guard page.members.indices.contains(index) || index == 6 || index == 7 || index == -1 else {
        return
      }
    case PartnerActions, PartnerQuestion:
      guard page.actions.indices.contains(index) || index == -1 else { return }
    case PartnerPrinting, PartnerRefusal:
      guard index == 0 || index == -1 else { return }
    default: return
    }
    target = index
    remaining = 64
  }

  func input(_ pad: Pad) -> Pad {
    guard let page, let index = target else { return pad }
    guard pad.keys == 0, pad.taps == 0, pad.digital == 0, remaining > 0, !suspended else {
      target = nil
      return pad
    }
    remaining -= 1
    var next = pad
    if page.phase == PartnerPrinting {
      // Speed only this printer. A wait, redraw or YES/NO ends the hold.
      next.keys = index < 0 ? 2 : 1
      return next
    }
    // Wait for gMain.heldKeys to clear between presses, including after
    // a manual key and during multi-frame menu reconstruction.
    guard ready else { return pad }
    if index < 0 || index == 7 {
      next.taps = 2
    } else if page.phase == PartnerRefusal || index == page.cursor {
      next.taps = 1
    } else if page.phase == PartnerRoster {
      // Up/down cycle over occupied slots, CONFIRM and CANCEL. START moves
      // to CONFIRM, but only an observed cursor there can authorize A.
      let n = page.members.count
      let from = page.cursor < 6 ? page.cursor : n + page.cursor - 6
      let down = (index - from + n + 2) % (n + 2)
      next.taps = index == 6 ? 8 : down * 2 <= n + 2 ? 128 : 64
      return next
    } else {
      next.taps = index < page.cursor ? 64 : 128
      return next
    }
    target = nil
    return next
  }
}

// Coordinates are local to the unobscured screen, above or beside the deck.
// A short split-screen pane can scroll without reducing any tap below 44 pt.
struct PartnerLayout {
  let heading, cancel, confirm: CGRect
  let cards: [CGRect]
  let height: CGFloat

  init(_ size: CGSize, count: Int) {
    let w = min(760, size.width - 16)
    let columns = count == 1 || (w < 480 && size.height >= CGFloat(count) * 68 + 114) ? 1 : 2
    let rows = (count + columns - 1) / columns
    let header = min(86, max(54, size.height * 0.156))
    let footer = min(64, max(46, size.height * 0.13))
    let width = min(columns == 1 ? 450 : 370, w / CGFloat(columns))
    let available = (size.height - header - footer - 10) / CGFloat(rows)
    let h = max(56, min(available, 132, width * 0.62)).rounded(.down)
    let group = h * CGFloat(rows)
    let total = header + group + footer + 10
    height = max(size.height, total)
    let inset = min(22, (height - total) * 0.22)
    let x = (size.width - width * CGFloat(columns)) / 2
    heading = CGRect(x: x, y: inset, width: width * CGFloat(columns), height: header)
    let y = header + 4 + (height - total) / 2
    cards = (0..<count).map { slot in
      let left =
        slot == count - 1 && count % columns == 1
        ? (size.width - width) / 2
        : x + CGFloat(slot % columns) * width
      return CGRect(x: left, y: y + CGFloat(slot / columns) * h, width: width, height: h)
    }
    let button = min(213, heading.width / 2)
    cancel = CGRect(
      x: size.width / 2 - button, y: height - footer - inset - 3, width: button, height: footer)
    confirm = cancel.offsetBy(dx: button, dy: 0)
  }

  static func badge(_ i: Int, of limit: Int, in b: CGRect) -> CGRect {
    let side = min(b.width * 0.429 / CGFloat(limit), b.height * 0.85)
    let x = b.maxX - 6 - side * (1 + CGFloat(limit - 1 - i) * 1.06)
    return CGRect(x: x, y: b.midY - side / 2, width: side, height: side)
  }
}

private struct PartnerInk {
  let c: CGContext
  let scale: CGFloat
  private let paper = 0xfff9e7, gold = 0xffcc48, mint = 0x70f7c0, ink = 0x071121

  private func color(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
      red: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
      blue: CGFloat(rgb & 255) / 255, alpha: alpha)
  }

  private func wash(_ b: CGRect, _ colors: [Int]) {
    let g = CGGradient(
      colorsSpace: CGColorSpaceCreateDeviceRGB(),
      colors: colors.map { color($0) } as CFArray, locations: nil)!
    c.drawLinearGradient(
      g, start: b.origin, end: CGPoint(x: b.midX, y: b.maxY),
      options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
  }

  private func type(
    _ string: String, in b: CGRect, size: CGFloat, color rgb: Int,
    font: String = "AvenirNextCondensed-HeavyItalic", align: CGFloat = 0
  ) {
    guard b.width > 0, !string.isEmpty else { return }
    let face = CTFontCreateWithName(font as CFString, min(b.height, size * scale), nil)
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: string,
        attributes: [
          .init(kCTFontAttributeName as String): face,
          .init(kCTForegroundColorAttributeName as String): color(rgb),
        ]))
    let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    let fit = min(1, b.width / max(1, width))
    let vertical = max(0.78, sqrt(fit))
    c.saveGState()
    c.translateBy(
      x: b.minX + align * (b.width - width * fit),
      y: b.midY + CTFontGetCapHeight(face) * vertical * 0.48)
    c.scaleBy(x: fit, y: -vertical)
    c.textPosition = .zero
    c.textMatrix = .identity
    CTLineDraw(line, c)
    c.restoreGState()
  }

  // Tapered edges follow the pitch of the Party and Start brushwork.
  private func stroke(_ b: CGRect, _ rgb: Int, alpha: CGFloat = 1) {
    c.move(to: CGPoint(x: b.minX, y: b.maxY))
    c.addQuadCurve(
      to: CGPoint(x: b.maxX, y: b.minY),
      control: CGPoint(x: b.minX + b.width * 0.23, y: b.minY))
    c.addLine(to: CGPoint(x: b.minX + b.width * 0.17, y: b.maxY))
    c.setFillColor(color(rgb, alpha))
    c.fillPath()
  }

  func sky(_ b: CGRect) {
    wash(b, [0x115861, 0x0c2b40, ink])
    // Off-axis orbits around the Space Center's horizon.
    c.saveGState()
    c.translateBy(x: b.midX, y: b.midY)
    c.rotate(by: -0.34)
    let r = min(b.width, b.height) * 0.46
    c.setStrokeColor(color(0x9cf5ff, 0.10))
    for factor: CGFloat in [0.97, 1, 1.7] {
      let a = r * factor
      c.setLineWidth(factor == 1 ? 4 : 1)
      c.strokeEllipse(in: CGRect(x: -a, y: -r * 0.76, width: a * 2, height: r * 1.52))
    }
    c.restoreGState()
    for i in 1...54 {
      let x = CGFloat((i * 139) % 191) / 191 * b.width
      let y = CGFloat((i * i * 71) % 193) / 193 * b.height
      let a: CGFloat = i % 8 == 0 ? 2.7 : 0.9
      c.setFillColor(color(paper, i % 8 == 0 ? 0.48 : 0.22))
      c.fillEllipse(in: CGRect(x: x - a, y: y - 0.6, width: 2 * a, height: 1.2))
      c.fillEllipse(in: CGRect(x: x - 0.6, y: y - a, width: 1.2, height: 2 * a))
    }
  }

  func heading(_ b: CGRect, title: String, prompt: String, limit: Int) {
    let first = PartnerLayout.badge(0, of: limit, in: b)
    let room = first.minX - b.minX - 16
    let headline = CGRect(x: b.minX + 8, y: b.minY, width: room, height: b.height * 0.57)
    type(title, in: headline, size: min(38, headline.height), color: paper)
    stroke(CGRect(x: b.minX + 4, y: headline.maxY - 5, width: min(room, 202), height: 6), gold)
    let hint = CGRect(x: headline.minX, y: headline.maxY, width: room, height: b.height * 0.39)
    type(
      prompt, in: hint, size: min(17, b.height * 0.23), color: paper, font: "AvenirNext-DemiBold")
    for i in 0..<limit {
      let box = PartnerLayout.badge(i, of: limit, in: b).insetBy(dx: 3, dy: 3)
      c.setFillColor(color(ink, 0.57))
      c.fillEllipse(in: box)
      c.setLineWidth(1.5)
      c.setStrokeColor(color(paper, 0.35))
      c.strokeEllipse(in: box)
      type("\(i + 1)", in: box, size: box.height * 0.52, color: 0x7fa3b0, align: 0.5)
    }
  }

  private func face(_ image: CGImage, in box: CGRect) {
    c.saveGState()
    c.translateBy(x: box.minX, y: box.maxY)
    c.scaleBy(x: 1, y: -1)
    c.interpolationQuality = image.width == 32 ? .none : .high
    c.draw(image, in: CGRect(origin: .zero, size: box.size))
    c.restoreGState()
  }

  func badge(_ b: CGRect, rank: Int, image: CGImage) {
    let box = b.insetBy(dx: 2, dy: 2)
    c.saveGState()
    c.addEllipse(in: box)
    c.clip()
    wash(box, [0x095462, ink])
    face(image, in: box)
    c.restoreGState()
    c.setStrokeColor(color(gold))
    c.setLineWidth(2)
    c.strokeEllipse(in: box)
    let d = b.width * 0.39
    let number = CGRect(x: b.minX, y: b.maxY - d, width: d, height: d)
    c.setFillColor(color(gold))
    c.fillEllipse(in: number)
    type("\(rank)", in: number, size: d * 0.8, color: ink, align: 0.5)
  }

  // The Dome and the Tower Double and Multi desks use two-row orders.
  // Keep four local picks under one heading, distinct from two trainers.
  func lineup(
    _ team: PartnerSelect.Formation, in b: CGRect, portraits: [UInt32: CGImage],
    reduceMotion: Bool
  ) {
    let rows = team.members.count == 2 || team.members.count == 4 ? 2 : 3
    let columns = team.members.count / rows
    let width = min(380, b.width / (CGFloat(columns) + 0.1))
    let header = min(66, b.height * 0.16)
    let h = min(124, width * 0.56, (b.height - 2 * header) / CGFloat(rows))
    let top = b.midY - CGFloat(rows) * h / 2 - header
    let title = CGRect(x: b.minX, y: top, width: b.width, height: header)
    type(
      team.challenge, in: title.insetBy(dx: 12, dy: 0), size: header * 0.58, color: gold, align: 0.5
    )
    for column in 0..<columns {
      let x = b.midX + (CGFloat(column) - CGFloat(columns) / 2) * width
      let label = CGRect(x: x, y: title.maxY, width: width, height: header)
      if column == 0 || !team.partner.isEmpty {
        let heading = team.partner.isEmpty ? title.offsetBy(dx: 0, dy: header) : label
        type(
          column == 0 ? "YOU" : team.partner, in: heading, size: header * 0.52,
          color: column == 0 ? paper : mint, align: 0.5)
      }
      let drift = reduceMotion ? 0 : team.spread * width * 0.045
      for row in 0..<rows {
        let member = team.members[column * rows + row]
        guard let image = portraits[member.mon.icon] else { continue }
        c.saveGState()
        c.translateBy(x: x + (column == 0 ? -drift : drift), y: label.maxY + CGFloat(row) * h)
        card(
          CGRect(x: 0, y: 0, width: width, height: h), member: member,
          image: image, focused: false)
        c.restoreGState()
      }
    }
  }

  func card(_ b: CGRect, member: PartnerSelect.Member, image: CGImage, focused: Bool) {
    let w = b.width
    let h = b.height
    let tip = min(17, w * 0.059)
    let entered = member.rank > 0
    let mon = member.mon
    let accent = entered ? gold : !member.eligible ? 0xffa294 : mint
    let colors =
      focused
      ? [0xff6546, 0xe01936, 0x961537]
      : entered ? [0x158489, 0x125362, 0x0b2a40] : [0x265061, 0x163447, 0x0d1c30]
    c.saveGState()
    c.move(to: CGPoint(x: tip, y: 6))
    c.addQuadCurve(to: CGPoint(x: w - 2, y: 2), control: CGPoint(x: w * 0.37, y: 1))
    c.addLine(to: CGPoint(x: w - tip * 0.61, y: h * 0.40))
    c.addLine(to: CGPoint(x: w - tip * 0.32, y: h * 0.32))
    c.addLine(to: CGPoint(x: w - tip, y: h - 6))
    c.addLine(to: CGPoint(x: 1, y: h - 3))
    c.addLine(to: CGPoint(x: tip * 0.55, y: h * 0.55))
    c.addLine(to: CGPoint(x: 4, y: h * 0.62))
    c.closePath()
    c.clip()
    wash(b, colors)
    let side = min(h, w * 0.325)
    let portrait = CGRect(x: tip * 0.42, y: (h - side) / 2, width: side, height: side)
    c.setFillColor(color(ink, 0.27))
    c.fillEllipse(in: portrait.insetBy(dx: 2, dy: 2))
    c.setStrokeColor(color(paper, 0.17))
    c.setLineWidth(2)
    c.strokeEllipse(in: portrait.insetBy(dx: -2, dy: -2))
    c.addEllipse(in: portrait)
    c.clip()
    face(image, in: portrait)
    c.restoreGState()
    if mon.held {
      let r = min(side * 0.158, 13)
      let chip = CGRect(
        x: portrait.maxX - 2 * r, y: portrait.maxY - 2 * r - 4, width: 2 * r, height: 2 * r)
      c.setFillColor(color(ink))
      c.fillEllipse(in: chip)
      // Echo the gold parcel with a red band on the cartridge's item OBJ.
      let parcel = chip.insetBy(dx: r * 0.40, dy: r * 0.44)
      c.setFillColor(color(gold))
      c.fill(parcel)
      c.setFillColor(color(0xe01936))
      c.fill(parcel.insetBy(dx: r * 0.45, dy: 0))
      c.fill(parcel.insetBy(dx: 0, dy: r * 0.41))
    }
    for i in 0..<3 {
      let k = CGFloat(i)
      stroke(
        CGRect(x: 1 + 9 * k, y: h - 5 - k, width: w * (0.91 - 0.18 * k), height: 5),
        focused ? gold : accent, alpha: (focused || entered ? 1 : 0.4) / (1 + k))
    }

    let x = portrait.maxX + 5
    let room = w - x - tip - 5
    let wide = room >= 154 && !member.mark.isEmpty
    let tag = wide ? min(room * 0.35, 95) : 0
    let center = room - tag
    let line = min(h * 0.345, 39)
    let mid = h * 0.49
    let name = CGRect(
      x: x, y: mon.egg && wide ? mid - line / 2 : mid - line, width: center - 2, height: line)
    type(mon.name, in: name, size: min(line, 32), color: paper)
    let detail = min(20, h * 0.248)
    let level = CGRect(x: x, y: mid, width: center * 0.39, height: detail)
    if !mon.egg {
      type(
        mon.condition ?? "Lv \(mon.level)", in: level, size: min(detail, 15),
        color: focused ? paper : gold, font: "AvenirNext-Bold")
      if wide {
        let score = CGRect(x: level.maxX, y: mid, width: center * 0.61 - 4, height: detail)
        type(
          "\(mon.hp)/\(mon.maxHP)", in: score, size: min(detail, 15), color: paper,
          font: "Menlo-Bold", align: 1)
      }
      var bar = CGRect(x: x, y: level.maxY + 1, width: center - 4, height: min(6, h * 0.07))
      c.setFillColor(color(ink))
      c.fill(bar.insetBy(dx: -1, dy: -1))
      let health = CGFloat(mon.hp) / CGFloat(mon.maxHP)
      bar.size.width *= health
      c.setFillColor(color(health < 0.21 ? 0xff5752 : health <= 0.5 ? gold : mint))
      c.fill(bar)
    }
    if wide {
      let stamp = CGRect(x: x + center + 3, y: mid - detail, width: tag - 2, height: 2 * detail)
      c.saveGState()
      c.translateBy(x: stamp.midX, y: stamp.midY)
      c.rotate(by: -0.055)
      let box = stamp.offsetBy(dx: -stamp.midX, dy: -stamp.midY)
      if entered {
        c.setFillColor(color(gold))
        c.fill(box.insetBy(dx: 1, dy: 3))
        stroke(CGRect(x: box.minX - 4, y: box.maxY - 5, width: tag, height: 4), gold)
      }
      type(
        member.mark, in: box.insetBy(dx: 6, dy: 0), size: min(detail * 1.18, 24),
        color: entered ? ink : focused ? paper : accent, align: 0.5)
      c.restoreGState()
    } else {
      let mark = CGRect(
        x: mon.egg ? x : level.maxX, y: mid, width: center * (mon.egg ? 1 : 0.61) - 3,
        height: detail)
      type(member.mark, in: mark, size: min(detail, 17), color: focused ? paper : accent, align: 1)
    }
  }
}

struct PartnerSheet {
  let frame, subject, speech: CGRect
  let choices: [CGRect]
  let height: CGFloat

  init(_ space: CGRect, page: PartnerSelect.Page) {
    let actions = page.phase == PartnerActions
    let w = min(space.width - 22, 396)
    let unit = min(62, max(44, (space.height - 8) / 5.7))
    let card = actions ? unit * 1.55 : 0
    let copy = actions ? unit : max(76, unit * 1.45)
    let count = CGFloat(page.actions.count)
    height = card + copy + unit * count
    let visible = min(space.height, height)
    frame = CGRect(x: space.midX - w / 2, y: space.midY - visible / 2, width: w, height: visible)
    subject = CGRect(x: 0, y: 0, width: w, height: card)
    speech = CGRect(
      x: 4, y: card + (actions ? 0 : 3), width: w - 8, height: copy - (actions ? 0 : 6))
    choices = page.actions.indices.map { i in
      CGRect(x: 0, y: card + copy + CGFloat(i) * unit, width: w, height: unit)
    }
  }
}

#if canImport(UIKit)
  private final class PartnerScroll: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool { true }
  }

  private final class PartnerButton: UIButton {
    var paint: ((PartnerInk, CGRect) -> Void)? { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
      super.init(frame: frame)
      isOpaque = false
      contentMode = .redraw
      registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
        (view: PartnerButton, _: UITraitCollection) in view.setNeedsDisplay()
      }
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
      didSet { alpha = isHighlighted ? 0.72 : 1 }
    }

    override func draw(_ rect: CGRect) {
      guard let c = UIGraphicsGetCurrentContext() else { return }
      let scale = min(1.18, UIFontMetrics.default.scaledValue(for: 16) / 16)
      paint?(PartnerInk(c: c, scale: scale), bounds)
    }
  }

  final class PartnerSelectHUD: UIView {
    private let board = PartnerScroll(), sheet = PartnerScroll(), veil = UIControl()
    private let heading = PartnerButton(), subject = PartnerButton()
    private let cards = (0..<6).map { _ in PartnerButton() }
    private let badges = (0..<4).map { _ in PartnerButton() }
    private let cancel = StartRow(), confirm = StartRow()
    private let speech = UIButton(), words = UILabel()
    private let cue = UIImageView(image: UIImage(systemName: "chevron.down"))
    private let commands = (0..<3).map { _ in StartRow() }
    private let curtain = UIView()
    private let preview = PartnerButton()
    private var formation: PartnerSelect.Formation?
    private let feedback = UIImpactFeedbackGenerator(style: .light)
    private var space = CGRect.zero
    private weak var model: PartnerSelect?
    private var page: PartnerSelect.Page?

    override init(frame: CGRect) {
      super.init(frame: frame)
      isHidden = true
      clipsToBounds = true
      contentMode = .redraw
      backgroundColor = .black
      for scroll in [board, sheet] {
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.indicatorStyle = .white
        scroll.delaysContentTouches = false
      }
      addSubview(board)
      board.addSubview(heading)
      heading.isUserInteractionEnabled = false
      heading.isAccessibilityElement = true
      heading.accessibilityTraits = .header
      heading.accessibilityIdentifier = "Partner order"
      for (i, card) in cards.enumerated() {
        board.addSubview(card)
        card.accessibilityIdentifier = "Partner slot \(i+1)"
        card.addAction(UIAction { [weak self] _ in self?.tap(i) }, for: .touchUpInside)
      }
      for (slot, button) in [(6, confirm), (7, cancel)] {
        board.addSubview(button)
        button.addAction(UIAction { [weak self] _ in self?.tap(slot) }, for: .touchUpInside)
      }
      for badge in badges {
        badge.isUserInteractionEnabled = false
        badge.isAccessibilityElement = false
        board.addSubview(badge)
      }
      veil.backgroundColor = UIColor(red: 0.02, green: 0.048, blue: 0.10, alpha: 0.88)
      veil.accessibilityElementsHidden = true
      veil.addAction(
        UIAction { [weak self] _ in
          guard let self, let page else { return }
          if page.phase == PartnerActions { tap(-1) }
        }, for: .touchUpInside)
      addSubview(veil)
      addSubview(sheet)
      sheet.accessibilityViewIsModal = true
      sheet.addSubview(subject)
      subject.isUserInteractionEnabled = false
      subject.isAccessibilityElement = true
      subject.accessibilityTraits = .staticText
      sheet.addSubview(speech)
      speech.isAccessibilityElement = true
      speech.accessibilityIdentifier = "Partner prompt"
      speech.layer.cornerCurve = .continuous
      speech.layer.cornerRadius = 16
      speech.addAction(
        UIAction { [weak self] _ in
          guard let self, page?.phase == PartnerPrinting || page?.phase == PartnerRefusal else {
            return
          }
          tap(0)
        }, for: .touchUpInside)
      words.numberOfLines = 2
      words.adjustsFontSizeToFitWidth = true
      words.minimumScaleFactor = 0.72
      words.textAlignment = .center
      words.isUserInteractionEnabled = false
      speech.addSubview(words)
      cue.contentMode = .scaleAspectFit
      cue.tintColor = UIColor(red: 0.81, green: 0.04, blue: 0.17, alpha: 1)
      speech.addSubview(cue)
      for (i, command) in commands.enumerated() {
        sheet.addSubview(command)
        command.addAction(UIAction { [weak self] _ in self?.tap(i) }, for: .touchUpInside)
      }
      curtain.backgroundColor = .black
      curtain.alpha = 0
      curtain.isUserInteractionEnabled = false
      addSubview(curtain)
      preview.isUserInteractionEnabled = false
      preview.accessibilityTraits = .staticText
      preview.isHidden = true
      addSubview(preview)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
      guard let c = UIGraphicsGetCurrentContext() else { return }
      PartnerInk(c: c, scale: 1).sky(bounds)
    }

    private func tap(_ index: Int) {
      guard let model, let page, page == model.page, !page.departing else { return }
      feedback.impactOccurred(intensity: 0.48)
      var target = index
      if page.phase == PartnerActions, page.actions.indices.contains(index),
        page.actions[index].id == 2
      {
        target = -1
      }
      model.select(target)
    }

    override func accessibilityPerformEscape() -> Bool {
      guard let page, !page.departing, page.phase != PartnerArriving else { return false }
      tap(-1)
      return true
    }

    func arrange(_ layout: Layout, available: CGRect) {
      frame = layout.mode == .field ? available : layout.screen
      space = available.offsetBy(dx: -frame.minX, dy: -frame.minY)
      setNeedsLayout()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      preview.frame = space
      guard let page, space.width > 0, space.height > 0 else { return }
      veil.frame = bounds
      curtain.frame = bounds
      board.frame = space
      let layout = PartnerLayout(space.size, count: page.members.count)
      board.contentSize = CGSize(width: space.width, height: layout.height)
      heading.frame = layout.heading
      for (i, box) in layout.cards.enumerated() { cards[i].frame = box }
      for i in 0..<page.limit {
        badges[i].frame = PartnerLayout.badge(i, of: page.limit, in: layout.heading)
      }
      cancel.frame = layout.cancel
      confirm.frame = layout.confirm

      guard !sheet.isHidden else { return }
      let menu = PartnerSheet(space, page: page)
      sheet.frame = menu.frame
      sheet.contentSize = CGSize(width: menu.frame.width, height: menu.height)
      subject.frame = menu.subject
      speech.frame = menu.speech
      words.frame = speech.bounds.insetBy(dx: cue.isHidden ? 10 : 25, dy: 2)
      cue.frame = CGRect(
        x: speech.bounds.maxX - 27, y: speech.bounds.midY - 10, width: 18, height: 20)
      for (i, box) in menu.choices.enumerated() { commands[i].frame = box }
    }

    private func arrive(_ view: UIView, x: CGFloat, y: CGFloat, delay: Double = 0) {
      guard !UIAccessibility.isReduceMotionEnabled else { return }
      let spring = CASpringAnimation(keyPath: "position")
      spring.isAdditive = true
      spring.fromValue = CGPoint(x: x, y: y)
      spring.toValue = CGPoint.zero
      spring.stiffness = 410
      spring.damping = 31
      spring.duration = spring.settlingDuration
      spring.beginTime = CACurrentMediaTime() + delay
      spring.fillMode = .backwards
      view.layer.add(spring, forKey: "arrival")
    }

    private func roster(
      _ next: PartnerSelect.Page, after old: PartnerSelect.Page?, model: PartnerSelect
    ) {
      let order = next.order
      let names = order.map { next.members[$0].mon.name }.joined(separator: ", ")
      let prompt = next.roster ? next.prompt : ""
      heading.accessibilityLabel = "\(next.heading). \(prompt)"
      heading.accessibilityValue = "\(order.count) of \(next.limit). " + names
      heading.paint = { $0.heading($1, title: next.heading, prompt: prompt, limit: next.limit) }
      for (i, card) in cards.enumerated() {
        card.isHidden = !next.members.indices.contains(i)
        guard !card.isHidden else { continue }
        let m = next.members[i]
        let focused = i == next.slot
        let image = model.portraits[m.mon.icon]
        if old?.phase != PartnerRoster || old?.members != next.members
          || (old?.slot == i) != focused
        {
          card.paint = { ink, rect in
            if let image { ink.card(rect, member: m, image: image, focused: focused) }
          }
        }
        card.accessibilityLabel = m.description
        card.accessibilityValue = m.mark + (focused ? ", cursor" : "")
        card.accessibilityTraits = m.rank > 0 ? [.button, .selected] : .button
        card.accessibilityHint =
          m.rank > 0
          ? "Open actions to remove this entry or review it."
          : !m.eligible ? "Open summary options." : "Open actions to enter or review."
        if old == nil {
          arrive(card, x: -24, y: 4, delay: Double(i) * 0.024)
        } else if focused && (old?.slot != i || old?.phase != PartnerRoster) {
          arrive(card, x: -6, y: -4)
        }
      }
      for (i, button) in badges.enumerated() {
        button.isHidden = !order.indices.contains(i)
        if old?.order != order { button.layer.removeAllAnimations() }
        guard !button.isHidden else { continue }
        let slot = order[i]
        let image = model.portraits[next.members[slot].mon.icon]
        button.paint = { ink, rect in
          if let image { ink.badge(rect, rank: i + 1, image: image) }
        }
        // When an entry is undone the survivors slide over from their
        // original positions. Only a newly registered face flies up.
        if let previous = old?.order.firstIndex(of: slot) {
          if previous != i { arrive(button, x: badges[previous].center.x - button.center.x, y: 0) }
        } else if old != nil && !UIAccessibility.isReduceMotionEnabled {
          let card = cards[slot].frame
          let face = min(card.height, card.width * 0.325)
          let start = CGPoint(
            x: card.minX + min(17, card.width * 0.059) * 0.42 + face / 2, y: card.midY)
          let arc = UIBezierPath()
          arc.move(to: start)
          arc.addQuadCurve(
            to: button.center, controlPoint: CGPoint(x: button.center.x, y: start.y - 10))
          let lift = CAKeyframeAnimation(keyPath: "position")
          lift.path = arc.cgPath
          lift.duration = 0.29
          lift.timingFunction = CAMediaTimingFunction(name: .easeOut)
          button.layer.add(lift, forKey: "entry")
        }
      }
      cancel.configure(
        title: next.cancel.capitalized, symbol: "arrow.uturn.backward", selected: next.slot == 7)
      confirm.configure(
        title: next.confirm.capitalized, symbol: "checkmark", selected: next.slot == 6)
      confirm.accessibilityHint = names.isEmpty ? nil : "Battle in this order. " + names
      if old == nil {
        cancel.paint(after: 0.05)
        confirm.paint(after: 0.08)
      }
      let focus = next.slot == 6 ? confirm : next.slot == 7 ? cancel : cards[next.slot]
      board.scrollRectToVisible(focus.frame, animated: false)
      if next.phase == PartnerRoster && old?.phase != PartnerRoster {
        UIAccessibility.post(notification: .layoutChanged, argument: old == nil ? heading : focus)
      }
    }

    private func present(
      _ next: PartnerSelect.Page, after old: PartnerSelect.Page?, model: PartnerSelect
    ) {
      let actions = next.phase == PartnerActions
      let question = next.phase == PartnerQuestion
      let waiting = next.phase == PartnerRefusal
      let advance = waiting || next.phase == PartnerPrinting
      let opening =
        old == nil || old?.phase == PartnerRoster || old?.phase == PartnerActions && !actions
      subject.isHidden = !actions
      if actions {
        let m = next.members[next.slot]
        let image = model.portraits[m.mon.icon]
        subject.accessibilityLabel = m.description
        subject.accessibilityValue = m.mark
        subject.paint = { ink, rect in
          if let image { ink.card(rect, member: m, image: image, focused: true) }
        }
      }
      let ivory = UIColor(red: 1, green: 0.976, blue: 0.9, alpha: 1)
      speech.backgroundColor = actions ? .clear : ivory
      speech.isUserInteractionEnabled = advance
      speech.accessibilityTraits = advance ? .button : .staticText
      speech.accessibilityLabel = next.prompt
      speech.accessibilityHint = advance ? (waiting ? "Continue" : "Speed up text") : nil
      words.text = next.prompt
      words.textColor = actions ? ivory : UIColor(red: 0.027, green: 0.052, blue: 0.1, alpha: 1)
      words.font = UIFontMetrics.default.scaledFont(
        for: .systemFont(ofSize: actions ? 17 : 19, weight: .bold),
        maximumPointSize: actions ? 19 : 23)
      cue.isHidden = !waiting
      for (i, button) in commands.enumerated() {
        button.isHidden = !next.actions.indices.contains(i)
        guard !button.isHidden else { continue }
        let action = next.actions[i]
        let icon: String
        if question {
          icon = i == 0 ? "checkmark" : "xmark"
        } else {
          switch action.id {
          case 12: icon = "plus.circle.fill"
          case 13: icon = "minus.circle.fill"
          case 0: icon = "list.bullet.rectangle.fill"
          default: icon = "arrow.uturn.backward"
          }
        }
        button.configure(title: action.title.capitalized, symbol: icon, selected: i == next.cursor)
        button.accessibilityHint =
          action.id == 13 ? "Remove this entry from the battle order." : nil
      }
      if old?.phase != next.phase {
        sheet.contentOffset = .zero
        setNeedsLayout()
        layoutIfNeeded()
        if opening { arrive(sheet, x: 0, y: 22) }
        for i in next.actions.indices { commands[i].paint(after: Double(i) * 0.022) }
        if next.phase != PartnerPrinting {
          UIAccessibility.post(notification: .layoutChanged, argument: actions ? subject : speech)
        }
      }
      if next.actions.indices.contains(next.cursor) {
        sheet.scrollRectToVisible(commands[next.cursor].frame, animated: false)
      }
    }

    func update(_ model: PartnerSelect?) {
      self.model = model
      if let team = model?.formation, let portraits = model?.portraits {
        guard team != formation else { return }
        page = nil
        formation = team
        isHidden = false
        isUserInteractionEnabled = false
        board.isHidden = true
        sheet.isHidden = true
        veil.isHidden = true
        curtain.layer.removeAllAnimations()
        curtain.alpha = 0
        if preview.isHidden && team.partner.isEmpty {
          arrive(preview, x: 0, y: 12)
        }
        preview.isHidden = false
        preview.accessibilityLabel =
          team.challenge + ". "
          + team.members.enumerated().map {
            ($0.offset == 0 ? "You. " : $0.offset == 3 ? team.partner + ". " : "")
              + $0.element.description
          }.joined(separator: ". ")
        preview.paint = { ink, bounds in
          ink.lineup(
            team, in: bounds, portraits: portraits,
            reduceMotion: UIAccessibility.isReduceMotionEnabled)
        }
        return
      }
      if formation != nil {
        formation = nil
        preview.isHidden = true
        preview.layer.removeAnimation(forKey: "arrival")
        preview.paint = nil
        board.isHidden = false
        isHidden = true
      }
      let old = page
      guard let model, let next = model.page else {
        guard old != nil else { return }
        page = nil
        isHidden = true
        curtain.layer.removeAllAnimations()
        curtain.alpha = 0
        for view in cards + badges + [subject, heading] {
          view.layer.removeAllAnimations()
          view.paint = nil
        }
        return
      }
      guard old != next else { return }
      page = next
      isHidden = false
      isUserInteractionEnabled = !next.departing && next.phase != PartnerArriving
      if old?.departing == true && !next.departing {
        curtain.layer.removeAllAnimations()
        curtain.alpha = 0
      }
      if next.departing {
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.29) {
          self.curtain.alpha = 1
        }
        return
      }
      let list = next.roster
      board.accessibilityElementsHidden = next.phase != PartnerRoster
      board.isUserInteractionEnabled = next.phase == PartnerRoster
      sheet.isHidden = list
      veil.isHidden = list
      if old?.limit != next.limit || old?.members.count != next.members.count
        || old?.phase != next.phase
      {
        setNeedsLayout()
        layoutIfNeeded()
      }
      if list || old == nil || old?.members != next.members {
        roster(next, after: old, model: model)
      }
      if !list { present(next, after: old, model: model) }
    }
  }
#endif
