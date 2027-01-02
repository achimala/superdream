import Foundation

final class Factory {
  struct Member: Equatable {
    let identity: UInt32
    let species: Int32
    let name, types: String
    let order: Int
    let stats: [Int32]

    init(_ entry: FactoryMember) {
      func text<T>(_ bytes: T) -> String {
        withUnsafeBytes(of: bytes) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
      }
      identity = entry.identity
      species = entry.species
      name = text(entry.name)
      let a = text(entry.primary)
      let b = text(entry.secondary)
      types = a == b ? a : a + " / " + b
      order = Int(entry.order)
      stats = [
        entry.level, entry.hp, entry.maxHP, entry.attack, entry.defense, entry.specialAttack,
        entry.specialDefense, entry.speed,
      ]
    }
  }

  struct Page: Equatable {
    enum Mode { case rent, give, take }
    let mode: Mode
    let members: [Member]
    let slot, cursor: Int
    let heading, prompt, detail: String
    let buttons: [String]
    let popup: Bool
    var ready: Bool

    init(_ state: FactoryState, _ rows: [FactoryMember]) {
      mode = state.rental ? .rent : state.opponent ? .take : .give
      let venue = state.tent ? cartridgeText(0x082c_58a8, until: 0xb8) : cartridgeText(emeraldAddress(0x085e_dae5))
      heading = venue + (state.rental ? "   /   RENTALS" : "   /   SWAP")
      slot = Int(state.slot)
      cursor = Int(state.cursor)
      popup = state.actions || state.confirm
      ready = state.ready
      let start = state.opponent ? 3 : 0
      members = rows[start..<(start + (state.rental ? 6 : 3))].map(Member.init)
      let ordered = members.filter { $0.order > 0 }.sorted { $0.order < $1.order }
      if state.confirm {
        buttons = ["YES", "NO"]
        if state.quit {
          prompt = cartridgeText(emeraldAddress(0x085e_ecbb))
        } else if state.rental {
          prompt = "Rent these three?"
        } else {
          prompt = "Accept \(members[slot].name)?"
        }
      } else if state.actions {
        let action = !state.rental ? "SWAP" : members[slot].order > 0 ? "DESELECT" : "RENT"
        buttons = ["SUMMARY", action, "BACK"]
        prompt = members[slot].name
      } else {
        switch mode {
        case .rent:
          buttons = []
          prompt = "Choose a rental   \(ordered.count) / 3"
        case .give:
          buttons = ["CANCEL"]
          prompt = "Choose a partner to trade"
        case .take:
          buttons = ["RECHOOSE", "CANCEL"]
          prompt = "Choose a replacement"
        }
      }
      if state.opponent {
        detail = "Trading   \(Member(rows[Int(state.outgoing)]).name)"
      } else if state.rental && !ordered.isEmpty {
        detail = ordered.map(\.name).joined(separator: "   ›   ")
      } else {
        detail = state.rental ? "Select three in battle order" : "Your team"
      }
    }

    var choices: Int { popup ? buttons.count : members.count + buttons.count }
  }

  private(set) var page: Page?
  private var target: Int?
  private var release = false, remaining = 0
  private var returning = 0
  private var rows = [FactoryMember](repeating: FactoryMember(), count: 6)

  func reset() {
    page = nil
    returning = 0
    target = nil
    release = false
  }

  func sample() {
    var state = FactoryState()
    guard factoryRead(&state, &rows) else {
      // Keep the departing panel inert until Summary (17–18 ticks)
      // or the field (10 ticks) has a fresh, checked view.
      if let page, returning < 20, factoryBoardExit(page.mode == .rent) {
        returning += 1
        self.page?.ready = false
        target = nil
        release = false
      } else {
        reset()
      }
      return
    }
    returning = 0
    if state.changing {
      target = nil
      page?.ready = false
      return
    }
    let next = Page(state, rows)
    if next.mode != page?.mode || next.members != page?.members || next.buttons != page?.buttons
      || next.popup != page?.popup || !next.ready
    {
      target = nil
    }
    page = next
  }

  func select(_ choice: Int) {
    guard let page, page.ready, (0..<page.choices).contains(choice) else { return }
    target = choice
    remaining = 32
  }

  func input(_ pad: Pad) -> Pad {
    guard pad.keys == 0, pad.taps == 0, pad.digital == 0 else {
      target = nil
      release = false
      return pad
    }
    if release {
      release = false
      return pad
    }
    guard let page, let target, remaining > 0 else { return pad }
    remaining -= 1
    var result = pad
    if page.cursor == target {
      result.taps = 1
      self.target = nil
    } else if page.popup {
      result.taps = target < page.cursor ? 64 : 128
    } else {
      result.taps = target < page.cursor ? 32 : 16
    }
    release = true
    return result
  }
}
