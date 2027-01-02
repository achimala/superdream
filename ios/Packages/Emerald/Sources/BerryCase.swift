import Foundation

final class BerryCase {
  struct Block: Equatable {
    let color, feel, level: Int
    let tastes: [Int]
    let name: String
    init(_ block: BerryCaseBlock) {
      name = berryText(block.name)
      let raw = block.raw
      color = Int(raw & 255)
      feel = min(99, Int((raw >> 48) & 255))  // 08136EDC
      tastes = (1...5).map { Int((raw >> ($0 * 8)) & 255) }
      level = tastes.max() ?? 0
    }
    var details: String {
      let labels = ["Spicy", "Dry", "Sweet", "Bitter", "Sour"]
      return zip(labels, tastes).compactMap { n, x in x > 0 ? n + " " + String(x) : nil }.joined(
        separator: "   ·   ")
    }
  }

  enum Mode: Int { case normal, safari, feeder, give }

  struct Page: Equatable {
    let blocks: [Block]
    let mode: Mode
    let cursor, action, source: Int
    let message: String
    let choices: [String]
    let actionIDs: [Int]

    var heading: String {
      let place: String
      switch mode {
      case .normal: place = cartridgeText(0x0858_688c)
      case .safari: place = "SAFARI CASE"
      case .feeder: place = "FEEDER CASE"
      case .give: place = "GIVE POKéBLOCK"
      }
      return "\(place)    \(blocks.count) / 40"
    }
    var selectionDetails: String? {
      guard mode != .normal, modal, let current else { return nil }
      return "Lv\(current.level)    FEEL  \(current.feel)\n" + current.details
    }
    var prompt: String? {
      guard message.isEmpty else { return message }
      guard let current else { return nil }
      switch mode {
      case .safari: return "Throw " + current.name + "?"
      case .feeder: return "Place " + current.name + " in the feeder?"
      case .give: return "Give " + current.name + "?"
      case .normal: return current.name
      }
    }
    var modal: Bool { action >= 0 || !message.isEmpty }
    var moving: Bool { source >= 0 }
    var current: Block? { blocks.indices.contains(cursor) ? blocks[cursor] : nil }
    var commands: [String] {
      if action < 0 { return message.isEmpty ? [] : ["Continue"] }
      if !message.isEmpty { return ["Yes", "No"] }
      return choices
    }
  }

  enum Request {
    case row(Int)
    case move, back
    case command(Int)
  }
  private(set) var page: Page?
  private var raw = [BerryCaseBlock](repeating: BerryCaseBlock(), count: 40)
  private var intent: Request?
  private var release = 0
  private var ready = false
  private var remaining = 0

  func reset() {
    page = nil
    intent = nil
    release = 0
    ready = false
  }

  func sample() {
    var state = BerryCaseState()
    guard berryCaseRead(&state, &raw), let mode = Mode(rawValue: Int(state.mode)) else {
      reset()
      return
    }
    if state.closing {
      if page?.mode != mode { reset() }
      ready = false
      intent = nil
      return
    }
    ready = state.ready
    var choices: [String] = []
    if state.action >= 0 && state.message.0 == 0 {
      let labels = state.commands
      choices = [labels.0, labels.1, labels.2].prefix(Int(state.options))
        .map { berryText($0).capitalized }
    }
    let ids = [state.actionIDs.0, state.actionIDs.1, state.actionIDs.2].map { Int($0) }
    let latest = Page(
      blocks: raw.prefix(Int(state.count)).map(Block.init), mode: mode,
      cursor: Int(state.cursor), action: Int(state.action), source: Int(state.source),
      message: berryText(state.message), choices: choices, actionIDs: ids)
    if page?.mode != latest.mode || page?.blocks != latest.blocks || page?.source != latest.source
      || page?.message != latest.message
      || page?.modal != latest.modal
    {
      intent = nil
      release = 0
    }
    page = latest
  }

  func select(_ request: Request) {
    guard let page, ready else { return }
    var intent = request
    switch request {
    case .row(let i):
      guard !page.modal && (0...page.blocks.count).contains(i) else { return }
      if !page.moving && i == page.blocks.count { intent = .back }
    case .command(let i):
      guard page.commands.indices.contains(i) else { return }
      if page.action >= 0 && page.message.isEmpty && page.actionIDs.indices.contains(i)
        && page.actionIDs[i] == 2
      {
        intent = .back
      }
    case .move: guard !page.modal && !page.moving && page.current != nil else { return }
    case .back: break
    }
    remaining = 216
    self.intent = intent
  }

  func input(_ physical: Pad) -> Pad {
    guard let page, let intent else { return physical }
    guard physical.keys == 0, physical.taps == 0, physical.digital == 0, remaining > 0 else {
      self.intent = nil
      return physical
    }
    remaining -= 1
    if release > 0 || !ready {
      release = max(0, release - 1)
      return physical
    }
    var out = physical
    switch intent {
    case .move: out.taps = 4
    case .back: out.taps = 2
    case .row(let i), .command(let i):
      let index = page.modal ? max(0, page.action) : page.cursor
      if index != i {
        out.taps = i > index ? 128 : 64
        // The moving marker can consume an extra VBlank on a scroll.
        release = page.moving ? 2 : 1
        return out
      }
      out.taps = 1
    }
    self.intent = nil
    return out
  }
}
