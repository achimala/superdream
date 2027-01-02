import Foundation

private func storageText<T>(_ value: T) -> String {
  withUnsafeBytes(of: value) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

struct WaldaPaper: Equatable {
  let ground, ink: UInt16
  let icon, pattern: Int

  init?(_ design: WaldaDesign) {
    guard design.visible else { return nil }
    ground = design.ground
    ink = design.ink
    icon = Int(design.icon)
    pattern = Int(design.pattern)
  }
}

struct StorageMember: Equatable {
  let species, marks: Int
  let name: String
  var holdingItem = false
}

struct StoragePage: Equatable {
  let mode: StorageMode
  let cursor: Int
  var ready: Bool
  let prompt: String
  let labels: [String]
  let box, option, area, slot, wallpaper, filled: Int
  let boxName: String
  let selected: StorageMember
  let level: Int
  let heldItem, carriedItem: String
  let carrying, quick: Bool
  let cells: [StorageMember]
  let flight: StorageFlight
  let iconScale: Float
  let checkingHM: Bool
  let hmMoves: String
  var design: WaldaPaper?
  var rowIDs: [Int] = []

  // A rectangle includes empty positions. Keep the clipboard separate
  // from the box so occupied destinations remain visible until PLACE.
  var group: [Int: StorageMember] = [:]
  var selecting: Bool { !group.isEmpty && !carrying }
  func carried(at i: Int) -> StorageMember? {
    guard carrying else { return nil }
    if group.isEmpty { return area <= 1 && slot == i ? selected : nil }
    guard let member = group[i], member.species != 0 else { return nil }
    return member
  }
  var groupStatus: String? {
    guard !group.isEmpty else { return nil }
    let count = group.values.filter { $0.species != 0 }.count
    return (carrying ? "HOLDING" : "SELECTING") + "   ·   " + String(count)
  }

  var party: Bool { area == 1 }
  var refused: Bool { option == StorageRefusedOption }
  var mailbox: Bool { option == StorageMailboxOption || refused }
  var mailResult: Bool { mailbox && mode == StorageAlert }
  func cancelsMail(_ intent: StorageMenu.Request) -> Bool {
    guard mailbox else { return false }
    if intent == .back { return true }
    return (mode == StorageInbox || mode == StorageActions || mode == StorageRecipient
      || mode == StorageErase) && intent == .row(labels.count - 1)
  }
  func cancels(_ intent: StorageMenu.Request) -> Bool {
    if cancelsMail(intent) { return true }
    guard case .row(let i) = intent, labels.indices.contains(i) else { return false }
    if mode == StorageTags { return i == 5 }
    if mailbox { return false }
    // Match the ordinary command labels rather than every final row:
    // YES/NO prompts and pickers keep their own paths.
    let title = labels[i].trimmingCharacters(in: .whitespacesAndNewlines)
      .uppercased().trimmingCharacters(in: CharacterSet(charactersIn: "!."))
    return ["CANCEL", "CLOSE", "SEE YA", "EXIT", "QUIT", "BACK"].contains(title)
  }
  func isEgg(_ index: Int) -> Bool {
    mode == StorageRecipient && rowIDs.indices.contains(index) && rowIDs[index] == StorageRecipientEgg
  }
  var destructive: Bool { mode == StorageRelease || mode == StorageErase }
  var flightDetail: String {
    if !hmMoves.isEmpty {
      if flight == StorageLeaving { return "HM CHECK   ·   " + hmMoves }
      if flight == StorageReturned { return "Only \(selected.name) knows \(hmMoves)." }
    }
    if carrying { return "HOLDING" }
    return (party ? "PARTY" : boxName) + String(format: "   ·   %02d", slot + 1)
  }
  var heading: String {
    if flight != StorageStill { return selected.name }
    switch mode {
    case StorageTerminal: return "PC"
    case StoragePersonal: return "TRAINER PC"
    case StorageItems: return cartridgeText(emeraldAddress(0x085e_ab41))
    case StorageInbox, StorageRecipient: return boxName
    case StorageLetter: return "From   " + selected.name
    case StoragePicker: return boxName
    case StorageActions, StorageRelease, StorageErase, StorageTags, StorageAlert, StorageConfirm:
      return selected.name.isEmpty ? boxName : selected.name
    default:
      return cartridgeText(0x0820_7a84, until: 0xfe).uppercased().replacingOccurrences(
        of: "É", with: "é")
    }
  }
}

final class StorageMenu {
  enum Request: Equatable {
    case row(Int)
    case back
    case slot(Int)
    case drag(start: Int, end: Int, released: Bool)
    case boxMenu
    case changeBox(Int)
    case team, quick
    case confirm(StoragePage)
  }
  private(set) var page: StoragePage?
  private(set) var reward: WaldaPaper?
  private(set) var icons = [Int: Data]()
  private var moves = [StorageAction](repeating: StorageAction(), count: Int(StorageRows))
  private var slots = [StorageCell](repeating: StorageCell(), count: 30)
  private var request: Request?
  private var budget = 0
  private var cornerReady = false, dragStarted = false
  var navigatingMail: Bool { page?.mailbox == true && request != nil }

  func reset() {
    page = nil
    reward = nil
    request = nil
    icons.removeAll(keepingCapacity: true)
  }

  private func remember(_ species: Int, slot: Int) {
    guard species > 0, icons[species] == nil else { return }
    var pixels = [UInt32](repeating: 0, count: 1024)
    if storageIcon(Int32(slot), Int32(species), &pixels) {
      icons[species] = pixels.withUnsafeBytes { Data($0) }
    }
  }

  func releasePortrait() -> Data? {
    guard let page, page.flight != StorageStill else { return nil }
    var pixels = [UInt32](repeating: 0, count: 4096)
    guard storageReleasePortrait(Int32(page.selected.species), &pixels) else { return nil }
    return pixels.withUnsafeBytes { Data($0) }
  }

  func sample() {
    cornerReady = false
    var s = StorageState()
    guard storageRead(&s, &moves) else {
      reset()
      // The father shows the same box design outside the PC, during dialogue.
      var design = WaldaDesign()
      if waldaReward(&design) { reward = WaldaPaper(design) }
      return
    }
    reward = nil
    if s.mode == StorageBusy && s.flight == StorageStill {
      // Keep the previous board only during known animations. Retain a
      // pending touch across the cursor flight, never across an operation.
      if !s.navigating { request = nil }
      page?.ready = false
      return
    }
    var labels = moves.prefix(Int(s.count)).map { storageText($0.label) }
    let rowIDs = s.mode == StorageInbox || s.mode == StorageRecipient
      ? moves.prefix(Int(s.count)).map { Int($0.id) } : []
    var cursor = Int(s.cursor)
    let boxName = storageText(s.boxName)
    let prompt = storageText(s.prompt)
    let member = StorageMember(
      species: Int(s.species), marks: Int(s.marks),
      name: storageText(s.nickname))
    if s.flight != StorageStill {
      // A checkpoint can open directly on the return, without a cached board.
      remember(member.species, slot: s.carrying ? -1 : Int(s.slot))
    }
    var cells = [StorageMember]()
    var group = [Int: StorageMember]()
    switch s.mode {
    case StorageBrowse:
      if let page, page.mode == StorageBrowse, page.ready, page.area == s.area,
        page.box == s.box, page.slot == s.slot, page.carrying == s.carrying, page.group.isEmpty,
        s.groupWidth == 0
      {
        cells = page.cells
      } else {
        guard storageGrid(&slots) else {
          reset()
          return
        }
        cells = slots.prefix(s.area == 1 ? 6 : 30).enumerated().map { i, cell in
          let species = Int(cell.species)
          remember(species, slot: i)
          return StorageMember(
            species: species, marks: Int(cell.marks),
            name: storageText(cell.nickname), holdingItem: cell.holdingItem)
        }
        for y in 0..<Int(s.groupHeight) {
          for x in 0..<Int(s.groupWidth) {
            let i = Int(s.groupStart) + 6 * y + x
            let cell = slots[i]
            group[i] =
              s.carrying
              ? StorageMember(
                species: Int(cell.movingSpecies), marks: Int(cell.movingMarks),
                name: storageText(cell.movingName))
              : cells[i]
          }
        }
        if s.carrying && group.isEmpty { remember(member.species, slot: -1) }
      }
    case StorageTags:
      let symbols = ["●   CIRCLE", "■   SQUARE", "▲   TRIANGLE", "♥   HEART"]
      labels =
        symbols.enumerated().map { i, mark in
          mark + (member.marks & (1 << i) != 0 ? "   ✓" : "")
        } + ["OK", "CANCEL"]
    case StoragePicker:
      cursor = 1
      labels = ["‹   PREVIOUS BOX", "\(boxName)     \(s.filled)/30", "NEXT BOX   ›"]
    case StorageAlert:
      labels = ["OK"]
    default: break
    }
    let newPage = s.mode != page?.mode || labels != page?.labels || page?.option != Int(s.option)
      || rowIDs != page?.rowIDs
      || (s.option == StorageMailboxOption && (Int(s.slot) != page?.slot || member != page?.selected
        || Int(s.wallpaper) != page?.wallpaper))
      || (s.mode == StorageAlert && prompt != page?.prompt)
    if newPage {
      request = nil
    }
    // The first frame after a popup, cursor flight or box change can
    // still own a pending window DMA transfer. Observe the destination
    // on a neutral step before sending the next edge.
    let moved =
      s.mode == StorageBrowse
      && (page?.area != Int(s.area) || page?.slot != Int(s.slot) || page?.box != Int(s.box))
    cornerReady = !moved && !group.isEmpty && !s.carrying
    page = StoragePage(
      mode: s.mode, cursor: cursor, ready: s.ready && !newPage && !moved,
      prompt: prompt, labels: labels, box: Int(s.box), option: Int(s.option),
      area: Int(s.area), slot: Int(s.slot), wallpaper: Int(s.wallpaper), filled: Int(s.filled),
      boxName: boxName, selected: member, level: Int(s.level),
      heldItem: storageText(s.heldItem), carriedItem: storageText(s.carriedItem),
      carrying: s.carrying,
      quick: s.quick, cells: cells, flight: s.flight, iconScale: s.iconScale,
      checkingHM: s.checkingHM, hmMoves: storageText(s.hmMoves),
      design: WaldaPaper(s.design), rowIDs: rowIDs, group: group)
  }

  func cancelDrag() {
    if case .drag = request { request = nil }
  }

  func beginDrag(at start: Int) {
    guard let p = page, p.ready, p.option == 2, p.quick, !p.party, !p.carrying,
      p.cells.indices.contains(start), p.cells[start].species != 0
    else { return }
    dragStarted = false
    request = .drag(start: start, end: start, released: false)
    budget = 180
  }

  func select(_ intent: Request) {
    guard let p = page else { return }
    if case .drag(let start, let end, _) = intent {
      guard p.option == 2, p.quick, !p.party, !p.carrying,
        p.cells.indices.contains(start), p.cells.indices.contains(end),
        p.cells[start].species != 0
      else { return }
      if case .drag(start, _, false) = request {
        request = intent
        budget = 180
      }
      return
    }
    // CANCEL and cancel-like rows are B, even at the end of a scrolled
    // list. A back tap can interrupt the neutral frame between queued
    // cursor edges.
    let intent: Request = p.cancels(intent) ? .back : intent
    guard p.ready || (intent == .back && navigatingMail) else { return }
    switch intent {
    case .drag: return
    case .row(let i):
      guard p.labels.indices.contains(i), p.mode != StorageNotice || i == p.cursor,
        !p.isEgg(i), !p.destructive || i != 0
      else { return }
    case .slot(let i):
      guard p.cells.indices.contains(i) else { return }
    case .boxMenu, .changeBox:
      if intent == .boxMenu && !p.group.isEmpty { return }
      guard p.mode == StorageBrowse, !p.party else { return }
    case .team:
      guard p.mode == StorageBrowse, p.group.isEmpty, p.option == 2 || p.option == 3 else { return }
    case .quick:
      guard p.mode == StorageBrowse, p.group.isEmpty else { return }
    case .confirm(let original):
      // A normal tap on YES can never enqueue Release or Erase. The hold
      // gesture supplies the identity shown when the finger went down.
      guard p.destructive, p.selected.species > 0, p == original else { return }
    case .back: break
    }
    request = intent
    budget = 128
  }

  private func finish(_ pulse: Int32) -> Int32 {
    request = nil
    return pulse
  }

  private func direction(from slot: Int, to target: Int) -> Int32 {
    if slot / 6 != target / 6 { return slot < target ? 128 : 64 }
    return slot < target ? 16 : 32
  }

  private func go(_ p: StoragePage, to i: Int) -> Int32 {
    if p.area == 2 || p.area == 3 { return 128 }
    if i == p.slot {
      if !p.carrying && p.cells[i].species == 0 { return finish(0) }
      return finish(1)
    }
    if p.party {
      return (i - p.slot + 7) % 7 < 4 ? 128 : 64
    }
    if !p.group.isEmpty {
      let delta = i - p.slot
      let dx = i % 6 - p.slot % 6
      guard
        p.group.keys.allSatisfy({
          (0..<30).contains($0 + delta)
            && (0..<6).contains($0 % 6 + dx)
        })
      else { return finish(0) }
      return direction(from: p.slot, to: i)
    }
    if p.slot / 6 != i / 6 { return p.slot < i ? 128 : 64 }
    return (i % 6 - p.slot % 6 + 6) % 6 <= 3 ? 16 : 32
  }

  // All touch actions resolve against a live cursor on the emulation clock.
  // A manual edge, page change or timeout cancels unfinished navigation.
  func buttons(_ manual: Int32) -> Int32 {
    guard manual == 0, budget > 0, let p = page, let intent = request else {
      request = nil
      return manual
    }
    budget -= 1
    if case .drag(let start, let end, let released) = intent {
      guard !p.carrying, p.quick, p.option == 2, p.cells.indices.contains(start)
      else { return finish(0) }
      if p.selecting {
        if p.slot == end {
          if released { return finish(0) }
          budget = 180
          return 1
        }
        // A stays down across every animation. Issue a direction only
        // once the ROM has settled at the previous corner.
        if !cornerReady { return 1 }
        return 1 | direction(from: p.slot, to: end)
      }
      if dragStarted { return 1 }
      guard p.ready else { return 0 }
      if p.area != 0 || p.slot != start { return go(p, to: start) }
      dragStarted = true
      return 1
    }
    guard p.ready else { return 0 }
    switch intent {
    case .drag: return finish(0)
    case .back: return finish(2)
    case .row(let i):
      if p.mode == StoragePicker { return finish(i == 0 ? 32 : i == 2 ? 16 : 1) }
      if p.cursor == i { return finish(1) }
      return p.cursor < i ? 128 : 64
    case .confirm(let original):
      guard p.destructive, p.mode == original.mode, p.selected == original.selected,
        p.slot == original.slot, p.box == original.box, p.area == original.area,
        p.wallpaper == original.wallpaper, p.prompt == original.prompt
      else { return finish(0) }
      return p.cursor == 0 ? finish(1) : 64
    case .slot(let i):
      guard p.cells.indices.contains(i) else { return finish(0) }
      return go(p, to: i)
    case .boxMenu: return p.area == 2 ? finish(1) : 8
    case .changeBox(let direction):
      if !p.group.isEmpty {
        // Groups cannot visit the title. Emerald scrolls at the box edge.
        let edge = direction < 0 ? 0 : 5
        let key: Int32 = direction < 0 ? 32 : 16
        return p.group.keys.contains { $0 % 6 == edge } ? finish(key) : key
      }
      return p.area == 2 ? finish(direction < 0 ? 32 : 16) : 8
    case .team:
      if p.party { return finish(2) }
      if p.area == 2 { return 64 }
      if p.area == 3 { return p.slot == 0 ? finish(1) : 32 }
      return 8
    case .quick: return finish(4)
    }
  }

  #if canImport(UIKit) || DIALOGUE_REPLAY
    func input(_ pad: Pad) -> Pad {
      let manual = pad.taps | pad.keys | pad.digital
      let pulse = buttons(manual)
      var result = pad
      if manual == 0 { result.taps = pulse }
      return result
    }
  #endif
}
