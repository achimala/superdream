import Foundation

final class Feeding {
  struct Member: Equatable {
    let name: String
    let species, level: Int
    let stats: [Int]
  }

  enum Mode: Equatable {
    case busy, updating, pick
    case confirm(Int)
    case refusal, flight, reaction, advance
    case result(Int)
  }

  struct Page: Equatable {
    let party: [Member]
    let index: Int
    let mode: Mode
    let block, caption: String
    let color, progress: Int
    let labels: [String]
    let gains: [Int]
    let actor, projectile: CGPoint?
    let held: Bool

    var selected: Member? { party.indices.contains(index) ? party[index] : nil }
    var rows: Bool { mode == .pick || mode == .busy }
  }

  enum Request {
    case row(Int)
    case yes, no, next, back
  }
  private(set) var page: Page?
  private var request: Request?
  private var release = false
  private var closing = false

  func reset() {
    closing = false
    page = nil
    request = nil
    release = false
  }

  func sample() {
    var s = FeedingState()
    var members = Array(repeating: FeedingMember(), count: 6)
    guard feedingRead(&s, &members) else {
      reset()
      return
    }
    closing = s.closing
    if closing {
      request = nil
      return
    }
    let party = members.prefix(Int(s.count)).map { member in
      Member(
        name: berryText(member.name), species: Int(member.species), level: Int(member.level),
        stats: withUnsafeBytes(of: member.stats) { $0.bindMemory(to: Int32.self).map(Int.init) })
    }
    let mode: Mode
    if s.throwing {
      mode = s.advance ? .reaction : .flight
    } else if s.picking {
      mode = .pick
    } else if s.confirm {
      mode = .confirm(Int(s.choice))
    } else if s.refused {
      mode = .refusal
    } else if s.advance {
      mode = s.applied ? .result(Int(s.focus)) : .advance
    } else {
      mode = s.updating ? .updating : .busy
    }
    // A result can become visible during a multi-frame window copy.
    // Keep an immediate tap through the first release frame.
    if case .result = mode, mode != page?.mode { release = true }
    let labels =
      [s.labels.0, s.labels.1, s.labels.2, s.labels.3, s.labels.4].map {
        berryText($0).trimmingCharacters(in: .whitespaces)
      } + ["Sheen"]
    let message = berryText(s.message)
    page = Page(
      party: party, index: Int(s.cursor), mode: mode, block: berryText(s.block),
      caption: s.throwing ? String(message.prefix(Int(s.printed))) : message,
      color: Int(s.color), progress: Int(s.progress), labels: labels,
      gains: withUnsafeBytes(of: s.changes) { $0.bindMemory(to: Int32.self).map(Int.init) },
      actor: s.throwing ? CGPoint(x: Int(s.monX), y: Int(s.monY)) : nil,
      projectile: s.airborne ? CGPoint(x: Int(s.blockX), y: Int(s.blockY)) : nil, held: s.held)
  }

  func select(_ intent: Request) {
    guard let page, !closing else { return }
    var intent = intent
    if case .row(let i) = intent, page.mode == .pick, i == page.party.count {
      intent = .back
    }
    switch (page.mode, intent) {
    case (.pick, .row(let i)) where (0...page.party.count).contains(i): break
    case (.pick, .back), (.confirm, .yes), (.confirm, .no), (.confirm, .back),
      (.refusal, .next), (.reaction, .next), (.advance, .next), (.result, .next):
      break
    default: return
    }
    request = intent
  }

  func input(_ pad: Pad) -> Pad {
    guard pad.keys == 0, pad.taps == 0, pad.digital == 0 else {
      request = nil
      return pad
    }
    if release {
      release = false
      return pad
    }
    guard let page, let request else { return pad }
    var out = pad
    switch (request, page.mode) {
    case (.row, .busy): return pad  // Wait for the graph to finish sliding.
    case (.row(let target), .pick) where target != page.index:
      out.taps = target > page.index ? 128 : 64
      release = true
      return out
    case (.yes, .confirm(1)):
      out.taps = 64
      release = true
      return out
    case (.row, .pick), (.yes, .confirm), (.next, .refusal), (.next, .reaction),
      (.next, .advance), (.next, .result):
      out.taps = 1
    case (.no, .confirm), (.back, .confirm), (.back, .pick): out.taps = 2
    default: break
    }
    self.request = nil
    release = true
    return out
  }
}
