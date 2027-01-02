import Foundation

struct BagLine: Equatable {
  let name: String
  let stock: Int32
}

struct BagCandidate: Equatable {
  let name: String
  let level, hp, maxHP, targetHP: Int32
  let species, status: UInt32
  let held: Bool
  let icon: Data
  var partner = false
}

struct BagNotice: Equatable {
  let mode: BagPrompt
  let item, quantity, stock, choice, cursor: Int
  let name, message: String
  let waiting, giving: Bool
  let members: [BagCandidate]
  var question: Bool { mode == BagTossConfirm || mode == BagSwapConfirm }
  var talking: Bool { mode == BagMessage || mode == BagTossResult }
}

struct BagPage: Equatable {
  let pocket, first, count, cursor: Int
  let rows: [BagLine]
  let detail: String
  let actions: [UInt8]
  let selected: Int
  let planting: Bool
  var notice: BagNotice?
  var entry = BagPublished
  var ready = true
  var trainerBattle = false
  var blending = false
  var pyramid = PyramidNone
  var moving = false
  var singlePocket: Bool { planting || blending || pyramid != PyramidNone }
  var canMove: Bool {
    pyramid != PyramidNone && pyramid != PyramidGive && list && !moving && cursor < count - 1
  }
  var list: Bool { actions.isEmpty && notice == nil }
  func blocked(_ index: Int) -> Bool {
    trainerBattle && pocket == 1 && actions.indices.contains(index) && actions[index] == 5
  }
}

final class BagMenu {
  enum Request {
    case move
    case pocket(Int)
    case row(Int)
    case action(Int)
    case scroll(Int)
    case adjust(Int)
    case review
    case member(Int)
    case apply(Int)
    case answer(Int)
    case advance
    case back
  }
  private(set) var page: BagPage?
  private(set) var lift: Int32 = 0
  private var actions = [UInt8](repeating: 0, count: 6)
  private var buffer = [CChar](repeating: 0, count: 256)
  private var target: Request?
  private var remaining = 0, settled = 0, misses = 0
  private var release = false, neutral = false, held = false, changing = false
  private var window: Int?

  private func readNotice(_ state: BagMenuState) -> BagNotice? {
    func text<T>(_ bytes: T) -> String {
      withUnsafeBytes(of: bytes) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
    let old = page?.notice
    var members = old?.members ?? []
    if members.count != state.memberCount || old?.mode != state.prompt
      || old?.item != Int(state.item) || state.prompt == BagRestoreHP
    {
      members = []
      for i in 0..<state.memberCount {
        var data = BagMember()
        let icon: Data
        if let old, old.item == Int(state.item), old.members.indices.contains(Int(i)) {
          let previous = old.members[Int(i)]
          if old.mode == BagRestoreHP && state.prompt == BagRestoreHP && i != state.memberCursor {
            members.append(previous)
            continue
          }
          guard bagMemberRead(i, &data, nil) else { return nil }
          icon = previous.icon
        } else {
          var pixels = [UInt32](repeating: 0, count: 1024)
          guard bagMemberRead(i, &data, &pixels) else { return nil }
          icon = pixels.withUnsafeBytes { Data($0) }
        }
        members.append(
          BagCandidate(
            name: text(data.name), level: data.level, hp: data.hp, maxHP: data.maxHP,
            targetHP: data.targetHP,
            species: data.species, status: data.status, held: data.held, icon: icon, partner: data.partner))
      }
    }
    return BagNotice(
      mode: state.prompt, item: Int(state.item), quantity: Int(state.quantity),
      stock: Int(state.selectedQuantity), choice: Int(state.choice),
      cursor: Int(state.memberCursor),
      name: text(state.itemName), message: text(state.message), waiting: state.waiting,
      giving: state.giving, members: members)
  }

  func sample() {
    var state = BagMenuState()
    guard bagMenuRead(&state, &actions) else {
      reset()
      return
    }
    if let page, page.pyramid != state.pyramid { reset() }
    neutral = state.neutral
    if state.departing {
      cancel()
      changing = true
      page?.ready = false
      return
    }
    if state.changing {
      if page?.notice != nil { cancel() }
      changing = true
      page?.ready = false
      // The new inventory list is populated two VBlanks before the printed
      // quantities are uploaded. Hold the old page through that interval.
      settled = 2
      window = nil
      return
    }
    if state.prompt != BagNormal {
      guard let notice = readNotice(state) else {
        reset()
        return
      }
      let old = page?.notice
      if old?.mode != notice.mode || old?.item != notice.item || old?.waiting != notice.waiting
        || old?.giving != notice.giving || !state.ready
      {
        cancel()
      }
      // An item can disappear while its message is printing. Never reuse
      // the pre-use list (even if just one quantity changed on that page).
      window = nil
      changing = false
      misses = 0
      settled = 0
      page = BagPage(
        pocket: Int(state.pocket), first: 0, count: 0, cursor: 0, rows: [], detail: "",
        actions: [], selected: -1, planting: false, notice: notice, ready: state.ready,
        pyramid: state.pyramid)
      return
    }
    if page?.notice != nil { cancel() }
    // Rebuild from live slots through setup. Never reuse provisional
    // labels or quantities when the cartridge publishes its real list.
    let rebuild = state.entry != BagPublished || (page?.entry ?? BagPublished) != BagPublished
    if rebuild {
      cancel()
      window = nil
      settled = 0
    }
    // Scrolling through a long pocket also reuses the old quantity tiles.
    // Let the DMA complete before associating the new names with counts.
    if let window, window != state.first {
      changing = true
      page?.ready = false
      settled = 2
    }
    window = Int(state.first)
    if settled > 0 {
      settled -= 1
      return
    }
    let pocket = Int(state.pocket)
    let cursor = Int(state.cursor)
    let first = Int(state.first)
    changing = page?.pocket != pocket
    let options = Array(actions.prefix(Int(state.actionCount)))
    // Moving stacks changes both labels and counts without changing list size.
    let reuse = !rebuild && page?.moving == state.moving
    if reuse, let page, page.pocket == pocket, page.first == first, page.cursor == cursor,
      page.count == Int(state.count), page.actions == options,
      page.selected == Int(state.actionCursor), page.trainerBattle == state.trainerBattle,
      page.blending == state.blending
    {
      self.page?.ready = state.ready
      return
    }
    if page?.actions != options { cancel() }
    var rows: [BagLine] = []
    if reuse, let old = page, old.pocket == pocket, old.first == first,
      old.count == Int(state.count),
      old.rows.count == Int(state.visible)
    {
      rows = old.rows
    } else {
      for index in 0..<state.visible {
        var qty: Int32 = 0
        guard bagEntryRead(state.first + index, &buffer, &qty) else {
          page?.ready = false
          misses += 1
          if misses > 3 { reset() }
          return
        }
        rows.append(BagLine(name: String(cString: buffer), stock: qty))
      }
    }
    misses = 0
    guard bagDescriptionRead(&buffer) else {
      reset()
      return
    }
    page = BagPage(
      pocket: pocket, first: first, count: Int(state.count), cursor: cursor, rows: rows,
      detail: String(cString: buffer), actions: options, selected: Int(state.actionCursor),
      planting: bagPlanting(), entry: state.entry, ready: state.ready,
      trainerBattle: state.trainerBattle,
      blending: state.blending, pyramid: state.pyramid, moving: state.moving)
    changing = false
  }

  func reset() {
    lift = 0
    cancel()
    page = nil
    neutral = false
    release = false
    window = nil
    misses = 0
    settled = 0
    changing = false
  }

  private func cancel() {
    target = nil
    if held { release = true }
    held = false
  }

  func press(_ down: Bool) {
    guard down else {
      if held { release = true }
      held = false
      return
    }
    guard let page, page.ready, let notice = page.notice, notice.talking else { return }
    held = !notice.waiting
    select(.advance)
  }

  func select(_ request: Request) {
    // A newly restored list can accept a destination while fading in.
    // Never queue an action on a departing page or a suspended prompt.
    guard let page, page.entry == BagPublished, !changing, page.list || page.ready else { return }
    let notice = page.notice
    var request = request
    if case .row(let index) = request, page.list, !page.moving, !page.blending,
      index == page.count - 1
    {
      request = .back
    }
    if case .action(let index) = request, !page.blending, page.actions.indices.contains(index),
      page.actions[index] == 4
    {
      request = .back
    }
    switch request {
    case .row(let index), .scroll(let index):
      guard page.list, (0..<page.count).contains(index) else { return }
    case .move: guard page.canMove && page.ready else { return }
    case .pocket(let index):
      guard page.list, !page.singlePocket, (0..<5).contains(index) else { return }
    case .action(let index):
      guard page.actions.indices.contains(index), page.actions[index] != 14, !page.blocked(index)
      else { return }
    case .adjust(let step):
      guard notice?.mode == BagTossAmount, [-10, -1, 1, 10].contains(step) else { return }
    case .review: guard notice?.mode == BagTossAmount else { return }
    case .answer(let index):
      guard notice?.question == true, (0...1).contains(index) else { return }
    case .member(let index):
      guard let notice, notice.mode == BagTarget, notice.members.indices.contains(index) else {
        return
      }
    case .apply(let index):
      guard let notice, notice.mode == BagTarget, notice.members.indices.contains(index),
        notice.cursor == index, target == nil, !release
      else { return }
    case .advance: guard notice?.talking == true else { return }
    case .back:
      if let notice, !notice.question && notice.mode != BagTarget && notice.mode != BagTossAmount {
        return
      }
    }
    target = request
    remaining = 90
  }

  // Bag actions occupy a 2-column grid with intentional holes. Never
  // synthesize A on a different action, even when a turn was ignored.
  private func direction(_ page: BagPage, goal: Int) -> Int32? {
    // Battle Use / Cancel and other short menus are vertical.
    if page.actions.count == 2 { return goal < page.selected ? 64 : 128 }
    var seen = Set([page.selected])
    var queue: [(Int, Int32)] = [(page.selected, 0)]
    while !queue.isEmpty {
      let (row, first) = queue.removeFirst()
      if row == goal { return first }
      let neighbors: [(Int, Int32)] = [
        (row - 2, 64), (row + 2, 128),
        (row ^ 1, row.isMultiple(of: 2) ? 16 : 32),
      ]
      for (next, key) in neighbors
      where page.actions.indices.contains(next) && page.actions[next] != 14
        && seen.insert(next).inserted
      {
        queue.append((next, first == 0 ? key : first))
      }
    }
    return nil
  }

  func input(_ pad: Pad) -> Pad {
    guard pad.keys == 0 && pad.taps == 0 && pad.digital == 0 else {
      cancel()
      release = true
      return pad
    }
    if release {
      release = false
      return pad
    }
    guard let page, let target else { return pad }
    guard remaining > 0 else {
      cancel()
      return pad
    }
    remaining -= 1
    guard page.ready else { return pad }
    var next = pad
    if held && page.notice?.mode == BagMessage {
      next.taps = 1
      return next
    }
    // A single neutral display tick doesn't guarantee the game has polled
    // key-up. In particular, never send A on an unacknowledged Yes/No turn.
    guard neutral else { return pad }
    release = true
    switch target {
    case .move:
      if page.canMove { next.taps = 4 }
      cancel()
    case .back:
      next.taps = 2
      cancel()
    case .adjust(let step):
      next.taps = step == -10 ? 32 : step == 10 ? 16 : step == 1 ? 64 : 128
      cancel()
    case .review, .advance:
      next.taps = 1
      cancel()
    case .member(let desired):
      guard let notice = page.notice, notice.mode == BagTarget else {
        cancel()
        return pad
      }
      if notice.cursor == desired {
        cancel()
      } else {
        next.taps = desired < notice.cursor ? 64 : 128
      }
    case .apply(let desired):
      if page.notice?.mode == BagTarget && page.notice?.cursor == desired { next.taps = 1 }
      cancel()
    case .answer(let desired):
      guard let notice = page.notice, notice.question else {
        cancel()
        return pad
      }
      if notice.choice == desired {
        next.taps = 1
        cancel()
      } else {
        next.taps = desired < notice.choice ? 64 : 128
      }
    case .pocket(let desired):
      let distance = (desired + 5 - page.pocket) % 5
      if distance == 0 { cancel() } else { next.taps = distance <= 2 ? 16 : 32 }
    case .row(let desired), .scroll(let desired):
      if desired == page.cursor {
        if case .row = target { next.taps = 1 }
        cancel()
      } else {
        next.taps = desired < page.cursor ? 64 : 128
      }
    case .action(let desired):
      if page.blocked(desired) {
        cancel()
        return pad
      }
      if page.selected == desired {
        next.taps = 1
        cancel()
      } else if let key = direction(page, goal: desired) {
        next.taps = key
      } else {
        cancel()
      }
    }
    return next
  }
}
