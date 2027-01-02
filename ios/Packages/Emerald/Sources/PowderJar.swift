import Foundation

final class PowderJar {
  struct Page: Equatable {
    let mode: PowderMode
    let prompt, ledger: String
    let labels: [String]
    let list, count, first, cursor: Int
    var title: String {
      switch list {
      case 2: return cartridgeText(emeraldAddress(0x0828_1dfb), until: 0xfe).capitalized
      case 3, 4: return "Decorations"
      case 5: return "Vitamins"
      case 6: return "Held Items"
      case 8: return "Frontier Guide"
      case 9, 10: return "Move Tutor"
      case 87: return cartridgeText(emeraldAddress(0x085e_d91c))
      default: return "Powder Jar"
      }
    }

    var symbol: String {
      switch list {
      case 2: return "star.fill"
      case 3, 4: return "chair.fill"
      case 6: return "bag.fill"
      case 8: return "map.fill"
      case 9, 10: return "bolt.fill"
      case 87: return "circle.hexagongrid.fill"
      default: return "pills.fill"
      }
    }
    var ready: Bool
  }

  private(set) var page: Page?
  private(set) var dim = 0
  private var target: Int?
  private var confirm = false
  private var release = false
  private var keysHeld = false
  private var accepting = false
  private var remaining = 0

  func reset() {
    page = nil
    dim = 0
    target = nil
    release = false
    accepting = false
  }

  func sample() {
    var state = PowderState()
    var rows = [PowderRow](repeating: PowderRow(), count: 6)
    guard powderRead(&state, &rows) else {
      if var prior = page, prior.mode == PowderMessage, prior.list == 9 || prior.list == 10 {
        let fade = powderTutorDim(Int32(prior.list))
        if fade >= 0 {
          reset()
          prior.ready = false
          page = prior
          dim = Int(fade)
          return
        }
      }
      reset()
      return
    }
    dim = 0
    keysHeld = state.keysHeld
    func text<T>(_ field: T) -> String {
      withUnsafeBytes(of: field) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
    if page?.mode != state.mode || page?.list != Int(state.list) || !state.ready { reset() }
    let labels: [String]
    switch state.mode {
    case PowderList:
      labels = rows.prefix(Int(state.count)).map { row in
        let price = text(row.price)
        let name = text(row.name)
        if state.list == 87 { return name.trimmingCharacters(in: .whitespaces) }
        return name + (price.isEmpty ? "" : "     " + price)
      }
    case PowderQuestion: labels = ["Yes", "No"]
    default: labels = state.ready ? ["Continue"] : []
    }
    var ledger: String
    switch state.list {
    case 0, 2, 8: ledger = ""
    case 7: ledger = "Powder  \(state.balance)"
    default: ledger = "\(state.balance) BP"
    }
    if state.cost > 0 { ledger += "    Cost  \(state.cost)" }
    page = Page(
      mode: state.mode, prompt: text(state.message), ledger: ledger, labels: labels,
      list: Int(state.list), count: Int(state.count), first: Int(state.first),
      cursor: Int(state.cursor), ready: state.ready)
  }

  // Row indices are absolute. Scrolling the cartridge window on the way
  // to a tapped row must never change which option gets selected.
  func select(_ index: Int) {
    guard let page, page.ready, page.labels.indices.contains(index - page.first) else { return }
    target = index
    accepting = false
    confirm = true
    remaining = 60
  }

  func scroll(_ forward: Bool) {
    guard let page, page.ready, page.mode == PowderList else { return }
    let index = forward ? page.first + page.labels.count : page.first - 1
    guard (0..<page.count).contains(index) else { return }
    target = index
    accepting = false
    confirm = false
    remaining = 60
  }

  func input(_ pad: Pad) -> Pad {
    guard let page, page.ready, pad.keys == 0, pad.taps == 0, pad.digital == 0,
      remaining > 0
    else {
      target = nil
      release = false
      return pad
    }
    if release {
      release = false
      return pad
    }
    guard let target else { return pad }
    remaining -= 1
    // Item previews can take several VBlanks. Wait for the game to
    // observe the previous release before sending the next tap.
    if keysHeld {
      if accepting { self.target = nil }
      return pad
    }
    var out = pad
    if confirm
      && ((page.mode == PowderList && target == page.count - 1 && page.list != 2)
        || (page.mode == PowderQuestion && target == 1))
    {
      out.taps = 2
    } else if target != page.cursor {
      out.taps = target > page.cursor ? 128 : 64
      release = true
      return out
    } else if confirm {
      out.taps = 1
    }
    // The task may be ready before the next keypad read. Acknowledge
    // once the cartridge sampled A/B or handed off to a different page.
    if confirm { accepting = true } else { self.target = nil }
    return out
  }
}
