import Foundation

private func cornerText<T>(_ v: T) -> String {
  withUnsafeBytes(of: v) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

final class GameCorner {
  struct Page: Equatable {
    let mode: CounterMode
    let credit, cash, cursor: Int
    let prompt: String
    let options: [String]
    let ready: Bool
    var canExit: Bool { mode != CornerNotice }
  }
  private(set) var page: Page?
  private var target: Int?
  private var release = false
  private var frames = 0
  private var settle = 0
  func reset() {
    page = nil
    target = nil
    release = false
    settle = 0
  }

  func sample() {
    var state = CounterState()
    guard cornerCounter(&state) else {
      reset()
      return
    }
    let prompt: String
    let options: [String]
    switch state.mode {
    case CornerCoins, CornerDolls, CornerTMs:
      // Each counter keeps the same question and list until the menu closes.
      if let page, page.mode == state.mode {
        prompt = page.prompt
        options = page.options
        break
      }
      if state.mode == CornerCoins {
        // The short HUD question repeats the unit from the preceding price line.
        let unit = cartridgeText(0x0821_050c, until: 0xad)
        prompt = cartridgeText(0x0821_0514, until: 0xac) + unit + "?"
        let rows: [(UInt32, UInt32)] = [(0x085e_b004, 0x085e_b011), (emeraldAddress(0x085e_b017), 0x085e_b023)]
        options =
          rows.map { quantity, price in
            let label = cartridgeText(quantity, until: 0xb7).trimmingCharacters(in: .whitespaces)
            return label + "     ₽" + cartridgeText(price)
          } + ["Exit"]
        break
      }
      prompt = cartridgeText(emeraldAddress(0x0821_060d))
      if state.mode == CornerDolls {
        let rows: [UInt32] = [emeraldAddress(0x085e_afb6), emeraldAddress(0x085e_afcf), emeraldAddress(0x085e_afe8)]
        options =
          rows.map { address in
            let parts = cartridgeText(address).split(separator: " ")
            guard parts.count == 4 else { return "" }
            return parts.prefix(2).joined(separator: " ").capitalized + "     " + parts[2]
          } + ["Exit"]
      } else {
        // Replace the cartridge's three-byte horizontal tab with the HUD gap.
        let rows: [UInt32] = [emeraldAddress(0x085e_b089), emeraldAddress(0x085e_b09c), emeraldAddress(0x085e_b0af), emeraldAddress(0x085e_b0c2), emeraldAddress(0x085e_b0d5)]
        options =
          rows.map { address in
            cartridgeText(address, until: 0xfc) + "     " + cartridgeText(address + 7)
          } + ["Exit"]
      }
    case CornerConfirm:
      prompt = cornerText(state.message)
      options = ["Yes", "No"]
    default:
      prompt = cornerText(state.message)
      options = ["Continue"]
    }
    if page?.mode != state.mode || page?.prompt != prompt {
      target = nil
      release = false
      settle = 4
    }
    if settle > 0 { settle -= 1 }
    page = Page(
      mode: state.mode, credit: Int(state.coins), cash: Int(state.money), cursor: Int(state.cursor),
      prompt: prompt, options: options, ready: state.ready && settle == 0)
  }
  func select(_ index: Int) {
    guard let page, page.ready, page.options.indices.contains(index) else { return }
    target = index
    frames = 42
  }
  func input(_ pad: Pad) -> Pad {
    guard let page, let target else { return pad }
    guard page.ready, frames > 0, pad.keys == 0, pad.digital == 0, pad.taps == 0 else {
      self.target = nil
      return pad
    }
    frames -= 1
    if release {
      release = false
      return pad
    }
    var out = pad
    if page.canExit && target == page.options.count - 1 {
      out.taps = 2
    } else if target == page.cursor {
      out.taps = 1
    } else {
      out.taps = target > page.cursor ? 128 : 64
      release = true
      return out
    }
    self.target = nil
    return out
  }
}
