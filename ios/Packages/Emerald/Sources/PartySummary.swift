import Foundation

final class PartySummary {
  struct ViewState: Equatable {
    let tab, slot, cursor, origin, count: Int
    let battle: Bool
    var detail: Bool { cursor >= 0 }
    var swapping: Bool { origin >= 0 }
  }
  enum Request {
    case tab(Int)
    case member(Int)
    case inspect(Int)
    case startSwap
    case place(Int)
    case back
  }
  private(set) var page: ViewState?
  private(set) var profile = PartyProfile()
  private(set) var moves = [PartyMove]()
  private var target: Request?
  private(set) var ready = false, neutral = false
  private var duration = 0

  func sample() {
    var state = PartySummaryState()
    guard partySummaryRead(&state) else {
      reset()
      return
    }
    ready = state.ready && !state.changing
    guard !state.changing else { return }
    let next = ViewState(
      tab: Int(state.tab), slot: Int(state.row), cursor: Int(state.cursor),
      origin: Int(state.origin),
      count: Int(state.count), battle: state.battle)
    guard next != page else { return }
    if page?.slot != next.slot || page?.swapping == true && !next.swapping {
      guard partySummaryProfile(&profile) else {
        reset()
        return
      }
      moves.removeAll(keepingCapacity: true)
      for i: Int32 in 0..<4 {
        var item = PartyMove()
        guard partySummaryMove(i, &item) else {
          reset()
          return
        }
        if item.id == 0 { break }
        moves.append(item)
      }
      guard !moves.isEmpty else {
        reset()
        return
      }
    }
    page = next
  }

  private func cancel() {
    target = nil
    neutral = false
  }
  func reset() {
    cancel()
    ready = false
    page = nil
  }

  func select(_ request: Request) {
    guard let page else { return }
    switch request {
    case .tab(let tab): guard (0...3).contains(tab) else { return }
    case .member(let slot): guard (0..<page.count).contains(slot) else { return }
    case .inspect(let row):
      guard page.tab >= 2, !page.swapping, moves.indices.contains(row) else { return }
    case .startSwap:
      guard !page.battle, page.detail, !page.swapping, moves.indices.contains(page.cursor) else {
        return
      }
    case .place(let row):
      guard !page.battle, page.swapping, moves.indices.contains(row) else { return }
    case .back: break
    }
    target = request
    duration = 90
  }

  // A tab change backs out of a move inspection first. Only an explicit
  // destination tap during Switch can confirm a reordered move.
  func input(_ pad: Pad) -> Pad {
    guard let target, let page else { return pad }
    guard pad.keys == 0, pad.digital == 0, pad.taps == 0, duration > 0 else {
      cancel()
      return pad
    }
    duration -= 1
    if neutral || !ready {
      neutral = false
      return pad
    }
    var next = pad
    neutral = true
    switch target {
    case .tab(let tab):
      if page.detail {
        next.taps = 2
      } else if tab == page.tab {
        cancel()
      } else {
        next.taps = tab > page.tab ? 16 : 32
      }
    case .member(let i):
      if page.detail {
        next.taps = 2
      } else if i == page.slot {
        cancel()
      } else {
        next.taps = i > page.slot ? 128 : 64
      }
    case .inspect(let i):
      if page.swapping || page.tab < 2 {
        cancel()
      } else if !page.detail {
        next.taps = 1
      } else if i == page.cursor {
        cancel()
      } else {
        next.taps = i > page.cursor ? 128 : 64
      }
    case .place(let i):
      if !page.swapping {
        cancel()
      } else if i == page.cursor {
        next.taps = 1
        cancel()
      } else {
        next.taps = i > page.cursor ? 128 : 64
      }
    case .startSwap:
      if !page.swapping && page.detail && !page.battle { next.taps = 1 }
      cancel()
    case .back:
      next.taps = 2
      cancel()
    }
    return next
  }
}
