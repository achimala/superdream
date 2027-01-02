import CoreGraphics
import CoreText
import Foundation

private func pageText<T>(_ value: T) -> String {
  withUnsafeBytes(of: value) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

struct NavPage: Equatable {
  struct Entry: Equatable {
    let name, place: String
    let species, level, gender, rank: Int
    var displayName: String { name + ["", " ♂", " ♀"][gender] }
    var label: String { species == 0 ? name : displayName + "   Lv. \(level)" }
  }
  struct Cell: Equatable {
    let x, y: Int
    var center: CGPoint { CGPoint(x: 12 + x * 8, y: 20 + y * 8) }
  }
  let kind: NavPageKind
  var ready: Bool
  let closing: Bool
  let cursor, count, first, category, member, marks, sheen, regular: Int
  let rows: [Entry], traits, streets, medals: [UInt8]
  let title, detail, strategy, partners, intro: String
  let player, selected: Cell
  let focus: CGPoint
  let zoom: CGFloat
  let enlarged: Bool
  let section, areaType, visited: Int
  static let categories = ["Cool", "Beauty", "Cute", "Smart", "Tough"]
  var person: Entry? {
    if kind == NPParty { return rows[member] }
    return rows.first
  }
  var listing: Bool { kind == NPRanking || kind == NPRibbons }
  var collection: Bool { kind == NPCollection || kind == NPInspect }
  var menu: Bool { kind == NPCondition || kind == NPCategories || kind == NPMarks || listing }
  var heading: String {
    switch kind {
    case NPMap: return title.isEmpty ? "Hoenn" : title
    case NPCondition: return "Condition"
    case NPCategories: return "Condition search"
    case NPParty: return person?.name ?? ""
    case NPRanking: return Self.categories[category] + "  /  Ranking"
    case NPCheck: return title
    case NPMarks: return "Markings"
    case NPRibbons, NPNoWinners: return "Ribbons"
    case NPCollection, NPInspect, NPStats: return person?.name ?? ""
    default: return "PokéNav"
    }
  }
  var caption: String {
    switch kind {
    case NPMap:
      if zoom > 0 && !detail.isEmpty { return detail }
      if enlarged && !streets.isEmpty {
        let sites: [(UInt8, String)] = [
          (2, cartridgeText(emeraldAddress(0x085e_c791)).capitalized), (3, "Gym"), (5, "Mart"),
        ]
        let names = sites.filter { streets.contains($0.0) }.map { $0.1 }
        if !names.isEmpty { return names.joined(separator: "  •  ") }
      }
      if areaType == 3 { return "Hoenn map   /   Unvisited" }
      if areaType == 2 { return "Hoenn map   /   Visited" }
      return "Hoenn map"
    case NPParty, NPStats, NPCollection, NPInspect:
      guard let e = person, e.species != 0 else { return "Return to Condition" }
      var line = e.place + "   /   Lv. \(e.level)" + ["", "  ♂", "  ♀"][e.gender]
      if kind == NPStats { line += "   /   \(Self.categories[category]) № \(e.rank)" }
      if collection {
        line += medals.count == 1 ? "   /   1 ribbon" : "   /   \(medals.count) ribbons"
      }
      return line
    case NPNoWinners: return ""
    case NPMarks: return person?.name ?? ""
    case NPRanking, NPRibbons: return "\(cursor + 1)  /  \(count)"
    default: return detail
    }
  }

  init(_ s: NavPageState, _ entries: [NavPageEntry]) {
    kind = s.kind
    ready = s.ready
    closing = s.closing
    cursor = Int(s.cursor)
    count = Int(s.count)
    first = Int(s.first)
    category = Int(s.category)
    member = Int(s.member)
    marks = Int(s.marks)
    sheen = Int(s.sheen)
    regular = Int(s.regular)
    rows = entries.prefix(Int(s.rows)).map {
      Entry(
        name: pageText($0.name), place: pageText($0.place), species: Int($0.species),
        level: Int($0.level), gender: Int($0.gender), rank: Int($0.rank))
    }
    traits = withUnsafeBytes(of: s.traits) { Array($0) }
    streets =
      s.kind == NPMap && s.streets.0 != 0 ? withUnsafeBytes(of: s.streets) { Array($0) } : []
    medals = withUnsafeBytes(of: s.medals) { Array($0.prefix(Int(s.regular + s.gift))) }
    title = pageText(s.title)
    detail = pageText(s.detail)
    strategy = pageText(s.strategy)
    partners = pageText(s.partners)
    intro = pageText(s.intro)
    selected = Cell(x: Int(s.x), y: Int(s.y))
    player = Cell(x: Int(s.playerX), y: Int(s.playerY))
    focus = CGPoint(x: Int(s.focusX), y: Int(s.focusY))
    zoom = CGFloat(s.zoom) / 128
    enlarged = s.enlarged
    section = Int(s.section)
    areaType = Int(s.areaType)
    visited = Int(s.visited)
  }
}

enum NavPageAction: Equatable {
  case key(Int32)
  case row(Int)
  case cell(NavPage.Cell)
  case ribbon(RibbonSelection)
}

// Touch actions are goals on one screen. Read the new cartridge cursor
// after every pulse and its release, including the in-flight scroll frames.
final class NavPages {
  private(set) var page: NavPage?
  private var entries = [NavPageEntry](repeating: NavPageEntry(), count: Int(NPWindow))
  private var pending: NavPageAction?
  var ribbonTarget: Int? {
    if case .ribbon(let goal) = pending { return goal.index }
    return nil
  }
  private var remaining = 0
  private var release = false

  func reset() {
    page = nil
    pending = nil
    release = false
  }

  func sample() {
    var s = NavPageState()
    guard navPagesRead(&s, &entries) else {
      reset()
      return
    }
    // During CHECK's scroll the directory moves before the portrait.
    // Keep the complete card and let one more tap wait for the new OBJ.
    if s.kind == NPOpening && page?.kind == NPCheck && page?.count == Int(s.count) {
      page?.ready = false
      return
    }
    let next = NavPage(s, entries)
    if case .ribbon(let goal) = pending {
      if !goal.matches(next) || next.closing || (page?.kind == NPInspect && next.kind != NPInspect)
      {
        pending = nil
      }
    } else if s.kind != page?.kind || s.closing || s.enlarged != page?.enlarged {
      pending = nil
    }
    page = next
  }

  func tap(_ action: NavPageAction) {
    guard let p = page, !p.closing, p.kind != NPOpening else { return }
    switch action {
    case .ribbon(let goal):
      guard goal.matches(p) else { return }
    case .cell(let cell):
      guard p.kind == NPMap, (0..<28).contains(cell.x), (0..<15).contains(cell.y) else { return }
    case .row(let n):
      guard p.menu, (p.kind == NPMarks ? (0..<6) : p.first..<(p.first + p.rows.count)).contains(n)
      else { return }
    case .key(let k):
      guard [1, 2, 16, 32, 64, 128].contains(k) else { return }
    }
    pending = action
    // A cross-shelf tap can need eleven separately animated steps.
    if case .ribbon = action {
      remaining = 300
    } else {
      remaining = p.kind == NPMap ? 480 : 160
    }
  }

  func input(_ pad: Pad) -> Pad {
    guard let p = page else { return pad }
    guard pad.digital == 0, pad.keys == 0, pad.taps == 0 else {
      pending = nil
      release = true
      return pad
    }
    if release {
      release = false
      return pad
    }
    guard let target = pending else { return pad }
    guard remaining > 0 else {
      pending = nil
      return pad
    }
    remaining -= 1
    guard p.ready else { return pad }
    var result = pad
    switch target {
    case .ribbon(let goal):
      guard let key = goal.nextKey(p) else {
        pending = nil
        return pad
      }
      result.taps = key
    case .key(let key):
      result.taps = key
      pending = nil
    case .row(let index):
      if p.cursor == index {
        result.taps = 1
        pending = nil
      } else {
        result.taps = p.cursor > index ? 64 : 128
      }
    case .cell(let cell):
      if p.selected == cell {
        pending = nil
        return pad
      }
      if p.selected.x != cell.x { result.taps |= cell.x > p.selected.x ? 16 : 32 }
      if p.selected.y != cell.y { result.taps |= cell.y > p.selected.y ? 128 : 64 }
    }
    release = true
    return result
  }
}

struct NavProjection {
  let rect: CGRect
  let scale: CGFloat
  let origin: CGPoint

  init(_ p: NavPage, in frame: CGRect) {
    rect = frame
    // The affine coefficient comes from the live map, including every
    // intermediate step and restores halfway through a zoom. Ease both
    // translation and scale with the same parameter about the moving pivot.
    let t = p.zoom * p.zoom * (3 - 2 * p.zoom)
    let base = min(frame.width / 256, (frame.height - 6) / 148)
    scale = base * (1 + t)
    // Keep another town within reach near a coast. Avoid pinning the
    // camera to an edge so a one-cell pan always has visible travel.
    let x = 124 + (p.focus.x - 124) * t * 0.87
    let y = 76 + (p.focus.y - 76) * t * 0.87
    origin = CGPoint(x: frame.midX - x * scale, y: frame.midY - y * scale)
  }

  func point(_ world: CGPoint) -> CGPoint {
    CGPoint(x: origin.x + world.x * scale, y: origin.y + world.y * scale)
  }

  func cell(at point: CGPoint) -> NavPage.Cell? {
    guard rect.contains(point), scale > 0 else { return nil }
    let x = Int(floor((point.x - origin.x) / (scale * 8))) - 1
    let y = Int(floor((point.y - origin.y) / (scale * 8))) - 2
    guard (0..<28).contains(x), (0..<15).contains(y) else { return nil }
    return NavPage.Cell(x: x, y: y)
  }
}

private func pageFont(_ size: CGFloat, strong: Bool = false) -> CTFont {
  CTFontCreateWithName(
    (strong ? "AvenirNextCondensed-HeavyItalic" : "AvenirNext-DemiBold") as CFString, size, nil)
}

// Use the drawing font to break all three fields, including long team and
// strategy lines. Keep one body size and baseline interval across the card.
struct CheckText {
  struct Field {
    let title: String
    let lines: [String]
    let frame: CGRect
  }
  var fields = [Field]()
  var size: CGFloat = 0
  var lineHeight: CGFloat { size * 1.23 }
  var titleHeight: CGFloat { size * 1.04 }

  // BPEE's English profiles use spaces between words. Measure those
  // boundaries in a single shaped line, keeping hyphenated words intact.
  // Balance the last two lines so a short final word isn't left alone.
  private static func wrap(_ text: String, font: CTFont, width: CGFloat) -> [String] {
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: text, attributes: [.init(kCTFontAttributeName as String): font]))
    func x(_ i: String.Index) -> CGFloat {
      CTLineGetOffsetForStringIndex(line, i.utf16Offset(in: text), nil)
    }
    let spaces = text.indices.filter { text[$0] == " " }
    let right = x(text.endIndex)
    var lines = [String]()
    var start = text.startIndex
    while right - x(start) > width {
      let left = x(start)
      let middle = (left + right) / 2
      let fits = spaces.filter { $0 > start && x($0) - left <= width }
      let balanced = fits.filter { right - x(text.index(after: $0)) <= width }
        .min { abs(x($0) - middle) < abs(x($1) - middle) }
      guard let end = balanced ?? fits.last ?? spaces.first(where: { $0 > start }) else { break }
      lines.append(String(text[start..<end]))
      start = text.index(after: end)
    }
    lines.append(String(text[start...]))
    return lines
  }

  init(_ p: NavPage, in rect: CGRect) {
    let entries = [
      (cartridgeText(emeraldAddress(0x085e_bea8)), p.strategy), (cartridgeText(emeraldAddress(0x085e_beb1)), p.partners),
      (cartridgeText(emeraldAddress(0x085e_bec3)), p.intro),
    ]
    guard rect.width > 0, rect.height > 0 else { return }
    for points in stride(from: 20, through: 10, by: -1) {
      size = CGFloat(points)
      let font = pageFont(size)
      let blocks = entries.map { Self.wrap($0.1, font: font, width: rect.width - 1) }
      let heights = blocks.map { titleHeight + CGFloat($0.count) * lineHeight }
      let spare = rect.height - heights.reduce(0, +)
      if spare < 10 && points > 10 { continue }
      let gap = min(24, spare / 2.6)
      var y = rect.minY + spare / 2 - gap
      for i in entries.indices {
        let frame = CGRect(x: rect.minX, y: y, width: rect.width, height: heights[i])
        fields.append(Field(title: entries[i].0, lines: blocks[i], frame: frame))
        y = frame.maxY + gap
      }
      break
    }
  }
}

struct NavPageLayout {
  struct Button {
    let title, icon: String
    let action: NavPageAction
    let selected: Bool
    let frame: CGRect
    let winner: NavPage.Entry?
  }
  var heading = CGRect.zero, stage = CGRect.zero, inset = CGRect.zero
  var buttons = [Button]()
  var portrait = CGRect.zero, content = CGRect.zero
  var profile: CheckText?
  var ribbonCaption = CGRect.zero
  var medals = [CGRect]()

  init(_ p: NavPage, in space: CGRect) {
    let w = min(780, space.width - 8)
    let h = min(740, space.height - 6)
    guard w > 120, h > 140 else { return }
    let box = CGRect(x: space.midX - w / 2, y: space.midY - h / 2, width: w, height: h)
    if p.kind == NPOpening {
      stage = box
      return
    }
    let bar = min(64, max(44, h * 0.138))
    let top = min(
      80, max(49, h * 0.15), p.kind == NPMarks || p.kind == NPCategories ? max(40, h - 132) : 80)
    heading = CGRect(x: box.minX, y: box.minY, width: w, height: top)
    func button(
      _ title: String, _ icon: String, _ action: NavPageAction, _ selected: Bool, _ frame: CGRect,
      winner: NavPage.Entry? = nil
    ) {
      buttons.append(
        Button(
          title: title, icon: icon, action: action, selected: selected, frame: frame, winner: winner
        ))
    }
    if p.menu {
      let marks = p.kind == NPMarks
      let controls: CGFloat = p.listing ? bar : 0
      let room = h - top - controls
      let cols =
        room >= 44 * CGFloat(marks ? 6 : p.rows.count) ? 1 : (room < 132 && !p.listing ? 3 : 2)
      let lines = max(1, Int(room / 44))
      let n = marks ? 6 : p.rows.count
      let visible = min(n, cols * lines)
      let start = max(0, min(n - visible, p.cursor - p.first - visible / 2))
      let rows = max(1, (visible + cols - 1) / cols)
      let height = min(69, room / CGFloat(rows))
      let left = min(w, CGFloat(cols) * 360)
      stage = CGRect(
        x: box.midX - left / 2, y: heading.maxY + (room - height * CGFloat(rows)) / 2,
        width: left, height: height * CGFloat(rows))
      for i in 0..<visible {
        let row = i + start
        let rect = CGRect(
          x: stage.minX + CGFloat(i / rows) * left / CGFloat(cols),
          y: stage.minY + CGFloat(i % rows) * height, width: left / CGFloat(cols), height: height)
        let text: String
        let icon: String
        if marks {
          text = ["Circle", "Square", "Triangle", "Heart", "OK", "Cancel"][row]
          icon =
            ["circle", "square", "triangle", "heart", "checkmark", "arrow.uturn.backward"][row]
            + (row < 4 && p.marks & (1 << row) != 0 ? ".fill" : "")
        } else if p.listing {
          let e = p.rows[row]
          text = (p.kind == NPRanking ? "№\(e.rank)  " : "\(e.rank) ×  ") + e.label
          icon = p.kind == NPRanking ? "chart.bar.fill" : "rosette"
        } else {
          text = p.rows[row].name
          icon =
            (p.kind == NPCondition
            ? ["pawprint.fill", "magnifyingglass", "arrow.uturn.backward"]
            : [
              "bolt.fill", "sparkles", "heart.fill", "lightbulb.fill", "shield.fill",
              "arrow.uturn.backward",
            ])[row]
        }
        button(
          text, icon, .row(p.first + row), p.cursor == p.first + row, rect,
          winner: p.kind == NPRibbons ? p.rows[row] : nil)
      }
      if !p.listing { return }
    } else {
      stage = CGRect(x: box.minX + 3, y: heading.maxY + 2, width: w - 6, height: h - top - bar - 5)
      if p.kind == NPCheck || p.collection {
        layoutCard(p)
      } else if p.kind == NPParty || p.kind == NPStats {
        let side = max(0, min(stage.width * 0.35, stage.height - 38, 208))
        portrait = CGRect(x: stage.minX + 2, y: stage.midY - side / 2, width: side, height: side)
        content = CGRect(
          x: portrait.maxX + 6, y: stage.minY, width: stage.maxX - portrait.maxX - 10,
          height: stage.height)
      }
      if p.kind == NPMap && !p.streets.isEmpty {
        let d = min(133, stage.width * 0.26, stage.height * 0.49)
        inset = CGRect(x: stage.maxX - d - 9, y: stage.minY + 9, width: d, height: d)
      }
    }
    var actions: [(String, String, Int32)] = [("Back", "arrow.uturn.backward", 2)]
    switch p.kind {
    case NPMap:
      actions.append(("Locate", "location.fill", 0))
      actions.append(
        (
          p.enlarged ? "Full" : "Zoom",
          p.enlarged ? "minus.magnifyingglass" : "plus.magnifyingglass", 1
        ))
    case NPInspect:
      actions += [
        ("", "arrow.left", 32), ("", "arrow.up", 64), ("", "arrow.down", 128),
        ("", "arrow.right", 16),
      ]
    case NPRanking, NPRibbons:
      actions += [("Up", "chevron.up", 64), ("Down", "chevron.down", 128)]
    case NPCheck:
      actions += [("Prev", "chevron.up", 64), ("Next", "chevron.down", 128)]
    default:
      if p.count > 1 { actions += [("", "chevron.up", 64), ("", "chevron.down", 128)] }
      if p.kind == NPStats { actions.append(("Marks", "suit.heart.fill", 1)) }
      if p.kind == NPCollection { actions.append(("Inspect", "rosette", 1)) }
    }
    let width = min(540, w)
    let unit = width / CGFloat(actions.count)
    var x = box.midX - width / 2
    let narrow = actions.count >= 4
    let arrowWidth = max(44, width * 0.16)
    let arrows = actions.filter { $0.0.isEmpty }.count
    let labeledWidth = (width - CGFloat(arrows) * arrowWidth) / CGFloat(actions.count - arrows)
    for (title, icon, key) in actions {
      let bw = narrow ? (title.isEmpty ? arrowWidth : labeledWidth) : unit
      button(
        title, icon, key == 0 ? .cell(p.player) : .key(key), key == 1,
        CGRect(x: x, y: box.maxY - bar, width: bw, height: bar))
      x += bw
    }
  }

  private mutating func layoutCard(_ p: NavPage) {
    var room = stage
    if p.kind == NPInspect {
      let height = min(76, max(53, stage.height * 0.23))
      ribbonCaption = CGRect(
        x: stage.minX, y: stage.maxY - height, width: stage.width, height: height)
      room.size.height -= height + 4
    }
    // Book gives the portrait its own row. On the short tabletop
    // display leave the entire width below the grid for the caption.
    if room.height >= 340 && room.height > room.width * 0.92 {
      let d = min(210, room.height * (p.collection ? 0.46 : 0.38))
      portrait = CGRect(x: room.midX - d / 2, y: room.minY + 4, width: d, height: d)
      content = CGRect(
        x: room.minX + 9, y: portrait.maxY + 8, width: room.width - 18,
        height: room.maxY - portrait.maxY - 8)
    } else {
      let d = min(200, room.width * 0.30, room.height - 4)
      portrait = CGRect(x: room.minX + 2, y: room.midY - d / 2, width: d, height: d)
      content = CGRect(
        x: portrait.maxX + 9, y: room.minY, width: room.maxX - portrait.maxX - 13,
        height: room.height)
    }
    if p.kind == NPCheck {
      profile = CheckText(p, in: content)
    } else {
      let gifts = p.medals.count - p.regular
      let cols = min(9, max(p.regular, gifts))
      let rows = (p.regular + 8) / 9 + (gifts > 0 ? 1 : 0)
      let gap: CGFloat = gifts > 0 && p.regular > 0 ? 6 : 0
      let d = min(
        92, (content.height - gap - 2) / CGFloat(rows), (content.width - 2) / CGFloat(cols))
      let left = content.midX - d * CGFloat(cols) / 2
      let top = content.midY - (d * CGFloat(rows) + gap) / 2
      for i in p.medals.indices {
        let x = i < p.regular ? i % 9 : i - p.regular
        let y = i < p.regular ? i / 9 : rows - 1
        medals.append(
          CGRect(
            x: left + d * CGFloat(x), y: top + d * CGFloat(y) + (i < p.regular ? 0 : gap),
            width: d, height: d))
      }
    }
  }
}

private typealias Ink = NavigatorInk

private func oval(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath {
  CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2), transform: nil)
}
private func roundedPath(_ r: CGRect, _ radius: CGFloat) -> CGPath {
  CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}
extension CGContext {
  fileprivate func paint(_ path: CGPath, _ color: CGColor) {
    addPath(path)
    setFillColor(color)
    fillPath()
  }
  fileprivate func line(_ path: CGPath, _ color: CGColor, _ weight: CGFloat) {
    addPath(path)
    setLineWidth(weight)
    setStrokeColor(color)
    strokePath()
  }
  fileprivate func label(
    _ text: String, _ rect: CGRect, size: CGFloat, color: CGColor, strong: Bool = false,
    left: Bool = false
  ) {
    guard rect.width > 0, rect.height > 0, !text.isEmpty else { return }
    let font = pageFont(size, strong: strong)
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: text,
        attributes: [
          .init(kCTFontAttributeName as String): font,
          .init(kCTForegroundColorAttributeName as String): color,
        ]))
    let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    let scale = min(1, rect.width / max(width, 1), rect.height / (size * 1.08))
    saveGState()
    translateBy(
      x: left ? rect.minX : rect.midX - width * scale / 2,
      y: rect.midY + CTFontGetCapHeight(font) * scale / 2)
    scaleBy(x: scale, y: -scale)
    textMatrix = .identity
    textPosition = .zero
    CTLineDraw(line, self)
    restoreGState()
  }
}

// Trace shared material boundaries in the unscaled cartridge lattice. Each
// directed edge keeps land on the right. At a diagonal join, turn right
// first to retain the channel between two islands. Round the contours in
// vector space before rasterizing once for both zoom levels.
struct HoennAtlas: Sendable {
  let terrain, sections: [UInt8]
  private let width = Int(NPChartWidth)
  init?() {
    var pixels = [UInt8](repeating: 0, count: Int(NPTerrain))
    var grid = [UInt8](repeating: 0, count: Int(NPCells))
    guard navPagesAtlas(&pixels, &grid) else { return nil }
    terrain = pixels
    sections = grid
  }

  private func contour(_ include: (UInt8) -> Bool) -> CGPath {
    let stride = width + 1
    let offsets = [1, stride, -1, -stride]
    var edge = [UInt8](repeating: 0, count: stride * 161)
    for i in terrain.indices where include(terrain[i]) {
      let x = i % width
      let v = i + i / width
      if i < width || !include(terrain[i - width]) { edge[v] |= 1 }
      if x == width - 1 || !include(terrain[i + 1]) { edge[v + 1] |= 2 }
      if i >= terrain.count - width || !include(terrain[i + width]) { edge[v + stride + 1] |= 4 }
      if x == 0 || !include(terrain[i - 1]) { edge[v + stride] |= 8 }
    }
    let result = CGMutablePath()
    var points = [CGPoint]()
    for start in edge.indices {
      while edge[start] != 0 {
        var v = start
        var d = edge[start].trailingZeroBitCount
        points.removeAll(keepingCapacity: true)
        repeat {
          if edge[v] == 0 { break }
          if edge[v] & (1 << ((d + 1) % 4)) != 0 {
            d = (d + 1) % 4
          } else if edge[v] & (1 << d) == 0 {
            d = edge[v].trailingZeroBitCount
          }
          edge[v] &= ~(1 << d)
          points.append(CGPoint(x: v % stride, y: v / stride))
          v += offsets[d]
        } while v != start
        let n = points.count
        guard n >= 4 else { continue }
        let step = n > 20 ? 3 : 1
        func middle(_ i: Int, _ j: Int) -> CGPoint {
          CGPoint(x: (points[i].x + points[j].x) / 2, y: (points[i].y + points[j].y) / 2)
        }
        result.move(to: middle((n - 1) / step * step, 0))
        for i in Swift.stride(from: 0, to: n, by: step) {
          result.addQuadCurve(to: middle(i, i + step < n ? i + step : 0), control: points[i])
        }
        result.closeSubpath()
      }
    }
    return result
  }

  func draw(_ c: CGContext, visited: Int) {
    c.saveGState()
    c.setLineCap(.round)
    c.setLineJoin(.round)
    // Bathymetry, soundings and the dotted sailing lanes go below land.
    let sea = contour { (116...121).contains($0) }
    c.line(sea, Ink.color(0x389eac, 0.5), 1.2)
    c.paint(sea, Ink.color(0x1c839c))
    c.paint(contour { (118...121).contains($0) }, Ink.color(0x195478))
    c.paint(contour { (120...121).contains($0) }, Ink.color(0x143760))
    let land = contour { $0 >= 122 || $0 == 115 }
    for (width, tint): (CGFloat, Int) in [
      (8, 0x1c7285), (5, 0x2bb9b1), (3, 0x6ce0ca), (1.4, 0xd0ffe0),
    ] {
      c.line(land, Ink.color(tint), width)
    }
    c.saveGState()
    c.translateBy(x: 0.1, y: 1.4)
    c.paint(land, Ink.color(0x114c55))
    c.restoreGState()
    Ink.wash(
      c, land, [Ink.color(0x6abc6a), Ink.color(0x3c9c66), Ink.color(0x16745a)],
      from: CGPoint(x: 65, y: 0), to: CGPoint(x: 94, y: 135))
    c.line(land, Ink.color(0xfdedab), 0.72)
    // Contour terraces, sun-facing rims and a cast shadow to the southeast.
    for (limit, top, base) in [
      (125, 0x87cf60, 0x4db36c), (124, 0xb0df62, 0x86c859),
      (123, 0xe3ed82, 0xbad35b), (122, 0xfff6b0, 0xdad565),
    ] {
      let belt = contour { (122...limit).contains(Int($0)) }
      c.saveGState()
      c.translateBy(x: 0.55, y: 1.12)
      c.paint(belt, Ink.color(0x164942, 0.33))
      c.restoreGState()
      Ink.wash(
        c, belt, [Ink.color(top), Ink.color(base)], from: CGPoint(x: 64, y: 10),
        to: CGPoint(x: 93, y: 110))
      c.line(belt, Ink.color(0xfff3a2, 0.42), 0.25)
    }
    let roads = contour { $0 >= 127 }
    c.line(roads, Ink.color(0x71422b, 0.38), 0.85)
    Ink.wash(
      c, roads, [Ink.color(0xffdf82), Ink.color(0xe7954a)], from: .zero, to: CGPoint(x: 25, y: 123))
    c.paint(contour { (130...133).contains($0) }, Ink.color(0xffdf86))
    c.paint(contour { (130...131).contains($0) }, Ink.color(0xfff3ba))
    // Place vegetation only on forest samples. Stable seed across loads,
    // no noise in the per-frame path or on top of the route highlights.
    for i in Swift.stride(from: width * 2, to: terrain.count - width * 2, by: 7) {
      let x = CGFloat(i % width)
      let y = CGFloat(i / width)
      let hash = (i * 1_103_515_245 + 12345) >> 16
      if terrain[i] == 126 && hash % 4 == 0 && terrain[i - width] == 126 && terrain[i + 1] == 126 {
        let r = CGFloat(7 + hash % 5) / 10
        c.paint(oval(x + 0.28, y + 0.52, r), Ink.color(0x06484b, 0.52))
        c.paint(oval(x, y, r * 0.9), Ink.color(0x4dad65))
        c.paint(oval(x - 0.18, y - 0.24, r * 0.54), Ink.color(0x9ade74, 0.86))
      } else if terrain[i] <= 114 && hash % 19 == 1 {
        let glint = CGMutablePath()
        glint.move(to: CGPoint(x: x - 1, y: y))
        glint.addQuadCurve(to: CGPoint(x: x + 1, y: y), control: CGPoint(x: x, y: y + 0.7))
        c.line(glint, Ink.color(0x9efff2, 0.4), 0.34)
      }
    }
    let lanes = CGMutablePath()
    for i in sections.indices where sections[i] <= 49 {
      let x = i % 28
      let y = i / 28
      let start = CGPoint(x: 12 + 8 * x, y: 20 + 8 * y)
      for delta in [1, 28] where i + delta < sections.count && (delta == 28 || x < 27) {
        let a = sections[i]
        let b = sections[i + delta]
        guard b <= 49 else { continue }
        // Multi-cell open water is a continuous area, not a road grid.
        if (39...42).contains(a) || (39...42).contains(b) {
          // The eastern shipping lanes meet at Mossdeep, then wind
          // around Sootopolis. Never connect every pair of sea cells.
          let channel =
            delta == 1
            ? (y == 3 && x <= 23) || (y == 7 && (21...23).contains(x))
            : (x == 24 && y >= 3)
          if !channel { continue }
        }
        let end = CGPoint(x: start.x + (delta == 1 ? 8 : 0), y: start.y + (delta == 28 ? 8 : 0))
        lanes.move(to: start)
        lanes.addLine(to: end)
      }
    }
    c.line(lanes, Ink.color(0x0b4246, 0.27), 1.2)
    c.setLineDash(phase: 0, lengths: [0.85, 1.15])
    c.line(lanes, Ink.color(0xfffbe3, 0.93), 0.67)
    c.setLineDash(phase: 0, lengths: [])
    for id in 0..<16 {
      guard let first = sections.firstIndex(of: UInt8(id)),
        let last = sections.lastIndex(of: UInt8(id))
      else { continue }
      let x = CGFloat(12 + first % 28 * 8)
      let y = CGFloat(20 + first / 28 * 8)
      let dx = CGFloat(last % 28 - first % 28) * 8
      let dy = CGFloat(last / 28 - first / 28) * 8
      let city = roundedPath(CGRect(x: x - 3.6, y: y - 3.6, width: 7.2 + dx, height: 7.2 + dy), 3.6)
      let known = visited & (1 << id) != 0
      let colors = id < 7 ? [Ink.foam, Ink.sea, Ink.teal] : [Ink.lemon, Ink.poppy, Ink.copper]
      c.saveGState()
      c.translateBy(x: 0, y: 0.72)
      c.line(city, Ink.color(0x072a37, 0.68), 1.6)
      c.restoreGState()
      c.line(city, Ink.ink, 1.2)
      Ink.wash(
        c, city, known ? colors : [Ink.paper, Ink.color(0x7d9eaa), Ink.deep],
        from: CGPoint(x: x, y: y - 3.6), to: CGPoint(x: x + dx / 3, y: y + dy + 4))
      c.line(city, Ink.paper, 0.55)
      c.paint(oval(x + dx / 2, y + dy / 2, 1.6), known ? Ink.paper : Ink.deep)
      c.paint(oval(x - 1.4, y - 1.8, 0.72), Ink.paper)
    }
    c.restoreGState()
  }
}

enum NavPageArt {
  static let accents = [
    Ink.color(0xff7556), Ink.color(0x88c6ff), Ink.color(0xff99ce), Ink.foam, Ink.lemon,
  ]

  static func image(_ width: Int, _ height: Int, _ paint: (CGContext) -> Void) -> CGImage? {
    guard
      let c = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    c.translateBy(x: 0, y: CGFloat(height))
    c.scaleBy(x: 1, y: -1)
    paint(c)
    return c.makeImage()
  }

  static func atlas(_ p: NavPage) -> CGImage? {
    guard let source = HoennAtlas() else { return nil }
    return atlas(source, visited: p.visited)
  }

  static func atlas(_ source: HoennAtlas, visited: Int) -> CGImage? {
    // The east coast extends one tile beyond the 240px LCD. Reserve
    // another four pixels on both sides for the foam and shadow.
    return image(1536, 960) { c in
      c.scaleBy(x: 6, y: 6)
      c.translateBy(x: 4, y: 0)
      source.draw(c, visited: visited)
    }
  }

  static func place(_ image: CGImage, in rect: CGRect, _ c: CGContext) {
    c.saveGState()
    c.translateBy(x: rect.minX, y: rect.maxY)
    c.scaleBy(x: 1, y: -1)
    c.draw(image, in: CGRect(origin: .zero, size: rect.size))
    c.restoreGState()
  }

  static func map(_ c: CGContext, _ p: NavPage, _ viewport: CGRect, _ atlas: CGImage) {
    let camera = NavProjection(p, in: viewport)
    let frame = roundedPath(viewport, 19)
    c.saveGState()
    c.addPath(frame)
    c.clip()
    Ink.wash(
      c, frame, [Ink.color(0x20647d), Ink.color(0x103453), Ink.color(0x0d2541)],
      from: CGPoint(x: viewport.midX, y: viewport.minY),
      to: CGPoint(x: viewport.midX, y: viewport.maxY))
    c.saveGState()
    c.translateBy(x: camera.origin.x, y: camera.origin.y)
    c.scaleBy(x: camera.scale, y: camera.scale)
    let graticule = CGMutablePath()
    for i in -20...30 {
      let d = CGFloat(i * 16 + 8)
      graticule.move(to: CGPoint(x: d, y: -320))
      graticule.addLine(to: CGPoint(x: d, y: 480))
      graticule.move(to: CGPoint(x: -320, y: d))
      graticule.addLine(to: CGPoint(x: 560, y: d))
    }
    c.line(graticule, Ink.color(0x91ffef, 0.15), 0.28)
    c.interpolationQuality = .high
    place(atlas, in: CGRect(x: -4, y: 0, width: 256, height: 160), c)
    c.restoreGState()
    let player = camera.point(p.player.center)
    let focus = camera.point(p.focus)
    let r = min(17, max(10, 5 * camera.scale))
    let safe = viewport.insetBy(dx: r + 5, dy: r + 5)
    let here = CGPoint(
      x: min(safe.maxX, max(safe.minX, player.x)), y: min(safe.maxY, max(safe.minY, player.y)))
    // A ruby drop marks the trainer, while the movable sight stays hollow.
    // Offset the head vertically so both read even on the same tile.
    c.setLineJoin(.round)
    c.setLineCap(.round)
    c.saveGState()
    c.translateBy(x: player.x, y: player.y)
    c.scaleBy(x: r / 14, y: r / 14)
    // Fold the head sideways as it approaches the north edge. The tip
    // stays on the trainer throughout, even at a fractional zoom.
    let fold = min(1, max(0, 1.62 - (player.y - viewport.minY) / (1.6 * r)))
    c.rotate(by: fold * .pi / 2 * (p.player.x < 14 ? 1 : -1))
    let pin = CGMutablePath()
    pin.move(to: .zero)
    pin.addCurve(
      to: CGPoint(x: -11, y: -20), control1: CGPoint(x: -5, y: -8),
      control2: CGPoint(x: -11, y: -11))
    pin.addArc(
      center: CGPoint(x: 0, y: -20), radius: 11, startAngle: .pi, endAngle: .pi * 2,
      clockwise: false)
    pin.addCurve(to: .zero, control1: CGPoint(x: 11, y: -11), control2: CGPoint(x: 5, y: -8))
    pin.closeSubpath()
    c.paint(oval(0, 0, 4.4), Ink.ink)
    c.line(oval(0, 0, 4.4), Ink.paper, 1.5)
    c.line(pin, Ink.ink, 4)
    Ink.wash(
      c, pin, [Ink.lemon, Ink.poppy, Ink.red], from: CGPoint(x: -7, y: -30),
      to: CGPoint(x: 3, y: -14))
    c.line(pin, Ink.paper, 1.5)
    c.paint(oval(0, -20, 6.3), Ink.ink)
    c.paint(oval(0, -20, 4.1), Ink.paper)
    c.paint(oval(-6, -26, 1.45), Ink.paper)
    c.restoreGState()
    if !viewport.contains(player) {
      // A bearing on the rim distinguishes an off-chart player from
      // a pin that is actually on the edge cell.
      c.saveGState()
      c.translateBy(x: here.x, y: here.y)
      c.rotate(by: atan2(player.y - here.y, player.x - here.x))
      let arrow = CGMutablePath()
      arrow.addLines(between: [
        CGPoint(x: 9, y: 0), CGPoint(x: -6, y: 7), CGPoint(x: -3, y: 0), CGPoint(x: -6, y: -7),
      ])
      arrow.closeSubpath()
      c.line(arrow, Ink.ink, 4)
      c.paint(arrow, Ink.poppy)
      c.line(arrow, Ink.paper, 1.5)
      c.restoreGState()
    }
    let sight = CGMutablePath()
    for i in 0..<4 {
      let a = CGFloat(i) * CGFloat.pi / 2
      sight.move(to: CGPoint(x: focus.x + cos(a + 0.25) * r, y: focus.y + sin(a + 0.25) * r))
      sight.addArc(
        center: focus, radius: r, startAngle: a + 0.25, endAngle: a + 1.32, clockwise: false)
      sight.move(to: CGPoint(x: focus.x + cos(a) * (r + 3), y: focus.y + sin(a) * (r + 3)))
      sight.addLine(to: CGPoint(x: focus.x + cos(a) * (r - 2), y: focus.y + sin(a) * (r - 2)))
    }
    c.line(sight, Ink.ink, 5)
    c.line(sight, Ink.lemon, 2.25)
    c.restoreGState()
    c.line(frame, Ink.color(0x9afdda, 0.55), 1.1)
  }

  // Translate the 10 x 10 street tile identities into clean vector roads
  // and enamel POIs. The BG buffer changes at the boundary of a split city.
  static func streets(_ c: CGContext, tiles: [UInt8], in rect: CGRect) {
    guard tiles.count == 100, !rect.isEmpty else { return }
    c.saveGState()
    let plate = roundedPath(rect, 11)
    c.line(plate, Ink.ink, 6)
    c.paint(plate, Ink.paper)
    c.line(plate, Ink.foam, 2)
    c.addPath(plate)
    c.clip()
    c.translateBy(x: rect.minX, y: rect.minY)
    c.scaleBy(x: rect.width / 100, y: rect.height / 100)
    let roads = CGMutablePath()
    let joins = [
      8: 15, 9: 10, 10: 5, 11: 1, 12: 2, 13: 8, 14: 4, 15: 9, 16: 3, 17: 6, 18: 12, 19: 11, 20: 13,
      21: 7, 22: 14, 27: 10, 28: 5,
    ]
    let colors = [
      2: Ink.red, 3: Ink.orange, 4: Ink.copper, 5: Ink.color(0x297edf), 6: Ink.deep, 23: accents[2],
      30: Ink.teal,
    ]
    for (i, t) in tiles.enumerated() {
      let x = CGFloat(i % 10) * 10
      let y = CGFloat(i / 10) * 10
      let tile = CGRect(x: x, y: y, width: 10.1, height: 10.1)
      if t == 7 || t == 29 || (24...28).contains(t) {
        c.setFillColor(
          t == 24
            ? Ink.color(0x79d6eb) : t == 7 || t == 29 ? Ink.color(0x83d9a0) : Ink.color(0xc4cbc6))
        c.fill(tile.insetBy(dx: -0.15, dy: -0.15))
      }
      if let mask = joins[Int(t)] {
        for (i, d) in [(0, -5), (5, 0), (0, 5), (-5, 0)].enumerated() where mask & (1 << i) != 0 {
          roads.move(to: CGPoint(x: x + 5, y: y + 5))
          roads.addLine(to: CGPoint(x: x + 5 + CGFloat(d.0), y: y + 5 + CGFloat(d.1)))
        }
      } else if let color = colors[Int(t)] {
        let poi = roundedPath(tile.insetBy(dx: 1, dy: 1), 2)
        c.paint(poi, color)
        if t == 2 {
          c.setFillColor(Ink.paper)
          c.fill(CGRect(x: x + 2, y: y + 4, width: 6, height: 2))
          c.fill(CGRect(x: x + 4, y: y + 2, width: 2, height: 6))
        }
      }
    }
    c.setLineCap(.round)
    c.line(roads, Ink.color(0x9a7056), 2.6)
    c.restoreGState()
  }

  static func radar(_ c: CGContext, _ stats: [UInt8], in rect: CGRect) {
    let center = CGPoint(x: rect.midX, y: rect.midY)
    let r = min(rect.width * 0.291, rect.height * 0.323)
    func at(_ i: Int, _ distance: CGFloat) -> CGPoint {
      let a = CGFloat(i) * 2 * CGFloat.pi / 5 - CGFloat.pi / 2
      return CGPoint(x: center.x + cos(a) * distance * r, y: center.y + sin(a) * distance * r)
    }
    let spokes = CGMutablePath()
    let silhouette = CGMutablePath()
    c.setLineJoin(.round)
    for ring in 1...4 {
      let path = CGMutablePath()
      path.addLines(between: (0..<5).map { at($0, CGFloat(ring) / 4) })
      path.closeSubpath()
      c.line(path, Ink.color(0xc0ffec, ring == 4 ? 0.67 : 0.24), ring == 4 ? 1.6 : 1)
    }
    for i in 0..<5 {
      spokes.move(to: center)
      spokes.addLine(to: at(i, 1))
      let point = at(i, CGFloat(stats[i]) / 255)
      if i == 0 { silhouette.move(to: point) } else { silhouette.addLine(to: point) }
      c.paint(oval(at(i, 1).x, at(i, 1).y, 3.2), accents[i])
      var q = at(i, 1.27)
      if i == 1 || i == 4 { q.y -= min(14, r * 0.23) }
      let width = rect.width * 0.25
      let a = CGRect(x: q.x - width / 2, y: q.y - 10, width: width, height: 20)
      c.label(
        NavPage.categories[i].uppercased(), a, size: min(17, r * 0.23), color: accents[i],
        strong: true)
    }
    silhouette.closeSubpath()
    c.line(spokes, Ink.color(0xadffee, 0.45), 1)
    c.paint(silhouette, Ink.color(0x1bfbb7, 0.58))
    c.line(silhouette, Ink.foam, 2.1)
    c.paint(oval(center.x, center.y, 3.4), Ink.foam)
  }

  static func portrait() -> CGImage? {
    var pixels = [UInt32](repeating: 0, count: 4096)
    guard navPagesPortrait(&pixels) else { return nil }
    return bitmap(pixels, height: 64)
  }

  static func ribbons() -> CGImage? {
    var pixels = [UInt32](repeating: 0, count: 32 * 1024)
    guard navPagesRibbonSheet(&pixels) else { return nil }
    return bitmap(pixels, height: 1024)
  }

  static func bitmap(_ pixels: [UInt32], height: Int) -> CGImage? {
    let width = pixels.count / height
    guard let provider = CGDataProvider(data: pixels.withUnsafeBytes { Data($0) } as CFData)
    else { return nil }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 4 * width,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  static func winner(_ c: CGContext, _ e: NavPage.Entry, in rect: CGRect) {
    // Keep the count and name legible even in a two-column list.
    let radius = min(18, rect.height * 0.35)
    let x = rect.minX + radius + 6
    let y = rect.midY - 2
    let tails = CGMutablePath()
    for sign: CGFloat in [-1, 1] {
      tails.move(to: CGPoint(x: x, y: y))
      for (u, v): (CGFloat, CGFloat) in [(0.73, 0.36), (1, 1.36), (0.57, 1.18), (0.3, 1.5)] {
        tails.addLine(to: CGPoint(x: x + u * radius * sign, y: y + v * radius))
      }
      tails.closeSubpath()
    }
    c.paint(tails, Ink.orange)
    c.paint(oval(x, y, radius), Ink.lemon)
    c.line(oval(x, y, radius - 2), Ink.copper, 0.9)
    c.label(
      String(e.rank),
      CGRect(
        x: x - radius + 2, y: y - radius, width: radius * 2 - 4,
        height: radius * 2), size: radius * 1.33, color: Ink.deep, strong: true)
    let left = x + radius + 7
    let h = min(23, rect.height * 0.53)
    let line = CGRect(x: left, y: rect.midY - h * 0.91, width: rect.maxX - left - 7, height: h)
    c.label(e.displayName, line, size: h * 0.95, color: Ink.paper, strong: true, left: true)
    c.label(
      "Lv. \(e.level)  ·  \(e.place)", line.offsetBy(dx: 0, dy: h * 0.83),
      size: min(15, h * 0.65), color: Ink.paper, left: true)
  }

  private static func shelf(_ c: CGContext, _ p: NavPage, _ plan: NavPageLayout, _ sheet: CGImage) {
    c.interpolationQuality = .none
    if p.regular > 0 && p.regular < p.medals.count {
      let gift = plan.medals[p.regular]
      c.setFillColor(Ink.color(0x8ffed1, 0.42))
      c.fill(
        CGRect(
          x: gift.minX, y: gift.minY - 3.5, width: (plan.content.midX - gift.minX) * 2, height: 1))
    }
    for (i, r) in plan.medals.enumerated() {
      let src = CGRect(x: 0, y: Int(p.medals[i]) * 32, width: 32, height: 32)
      guard let ribbon = sheet.cropping(to: src) else { continue }
      let selected = p.kind == NPInspect && i == p.cursor
      if selected {
        let tile = roundedPath(r.insetBy(dx: 0.5, dy: 0.5), min(11, r.width * 0.22))
        Ink.wash(c, tile, [Ink.teal, Ink.deep], from: r.origin, to: CGPoint(x: r.midX, y: r.maxY))
        c.line(tile, Ink.lemon, 2)
      }
      let inset = r.width * (selected ? 0.03 : 0.08)
      place(ribbon, in: r.insetBy(dx: inset, dy: inset), c)
      guard selected else { continue }
      // Like the inspection OBJ, the enlarged emblem keeps even a dense
      // four-row collection readable without obscuring adjoining ribbons.
      let bar = plan.ribbonCaption
      let bezel = roundedPath(bar, 14)
      Ink.wash(
        c, bezel, [Ink.teal, Ink.deep, Ink.ink], from: bar.origin,
        to: CGPoint(x: bar.maxX, y: bar.midY))
      c.line(bezel, Ink.color(0x8ffed1, 0.45), 1)
      let d = bar.height - 4
      let icon = CGRect(x: bar.minX + 7, y: bar.minY + 2, width: d, height: d)
      place(ribbon, in: icon, c)
      let text = CGRect(
        x: icon.maxX + 4, y: bar.minY + 2, width: bar.maxX - icon.maxX - 17,
        height: bar.height - 4)
      let title =
        p.detail.isEmpty ? text : text.divided(atDistance: text.height / 2, from: .minYEdge).slice
      c.label(p.title, title, size: min(24, bar.height * 0.37), color: Ink.lemon, strong: true)
      c.label(
        p.detail, title.offsetBy(dx: 0, dy: title.height), size: min(20, bar.height * 0.31),
        color: Ink.paper)
    }
  }

  static func screen(
    _ c: CGContext, page p: NavPage, layout plan: NavPageLayout,
    bounds: CGRect, atlas: CGImage?, face: CGImage?, ribbons: CGImage? = nil
  ) {
    let box = plan.stage
    c.saveGState()
    defer { c.restoreGState() }
    Ink.wash(
      c, CGPath(rect: bounds, transform: nil), [Ink.teal, Ink.deep, Ink.ink],
      from: CGPoint(x: bounds.minX, y: bounds.minY), to: CGPoint(x: bounds.maxX, y: bounds.maxY))
    guard !box.isEmpty else { return }
    for i in 1...5 {
      c.line(
        oval(box.minX + box.width * 0.22, box.midY, box.width * CGFloat(i) * 0.18),
        Ink.color(0x64ffdc, 0.09), 1)
    }
    let head = plan.heading
    if p.kind == NPOpening {
      let d = min(box.width, box.height) * 0.51
      c.translateBy(x: box.midX - d / 2, y: box.midY - d / 2)
      Ink.device(c, size: d)
      Ink.needle(c, size: d)
      return
    }
    c.saveGState()
    c.translateBy(x: head.minX, y: head.minY)
    Ink.device(c, size: head.height)
    if p.kind == NPMap && p.focus != p.player.center {
      let dx = p.player.center.x - p.focus.x
      let dy = p.player.center.y - p.focus.y
      c.translateBy(x: head.height / 2, y: head.height / 2)
      c.rotate(by: atan2(dx, -dy))
      c.translateBy(x: -head.height / 2, y: -head.height / 2)
    }
    Ink.needle(c, size: head.height)
    c.restoreGState()
    let hx = head.minX + head.height + 5
    let hw = head.maxX - hx - 10
    let h = head.height
    var line = CGRect(x: hx, y: head.minY, width: hw, height: h * 0.61)
    if p.collection && p.count > 1 {
      let width = min(96, hw * 0.35)
      let counter = CGRect(
        x: line.maxX - width, y: line.minY + 4, width: width, height: line.height - 8)
      c.paint(roundedPath(counter, counter.height / 2), Ink.deep)
      c.label(
        "\(p.member + 1) / \(p.count)", counter.insetBy(dx: 6, dy: 0),
        size: min(17, h * 0.28), color: Ink.foam)
      line.size.width -= width + 5
    }
    c.label(
      p.heading.uppercased(), line, size: min(34, h * 0.55), color: Ink.lemon, strong: true,
      left: true)
    c.label(
      p.caption, CGRect(x: hx, y: line.maxY - 1, width: hw, height: h * 0.34),
      size: min(16, h * 0.27), color: Ink.paper, left: true)
    if p.kind == NPMap, let atlas {
      map(c, p, box, atlas)
      c.setAlpha(max(0, 4 * p.zoom - 3))
      streets(c, tiles: p.streets, in: plan.inset)
      return
    }
    if p.menu { return }
    if p.kind == NPNoWinners {
      let d = min(box.height - 38, box.width) * 0.76
      c.saveGState()
      c.translateBy(x: box.midX - d / 2, y: box.midY - d / 2 - 18)
      Ink.device(c, size: d)
      Ink.needle(c, size: d)
      c.restoreGState()
      c.label(
        p.detail, CGRect(x: box.minX, y: box.midY + d / 2 - 12, width: box.width, height: 32),
        size: 20, color: Ink.paper)
      return
    }
    let well = plan.portrait
    let panel = plan.content
    let lens = oval(well.midX, well.midY, well.width * 0.46)
    Ink.wash(
      c, lens, [Ink.sea, Ink.teal, Ink.deep], from: CGPoint(x: well.midX, y: well.minY),
      to: CGPoint(x: well.midX, y: well.maxY))
    c.line(lens, Ink.foam, 1.5)
    c.setLineDash(phase: 0, lengths: [1, 6])
    c.line(oval(well.midX, well.midY, well.width * 0.49), Ink.lemon, 3)
    c.setLineDash(phase: 0, lengths: [])
    if let face {
      c.saveGState()
      c.setShadow(offset: CGSize(width: 0, height: -3), blur: 5, color: Ink.ink)
      c.interpolationQuality = face.width == 64 ? .none : .high
      place(face, in: well.insetBy(dx: well.width * 0.05, dy: well.height * 0.05), c)
      c.restoreGState()
    } else if p.kind == NPParty && p.person?.species == 0 {
      c.label("↩", well, size: well.height * 0.5, color: Ink.paper)
    }
    if let profile = plan.profile {
      for field in profile.fields {
        var line = field.frame
        line.size.height = profile.titleHeight
        c.label(
          field.title, line, size: profile.size * 0.9, color: Ink.foam, strong: true, left: true)
        line.origin.y = line.maxY
        line.size.height = profile.lineHeight
        for text in field.lines {
          c.label(text, line, size: profile.size, color: Ink.paper, left: true)
          line.origin.y += line.height
        }
      }
    } else if p.collection, let ribbons {
      shelf(c, p, plan, ribbons)
    } else if p.person?.species != 0 {
      radar(c, p.traits, in: panel)
      let text = CGRect(x: well.minX, y: well.maxY + 1, width: well.width * 0.37, height: 15)
      c.label("SHEEN", text, size: 11, color: Ink.foam, strong: true)
      let track = CGRect(
        x: text.maxX + 3, y: well.maxY + 7, width: well.maxX - text.maxX - 9, height: 4)
      c.paint(roundedPath(track, 2), Ink.ink)
      if p.sheen > 0 {
        var fill = track
        fill.size.width *= CGFloat(p.sheen) / 255
        c.paint(roundedPath(fill, 2), Ink.lemon)
      }
      if p.kind == NPStats {
        for (i, glyph) in ["●", "■", "▲", "♥"].enumerated() {
          let q = CGRect(
            x: well.minX + CGFloat(i) * well.width / 4, y: well.minY - 18, width: well.width / 4,
            height: 17)
          c.label(
            glyph, q, size: 14, color: p.marks & (1 << i) == 0 ? Ink.color(0x72b6b9) : Ink.lemon)
        }
      } else {
        let count = p.count - 1
        for i in 0..<count {
          let x = well.midX + (CGFloat(i) - CGFloat(count - 1) / 2) * 13
          let dot = oval(x, well.minY - 9, 3.5)
          c.paint(dot, i == p.member ? Ink.lemon : Ink.deep)
          c.line(dot, Ink.foam, 0.8)
        }
      }
    }
  }
}

#if canImport(UIKit)
  import UIKit

  private final class PageButton: UIButton {
    private let icon = UIImageView()
    private let text = UILabel()
    private var winner: NavPage.Entry?
    private var active = false
    var action: NavPageAction?

    override init(frame: CGRect) {
      super.init(frame: frame)
      isOpaque = false
      contentMode = .redraw
      icon.contentMode = .scaleAspectFit
      text.adjustsFontSizeToFitWidth = true
      text.minimumScaleFactor = 0.42
      text.baselineAdjustment = .alignCenters
      text.textColor = UIColor(cgColor: Ink.paper)
      addSubview(icon)
      addSubview(text)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
      didSet { alpha = isHighlighted ? 0.64 : 1 }
    }

    func set(_ b: NavPageLayout.Button) {
      frame = b.frame
      if action != b.action { cancelTracking(with: nil) }
      action = b.action
      winner = b.winner
      icon.isHidden = winner != nil
      text.isHidden = winner != nil
      text.text = b.title.uppercased()
      active = b.selected
      icon.image = UIImage(
        systemName: b.icon, withConfiguration: UIImage.SymbolConfiguration(weight: .bold))
      icon.tintColor = UIColor(cgColor: active ? Ink.lemon : Ink.foam)
      let direction = [
        "arrow.left": "Left", "arrow.right": "Right", "arrow.up": "Up", "arrow.down": "Down",
        "chevron.up": "Previous", "chevron.down": "Next",
      ]
      accessibilityLabel = b.title.isEmpty ? direction[b.icon] : b.title
      if let e = winner {
        let count = e.rank == 1 ? "1 ribbon" : "\(e.rank) ribbons"
        accessibilityLabel = "\(e.label), \(e.place), \(count)"
      }
      accessibilityTraits = active && b.action != .key(1) ? [.button, .selected] : .button
      accessibilityValue = nil
      if case .row = action, ["Circle", "Square", "Triangle", "Heart"].contains(b.title) {
        accessibilityValue = b.icon.hasSuffix(".fill") ? "Marked" : "Unmarked"
      }
      setNeedsLayout()
      setNeedsDisplay()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let w = bounds.width
      let h = bounds.height
      let d = min(23, h * 0.39, w * 0.22)
      let x = (text.text ?? "").isEmpty ? (w - d) / 2 : min(19, w * 0.095)
      icon.frame = CGRect(x: x, y: (h - d) / 2, width: d, height: d)
      let start = x + d + min(10, w * 0.05)
      text.frame = CGRect(x: start, y: 0, width: max(0, w - start - 13), height: h)
      text.font =
        UIFont(name: "AvenirNextCondensed-HeavyItalic", size: min(25, h * 0.45))
        ?? .boldSystemFont(ofSize: 19)
    }

    override func draw(_ rect: CGRect) {
      guard let c = UIGraphicsGetCurrentContext() else { return }
      let r = bounds.insetBy(dx: 3, dy: 4)
      let path = roundedPath(r, min(16, r.height / 3))
      c.paint(roundedPath(r.offsetBy(dx: 0, dy: 2), 14), Ink.ink)
      Ink.wash(
        c, path,
        active ? [Ink.poppy, Ink.red, Ink.copper] : [Ink.color(0x184152), Ink.deep, Ink.ink],
        from: CGPoint(x: r.minX, y: r.minY), to: CGPoint(x: r.midX, y: r.maxY + 6))
      c.line(path, active ? Ink.lemon : Ink.color(0x6de5df, 0.34), active ? 1.8 : 1)
      if let winner { NavPageArt.winner(c, winner, in: r) }
    }
  }

  // Capture VRAM on the game thread. Only the copied terrain and the
  // visited flags enter Core Graphics on the worker.
  @MainActor private final class PendingChart {
    weak var owner: NavPages?
    let visited: Int
    private(set) var image: CGImage?
    private(set) var finished = false

    init?(_ owner: NavPages, visited: Int) {
      guard let terrain = HoennAtlas() else { return nil }
      self.owner = owner
      self.visited = visited
      DispatchQueue.global(qos: .userInitiated).async { [weak self] in
        let painted = NavPageArt.atlas(terrain, visited: visited)
        DispatchQueue.main.async { [weak self] in
          self?.image = painted
          self?.finished = true
        }
      }
    }
  }

  final class NavPagesHUD: UIView {
    private var pending: PendingChart?
    private weak var model: NavPages?
    private var page: NavPage?
    private var space = CGRect.zero
    private var plan: NavPageLayout?
    private var atlas, face, ribbons: CGImage?
    private var buttons = [PageButton]()
    private let ribbonButtons = RibbonButtons()
    private let chart = UIControl()
    private let info = UILabel()
    private let feedback = UISelectionFeedbackGenerator()

    override init(frame: CGRect) {
      super.init(frame: frame)
      isHidden = true
      clipsToBounds = true
      contentMode = .redraw
      info.isAccessibilityElement = true
      info.accessibilityTraits = .header
      addSubview(info)
      chart.isAccessibilityElement = true
      chart.accessibilityLabel = "Hoenn map"
      chart.accessibilityHint = "Tap the chart to move the cursor."
      chart.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(point(_:))))
      addSubview(chart)
    }
    required init?(coder: NSCoder) { fatalError() }

    func arrange(_ layout: Layout, available: CGRect) {
      frame = layout.mode == .field ? available : layout.screen
      space = available.offsetBy(dx: -frame.minX, dy: -frame.minY)
      setNeedsLayout()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      guard let p = page else { return }
      let next = NavPageLayout(p, in: space)
      plan = next
      ribbonButtons.arrange(in: self, page: p, plan: next, model: model)
      chart.frame = next.stage
      chart.isHidden = p.kind != NPMap
      info.frame = next.heading
      while buttons.count < next.buttons.count {
        let button = PageButton()
        button.addTarget(self, action: #selector(pressed(_:)), for: .touchUpInside)
        addSubview(button)
        buttons.append(button)
      }
      for (i, b) in buttons.enumerated() {
        b.isHidden = i >= next.buttons.count
        if !b.isHidden { b.set(next.buttons[i]) }
      }
      setNeedsDisplay()
    }

    @objc private func pressed(_ sender: PageButton) {
      guard let action = sender.action, !sender.isHidden else { return }
      model?.tap(action)
    }
    override func accessibilityPerformEscape() -> Bool {
      guard let p = page, !p.closing, p.kind != NPOpening else { return false }
      model?.tap(.key(2))
      return true
    }
    @objc private func point(_ gesture: UITapGestureRecognizer) {
      guard let p = page, p.kind == NPMap, let plan else { return }
      let q = gesture.location(in: self)
      guard !plan.inset.contains(q), let cell = NavProjection(p, in: plan.stage).cell(at: q) else {
        return
      }
      model?.tap(.cell(cell))
    }

    override func draw(_ rect: CGRect) {
      guard let p = page, let plan, let c = UIGraphicsGetCurrentContext() else { return }
      NavPageArt.screen(
        c, page: p, layout: plan, bounds: bounds, atlas: atlas, face: face, ribbons: ribbons)
    }

    func update(_ model: NavPages?) {
      self.model = model
      guard let model, let p = model.page else {
        pending = nil
        if page != nil {
          page = nil
          plan = nil
          face = nil
          atlas = nil
          ribbons = nil
          isHidden = true
          layer.removeAllAnimations()
          for button in buttons { button.cancelTracking(with: nil) }
        }
        return
      }
      let old = page
      // Keep the real opening page and its disabled controls until the
      // chart is ready. Only this frame can accept it, with the live cursor
      // and zoom. Closing or changing screens drops any unfinished work.
      var chartImage: CGImage?
      if p.kind == NPMap && old?.kind == NPOpening && !p.closing {
        if pending?.owner !== model || pending?.visited != p.visited {
          pending = PendingChart(model, visited: p.visited)
        }
        if let pending, !pending.finished { return }
        chartImage = pending?.image
      }
      pending = nil
      isUserInteractionEnabled = !p.closing && p.kind != NPOpening
      guard p != old else { return }
      if p.kind == NPCheck && !p.ready { return }
      if p.collection && !p.ready && old?.collection == true && p.member != old?.member { return }
      isHidden = false
      page = p
      let changed = old?.kind != p.kind
      if changed { for button in buttons { button.cancelTracking(with: nil) } }
      if p.kind == NPMap {
        if atlas == nil || old?.visited != p.visited {
          atlas = chartImage ?? NavPageArt.atlas(p)
        }
      } else {
        atlas = nil
      }
      if p.collection {
        if ribbons == nil { ribbons = NavPageArt.ribbons() }
      } else {
        ribbons = nil
      }
      if p.kind == NPCheck || p.kind == NPParty || p.kind == NPStats || p.collection {
        // A different ribbon title is still the same Pokémon. Its OBJ
        // cannot be sampled again while the selection sprite animates.
        if (changed && !p.collection) || old?.member != p.member || old?.person != p.person
          || (p.kind == NPCheck && old?.cursor != p.cursor) || face == nil
        {
          face = nil
          if p.kind != NPCheck, let e = p.person, e.species > 0 {
            for file in ["rescue/face\(e.species).png", "dex/\(e.species)/face.png"] {
              if let image = UIImage(contentsOfFile: content.appendingPathComponent(file).path)?
                .cgImage
              {
                face = image
                break
              }
            }
          }
          if face == nil { face = NavPageArt.portrait() }
        }
      } else {
        face = nil
      }
      info.accessibilityLabel = [p.heading, p.caption, p.strategy, p.partners, p.intro].filter {
        !$0.isEmpty
      }.joined(separator: ", ")
      if p.kind == NPStats || (p.kind == NPParty && p.person?.species != 0) {
        info.accessibilityValue =
          zip(NavPage.categories, p.traits).map { "\($0) \($1)" }.joined(separator: ", ")
          + ", Sheen \(p.sheen)"
      } else if p.collection {
        var value = "Winner \(p.member + 1) of \(p.count)"
        if p.kind == NPInspect {
          value += ", Ribbon \(p.cursor + 1) of \(p.medals.count), \(p.title) \(p.detail)"
        }
        info.accessibilityValue = value
      } else if p.kind == NPNoWinners {
        info.accessibilityValue = p.detail
      } else {
        info.accessibilityValue = nil
      }
      chart.accessibilityValue = p.heading
      if changed || p.kind != NPMap || p.enlarged != old?.enlarged || p.streets != old?.streets {
        setNeedsLayout()
      }
      setNeedsDisplay()
      if !changed && (p.cursor != old?.cursor || (p.collection && p.member != old?.member)) {
        feedback.selectionChanged()
      }
      if (changed || (p.kind == NPCheck && old?.cursor != p.cursor)) && p.kind != NPOpening {
        if !UIAccessibility.isReduceMotionEnabled {
          let fade = CATransition()
          fade.type = .fade
          fade.duration = 0.16
          layer.add(fade, forKey: "page")
        }
        if UIAccessibility.isVoiceOverRunning {
          UIAccessibility.post(notification: .layoutChanged, argument: info)
        }
      }
    }
  }
#endif
