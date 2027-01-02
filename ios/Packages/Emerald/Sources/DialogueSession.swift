import Foundation

struct DialoguePage: Equatable {
  let text: String
  let waiting: Bool
  let choice: Int32
  let menu: Int32
  var options: [String] = []
  var labels: [String] {
    if !options.isEmpty { return options }
    switch menu {
    case 1: return ["Petalburg", "Slateport", "Exit"]
    case 2: return ["Mach", "Acro"]
    case 3:
      return [
        cartridgeText(emeraldAddress(0x085e_b7b8)).capitalized.replacingOccurrences(of: " Of ", with: " of "),
        cartridgeText(emeraldAddress(0x085e_b7c7)).capitalized, cartridgeText(emeraldAddress(0x085e_b7d0)).capitalized,
        cartridgeText(emeraldAddress(0x085e_b7db)),
      ]
    default: return ["Yes", "No"]
    }
  }
}

// The controller owns the emulated frame clock. A touch on a word balloon
// holds A, and choosing a response navigates the live cursor before A.
// No input may escape a closed window or race a manual button press.
final class DialogueSession {
  let startMenu = StartMenu()
  let party = PartyMenu()
  let bag = BagMenu()
  let market = MarketMenu()
  let book = IndexBook()
  let storage = StorageMenu()
  let trainerCard = TrainerCard()
  let tactics = PartyTactics()
  let summary = PartySummary()
  private(set) var page: DialoguePage?
  private var buffer = [CChar](repeating: 0, count: 512)
  private var options = [CChar](repeating: 0, count: 128)
  private var ready = false
  private var pressed = false, tapped = false
  private var target: Int32?
  private var remaining = 0
  private var neutral = false
  private var menuDelay = 0

  func sample(fishing: (text: String, waiting: Bool)? = nil) {
    var state = FieldDialogue()
    startMenu.sample()
    party.sample()
    bag.sample()
    market.sample()
    book.sample()
    storage.sample()
    trainerCard.sample()
    tactics.sample()
    summary.sample()
    if let fishing {
      if page?.choice != -1 { cancel() }
      page = DialoguePage(text: fishing.text, waiting: fishing.waiting, choice: -1, menu: 0)
      return
    }
    let capacity = buffer.count
    guard startMenu.page == nil, market.page == nil, book.state == nil, storage.page == nil, trainerCard.page == nil,
      fieldDialogueRead(&state, &buffer, capacity) else {
      page = nil
      cancel()
      return
    }
    let text = String(cString: buffer)
    if page?.choice == -1 && state.choice >= 0 { cancel() }
    if state.choice < 0 || page?.text != text { target = nil }
    let menu = state.choice >= 0 ? fieldScriptMenu() : 0
    if menu != 0 && page?.menu != menu { menuDelay = 3 }
    ready = state.ready && (menu == 0 || menuDelay == 0)
    if menuDelay > 0 { menuDelay -= 1 }
    var next = DialoguePage(text: text, waiting: state.waiting, choice: state.choice, menu: menu)
    if menu >= 4 {
      let count = options.count
      guard fieldScriptLabels(&options, count) else {
        page = nil
        cancel()
        return
      }
      next.options = String(cString: options).split(separator: "\n").map { String($0).capitalized }
    }
    page = next
  }

  private func cancel() {
    pressed = false
    tapped = false
    target = nil
    neutral = false
  }

  func reset() {
    startMenu.reset()
    party.reset()
    bag.reset()
    market.reset()
    book.reset()
    storage.reset()
    trainerCard.reset()
    tactics.reset()
    summary.reset()
    page = nil
    cancel()
  }

  func press(_ down: Bool) {
    pressed = down && page?.choice == -1
    if pressed { tapped = true }
  }

  func select(_ index: Int32) {
    guard let page, page.choice >= 0, page.labels.indices.contains(Int(index)) else { return }
    target = index
    remaining = 24
  }

  func input(_ pad: Pad) -> Pad {
    guard let page else {
      if market.page != nil { return market.input(pad) }
      if storage.page != nil { return storage.input(pad) }
      if book.state != nil { return book.input(pad) }
      if trainerCard.page != nil { return trainerCard.input(pad) }
      if tactics.page != nil { return tactics.input(pad) }
      if summary.page != nil { return summary.input(pad) }
      return startMenu.input(party.input(bag.input(pad)))
    }
    guard pad.keys == 0 && pad.taps == 0 && pad.digital == 0 else {
      cancel()
      return pad
    }
    var result = pad
    if page.choice == -1 {
      if pressed || tapped { result.taps = 1 }
      tapped = false
    } else if let target {
      guard remaining > 0 else {
        cancel()
        return pad
      }
      remaining -= 1
      if neutral || !ready {
        neutral = false
      } else if page.choice == target {
        result.taps = 1
        cancel()
      } else {
        result.taps = target < page.choice ? 64 : 128
        neutral = true
      }
    }
    return result
  }
}
