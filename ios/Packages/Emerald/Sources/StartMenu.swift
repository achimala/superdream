import Foundation

struct StartMenuPage: Equatable {
  let rows: [UInt8]
  let trainer: String
  let cursor: Int
  let departing: Bool
  let detail: Int

  var caption: String? {
    if rows.first == 8 {
      return cartridgeText(emeraldAddress(0x085e_e6ff), until: 0xfe).capitalized + "  ×  \(detail)"
    }
    guard detail > 0 else { return nil }
    return detail == 8 ? "Pyramid  /  Summit" : "Pyramid  /  Floor \(detail)"
  }
}

// The ROM builds the available actions and controls the cursor. Issue one
// compass pulse at a time, rechecking before every step and before pressing A.
final class StartMenu {
  private(set) var page: StartMenuPage?
  private var target: Int?
  private var release = false
  private var frames = 0
  private var actions = [UInt8](repeating: 0, count: 8)
  private var name = [CChar](repeating: 0, count: 32)

  func sample() {
    var state = StartMenuState()
    guard startMenuRead(&state, &actions, &name) else {
      reset()
      return
    }
    let rows = Array(actions.prefix(Int(state.count)))
    if rows != page?.rows || state.departing { cancel() }
    page = StartMenuPage(
      rows: rows, trainer: String(cString: name), cursor: Int(state.cursor),
      departing: state.departing, detail: Int(state.detail))
  }

  func select(row: Int) {
    guard let page, !page.departing, row == -1 || page.rows.indices.contains(row) else { return }
    target = row >= 0 && page.rows[row] == 7 ? -1 : row
    frames = 32
  }

  func reset() {
    cancel()
    page = nil
  }

  private func cancel() {
    target = nil
    release = false
  }

  func input(_ pad: Pad) -> Pad {
    guard let target, let page else { return pad }
    guard pad.keys == 0, pad.taps == 0, pad.digital == 0, frames > 0, !page.departing else {
      cancel()
      return pad
    }
    frames -= 1
    if release {
      release = false
      return pad
    }
    var next = pad
    if target == -1 {
      next.taps = 2
      cancel()
    } else if target == page.cursor {
      next.taps = 1
      cancel()
    } else {
      next.taps = target > page.cursor ? 128 : 64
      release = true
    }
    return next
  }
}
