import Foundation

private func careText<T>(_ value: T) -> String {
  withUnsafeBytes(of: value) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

// Deposits use the Party panel's Store and Summary actions. The normal
// dialogue controller owns the fee and every final yes/no decision.
final class DayCare {
  struct Guest: Equatable {
    let name: String
    let level, steps: Int
    init(_ g: DayCareGuest) {
      name = careText(g.name) + (g.gender == 2 ? " ♀" : g.gender == 1 ? " ♂" : "")
      level = Int(g.level)
      steps = Int(g.steps)
    }
  }
  struct Page: Equatable {
    let question: String
    let guests: [Guest]
    let cursor: Int
  }
  private(set) var page: Page?
  private var target: Int?
  private(set) var ready = false, release = false
  private var frames = 0

  func sample() {
    var state = DayCareState()
    guard dayCareRead(&state) else {
      reset()
      return
    }
    let guests = [Guest(state.first), Guest(state.second)]
    if page?.guests != guests { target = nil }
    page = Page(question: careText(state.prompt), guests: guests, cursor: Int(state.cursor))
    ready = state.ready
  }
  func reset() {
    page = nil
    target = nil
    ready = false
    release = false
  }
  func select(_ index: Int) {
    guard page != nil, (0...2).contains(index) else { return }
    frames = 32
    target = index
  }
  func input(_ pad: Pad) -> Pad {
    guard let page, let target else { return pad }
    guard pad.keys == 0, pad.taps == 0, pad.digital == 0, frames > 0 else {
      self.target = nil
      return pad
    }
    frames -= 1
    if release || !ready {
      release = false
      return pad
    }
    var next = pad
    if target == 2 || target == page.cursor {
      next.taps = target == 2 ? 2 : 1
      self.target = nil
    } else {
      next.taps = target < page.cursor ? 64 : 128
      release = true
    }
    return next
  }
}
