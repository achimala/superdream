"""Run the actual Cancel/Back touch paths and Start cursor with synthetic input."""
from pathlib import Path
import subprocess
import unittest

SOURCE = Path(__file__).resolve().parents[1] / "Packages/Emerald/Sources"


@unittest.skipUnless(SOURCE.exists(), "Emerald is absent from this edition")
class MenuTap(unittest.TestCase):
    def run_swift(self, program):
        subprocess.run(["swift", "-"], input=program, text=True, check=True)

    def test_start_menu_exit_direct_b(self):
        menu = (SOURCE / "StartMenu.swift").read_text()
        header = menu[:menu.index("  var caption:")] + "}\n"
        body = menu[menu.index("final class StartMenu"):]
        body = body[:body.index("  func sample()")] + body[body.index("  func select(row:"):]
        program = header + body + r"""
struct Pad { var keys: Int32 = 0, taps: Int32 = 0, digital: Int32 = 0 }
extension StartMenu {
  func sample(cursor: Int, departing: Bool, rows: [UInt8] = [2, 4, 6]) {
    page = StartMenuPage(rows: rows, trainer: "", cursor: cursor, departing: departing, detail: 0)
  }
}
let start = StartMenu()
start.sample(cursor: 2, departing: false)
start.select(row: start.page!.cursor)
precondition(start.input(Pad()).taps == 1)
precondition(start.input(Pad()).taps == 0)
start.select(row: 2)
precondition(start.input(Pad(taps: 2)).taps == 2)
precondition(start.input(Pad()).taps == 0)
// Exit row ID 7 sends one clean B from first, middle and last positions.
let exitCases: [(Int, [UInt8], Int)] = [(0, [7, 2, 4], 0), (1, [2, 7, 4], 1), (2, [2, 4, 7], 2)]
for (cursor, rows, exitRow) in exitCases {
  start.sample(cursor: cursor, departing: false, rows: rows)
  start.select(row: exitRow)
  precondition(start.input(Pad()).taps == 2)
  precondition(start.input(Pad()).taps == 0)
  start.sample(cursor: cursor, departing: false, rows: rows)
  start.select(row: -1)
  precondition(start.input(Pad()).taps == 2)
  precondition(start.input(Pad()).taps == 0)
}
// Ordinary actions still walk the cursor with a direction, never B.
start.sample(cursor: 1, departing: false, rows: [2, 4, 7])
start.select(row: 0)
precondition(start.input(Pad()).taps == 64)
precondition(start.input(Pad()).taps == 0)
start.sample(cursor: 0, departing: true)
start.select(row: 0)
precondition(start.input(Pad()).taps == 0)
print("START_MENU_CANCEL_OK")
"""
        self.run_swift(program)

    def test_cancel_partner_actions(self):
        partner = (SOURCE / "PartnerSelect.swift").read_text()
        select = partner[partner.index("  func select(_ index: Int)"):partner.index("  func input(_ pad: Pad)")]
        input_ = partner[partner.index("  func input(_ pad: Pad)"):partner.index("\n}\n\n// Coordinates are local")]
        program = r"""
import Foundation
struct Pad { var keys: Int32 = 0, taps: Int32 = 0, digital: Int32 = 0 }
let PartnerRoster = 0, PartnerActions = 1, PartnerQuestion = 2, PartnerPrinting = 3
let PartnerRefusal = 4, PartnerArriving = 5, PartnerRedraw = 6, PartnerLeaving = 7, PartnerConfirmed = 8
struct Action: Equatable { let id: Int; let title: String }
struct Page {
  var phase: Int
  var members: [Int]
  var slot: Int, cursor: Int, limit: Int
  var actions: [Action]
  var departing = false
}
final class PartnerSelect {
  private(set) var page: Page?
  private var target: Int?
  private var remaining = 0
  private var ready = true
  private var suspended = false
""" + select + input_ + r"""
}
func firstNonZero(_ input: (Pad) -> Pad) -> [Int32] {
  var out: [Int32] = []
  for _ in 0..<20 {
    let r = input(Pad())
    let key = r.taps | r.keys | r.digital
    if key != 0 { out.append(key) }
  }
  return out
}
extension PartnerSelect {
  func show(_ p: Page) {
    page = p; target = nil; remaining = 64; ready = true; suspended = false
  }
  func setReady(_ v: Bool) { ready = v }
}
func page(_ cursor: Int, _ ids: [Int]) -> Page {
  Page(phase: PartnerActions, members: [1, 2], slot: 0, cursor: cursor, limit: 1,
       actions: ids.enumerated().map { Action(id: $0.element, title: "A\($0.offset)") })
}
let partner = PartnerSelect()
for cursor in [0, 1, 2] {
  partner.show(page(cursor, [12, 13, 2]))
  partner.select(2)
  precondition(firstNonZero(partner.input) == [2])
}
// The action ID, not just its row position, chooses the cancel path.
let cancelPositions: [(Int, [Int], Int)] = [
  (0, [2, 12, 13], 0), (1, [12, 2, 13], 1), (2, [12, 13, 2], 2)
]
for (cursor, ids, cancelIndex) in cancelPositions {
  partner.show(page(cursor, ids))
  partner.select(cancelIndex)
  precondition(firstNonZero(partner.input) == [2])
}
// Ordinary action selection still walks to the cursor and taps A.
partner.show(page(1, [12, 13, 2]))
partner.select(0)
let ordinary = firstNonZero(partner.input)
precondition(ordinary.first == 64 && !ordinary.contains(2))
// Wait for the shell to be ready, then send exactly B.
partner.show(page(1, [12, 13, 2]))
partner.setReady(false)
partner.select(2)
let held = partner.input(Pad())
precondition(held.taps == 0 && held.keys == 0 && held.digital == 0)
partner.setReady(true)
precondition(firstNonZero(partner.input) == [2])
// A physical key interrupts the pending cancel without residue.
partner.show(page(0, [12, 13, 2]))
partner.select(2)
var manual = Pad(); manual.keys = 1
let interrupted = partner.input(manual)
precondition(interrupted.keys == 1 && interrupted.taps == 0)
precondition(firstNonZero(partner.input) == [])
print("PARTNER_CANCEL_OK")
"""
        self.run_swift(program)

    def test_cancel_party_actions_and_pocket_tail(self):
        menu = (SOURCE / "PartyMenu.swift").read_text()
        select = menu[menu.index("  func select(_ slot: Int)"):menu.index("  func pocket(_ index: Int)")]
        input_ = menu[menu.index("  func input(_ pad: Pad)"):menu.rfind("\n}")]
        program = r"""
import Foundation
struct Pad { var keys: Int32 = 0, taps: Int32 = 0, digital: Int32 = 0 }
struct PartyMember { let egg: Bool }
struct PartyPage {
  enum Mode: Int32 {
    case browse = 1
    case printing, waiting, question, changing, letter, arriving, choosingMove
    case targetingHP, donatingHP, receivingHP
  }
  struct Pocket { let index: Int, first: Int, count: Int; let names: [String] }
  var members: [PartyMember] = []
  var selected = 0
  var cursor = 0
  var actions: [UInt8] = []
  var switching = false, swapping = false, departing = false
  var mode: Mode = .browse
  var prompt = "", item = ""
  var labels: [String] = []
  var pocket: Pocket?
  var transferring: Bool { mode == .donatingHP || mode == .receivingHP }
  var recovery: Bool { mode == .targetingHP || transferring }
  var list: Bool { recovery || ((mode == .browse || mode == .arriving) && pocket == nil && actions.isEmpty) }
  var preview: Bool { false }
  func locked(_ index: Int) -> Bool { false }
}
final class PartyMenu {
  private enum Request {
    case select(Int), scroll(Int), pocket(Int), advance, back
  }
  private(set) var page: PartyPage?
  private var target: Request?
  private var remaining = 0
  private var ready = true
  private var release = false
  private var suspended = false
  private func cancel() { target = nil; release = false }
  private func request(_ intent: Request) {
    guard !suspended else { return }
    target = intent
    remaining = 96
  }
""" + select + input_ + r"""
}
func firstNonZero(_ input: (Pad) -> Pad) -> [Int32] {
  var out: [Int32] = []
  for _ in 0..<20 {
    let r = input(Pad())
    let key = r.taps | r.keys | r.digital
    if key != 0 { out.append(key) }
  }
  return out
}
extension PartyMenu {
  func show(_ p: PartyPage) {
    page = p; target = nil; remaining = 96; ready = true; release = false; suspended = false
  }
}
func page(mode: PartyPage.Mode = .browse, cursor: Int = 0, actions: [UInt8] = [],
          pocket: PartyPage.Pocket? = nil, selected: Int = 0) -> PartyPage {
  var p = PartyPage()
  p.members = (0..<6).map { _ in PartyMember(egg: false) }
  p.selected = selected; p.cursor = cursor; p.actions = actions; p.mode = mode; p.pocket = pocket
  return p
}
let party = PartyMenu()
// Browse actions 2 and 9 are CANCEL callbacks; the row index is not a skill.
let browseCases: [(Int, [UInt8], Int)] = [
  (0, [0, 2, 9, 4], 1), (1, [0, 2, 9, 4], 2), (2, [0, 2, 9, 4], 1),
  (3, [0, 2, 9, 4], 2), (0, [0, 9, 4], 1), (1, [0, 9, 4], 1)
]
for (cursor, actions, cancel) in browseCases {
  party.show(page(cursor: cursor, actions: actions))
  party.select(cancel)
  let pulses = firstNonZero(party.input)
  precondition(pulses.first == 2 && !pulses.contains(1))
}
// In choosingMove the same numeric slot is a skill index, not a cancel.
party.show(page(mode: .choosingMove, cursor: 1, actions: [0, 2, 9, 4]))
party.select(1)
let skill = firstNonZero(party.input)
precondition(skill.first == 1 && !skill.contains(2))
// Give pocket tail row is the last bag row, at first/middle/last scroll offsets.
for cursor in [0, 2, 4] {
  let pocket = PartyPage.Pocket(index: 0, first: 2, count: 5, names: ["Item 1", "Item 2", "Cancel"])
  party.show(page(cursor: cursor, pocket: pocket))
  party.select(4)
  precondition(firstNonZero(party.input) == [2])
}
let regular = PartyPage.Pocket(index: 0, first: 2, count: 5, names: ["Item 1", "Item 2", "Cancel"])
party.show(page(cursor: 3, pocket: regular))
party.select(3)
let item = firstNonZero(party.input)
precondition(item.first == 1 && !item.contains(2))
// A physical press cancels a queued back request.
party.show(page(cursor: 0, actions: [0, 2, 9, 4]))
party.select(1)
var manual = Pad(); manual.keys = 1
let interrupted = party.input(manual)
precondition(interrupted.keys == 1 && interrupted.taps == 0)
precondition(firstNonZero(party.input) == [])
print("PARTY_CANCEL_OK")
"""
        self.run_swift(program)

    def test_cancel_bag_tail_and_action_exceptions(self):
        menu = (SOURCE / "BagMenu.swift").read_text()
        request = menu[menu.index("  enum Request {"):menu.index("  private(set) var page")]
        select = menu[menu.index("  func select(_ request: Request)"):menu.index("  // Bag actions occupy")]
        direction = menu[menu.index("  private func direction("):menu.index("  func input(_ pad: Pad)")]
        input_ = menu[menu.index("  func input(_ pad: Pad)"):menu.rfind("\n}")]
        program = r"""
import Foundation
struct Pad { var keys: Int32 = 0, taps: Int32 = 0, digital: Int32 = 0 }
let BagPublished = 0, BagNormal = 0, BagMessage = 1, BagTossAmount = 2, BagTarget = 3
let PyramidNone = 0
struct BagNotice {
  var mode = BagNormal, item = 0, quantity = 0, stock = 0, choice = 0, cursor = 0
  var name = "", message = "", waiting = false, giving = false, members: [Int] = []
  var question: Bool { false }
  var talking: Bool { mode == BagMessage }
}
struct BagPage {
  var pocket = 0, first = 0, count = 0, cursor = 0
  var actions: [UInt8] = []
  var selected = 0
  var planting = false
  var notice: BagNotice?
  var entry = BagPublished
  var ready = true
  var trainerBattle = false
  var blending = false
  var pyramid = PyramidNone
  var moving = false
  var singlePocket: Bool { planting || blending || pyramid != PyramidNone }
  var canMove: Bool { pyramid != PyramidNone && pyramid != 6 && list && !moving && cursor < count - 1 }
  var list: Bool { actions.isEmpty && notice == nil }
  func blocked(_ index: Int) -> Bool { false }
}
final class BagMenu {
""" + request + r"""
  private(set) var page: BagPage?
  private var target: Request?
  private var remaining = 0, settled = 0, misses = 0
  private var release = false, neutral = true, held = false, changing = false
  private func cancel() {
    target = nil
    if held { release = true }
    held = false
  }
""" + select + direction + input_ + r"""
}
func firstNonZero(_ input: (Pad) -> Pad) -> [Int32] {
  var out: [Int32] = []
  for _ in 0..<20 {
    let r = input(Pad())
    let key = r.taps | r.keys | r.digital
    if key != 0 { out.append(key) }
  }
  return out
}
extension BagMenu {
  func show(_ p: BagPage) {
    page = p; target = nil; remaining = 90; release = false; neutral = true
    held = false; changing = false
  }
}
func page(count: Int = 5, cursor: Int = 0, actions: [UInt8] = [], moving: Bool = false,
          blending: Bool = false, selected: Int = 0) -> BagPage {
  var p = BagPage()
  p.count = count; p.cursor = cursor; p.actions = actions; p.moving = moving; p.blending = blending
  p.selected = selected
  return p
}
let bag = BagMenu()
// Normal tail row sends B from first, middle and last cursor positions.
for cursor in [0, 2, 4] {
  bag.show(page(cursor: cursor))
  bag.select(.row(4))
  precondition(firstNonZero(bag.input) == [2])
}
// Moving Place last is excluded, even when it occupies the tail row.
for cursor in [0, 2, 4] {
  bag.show(page(cursor: cursor, moving: true))
  bag.select(.row(4))
  let pulses = firstNonZero(bag.input)
  precondition(!pulses.contains(2))
}
// Blending tail row is a mandatory ingredient picker, not a cancel.
bag.show(page(cursor: 0, blending: true))
bag.select(.row(4))
let blendTail = firstNonZero(bag.input)
precondition(blendTail.first == 128 && !blendTail.contains(2))
// Normal action ID 4 is Cancel; blending keeps the picker path.
bag.show(page(actions: [4], selected: 0))
bag.select(.action(0))
precondition(firstNonZero(bag.input) == [2])
bag.show(page(actions: [4], blending: true, selected: 0))
bag.select(.action(0))
let blendAction = firstNonZero(bag.input)
precondition(blendAction.first == 1 && !blendAction.contains(2))
// Blank action slot 14 is ignored; scroll pulses never become B.
bag.show(page(actions: [14]))
bag.select(.action(0))
precondition(firstNonZero(bag.input) == [])
bag.show(page(cursor: 0))
bag.select(.scroll(2))
let scroll = firstNonZero(bag.input)
precondition(scroll.first == 128 && !scroll.contains(2))
// Manual input interrupts a queued cancel and leaves no residual B.
bag.show(page(cursor: 0))
bag.select(.row(4))
var manual = Pad(); manual.keys = 1
let interrupted = bag.input(manual)
precondition(interrupted.keys == 1 && interrupted.taps == 0)
precondition(firstNonZero(bag.input) == [])
print("BAG_CANCEL_OK")
"""
        self.run_swift(program)



    def test_cancel_market_sell_feeding_and_berry(self):
        market = (SOURCE / "Market.swift").read_text()
        sell = (SOURCE / "SellMenu.swift").read_text()
        market_request = market[market.index("  enum Request {"):market.index("  private(set) var page")]
        market_select = market[market.index("  func select(_ request: Request)"):market.index("  // Navigate the cartridge cursor")]
        market_cancel = market[market.index("  private func cancel()"):market.index("  func reset()")]
        market_input = market[market.index("  func input(_ pad: Pad)"):market.index("\n}\n\n#if canImport(UIKit)")]
        sell_request = sell[sell.index("  enum Request {"):sell.index("  private(set) var page")]
        sell_select = sell[sell.index("  func select(_ request: Request)"):sell.index("  func press(_ down: Bool)")]
        sell_cancel = sell[sell.index("  private func cancel()"):sell.index("  func reset()")]
        sell_input = sell[sell.index("  func input(_ pad: Pad)"):sell.index("\n}\n\n// Geometry in the playable")]
        program = r"""
import Foundation
struct Pad { var keys: Int32 = 0, taps: Int32 = 0, digital: Int32 = 0 }
let MarketCounter = 1, MarketBrowse = 2, MarketQuantity = 3, MarketConfirm = 4
let SellBrowse = 5, SellQuantity = 6, SellConfirm = 7, SellCapacity = 65
struct Row { let id: Int }
struct Page {
  var mode: Int
  var ready = true, talking = false, waiting = false
  var cursor = 0, pocket = 0, choice = 0
  var rows: [Row] = []
}
final class MarketMenu {
""" + market_request + r"""
  private(set) var page: Page?
  private var target: Request?
  private var remaining = 0
  private var held = false, tapped = false, release = false
""" + market_cancel + market_select + market_input + r"""
}
final class SellMenu {
""" + sell_request + r"""
  private(set) var page: Page?
  private var pockets = [String]()
  private var answers = [String]()
  private var target: Request?
  private var remaining = 0
  private var held = false, tapped = false, release = false
  private var neutral = true
""" + sell_cancel + sell_select + sell_input + r"""
}
func firstNonZero(_ input: (Pad) -> Pad) -> [Int32] {
  var out: [Int32] = []
  for _ in 0..<20 {
    let r = input(Pad())
    let key = r.taps | r.keys | r.digital
    if key != 0 { out.append(key) }
  }
  return out
}
extension MarketMenu {
  func show(_ p: Page) {
    page = p; target = nil; remaining = 90; held = false; tapped = false; release = false
  }
}
extension SellMenu {
  func show(_ p: Page) {
    page = p; target = nil; remaining = 71; held = false; tapped = false; release = false
    neutral = true
  }
}
let buy = MarketMenu()
// Counter 2 is Quit; first/middle/last cursor positions all send B directly.
for cursor in [0, 1, 2] {
  buy.show(Page(mode: MarketCounter, cursor: cursor))
  buy.select(.counter(2))
  precondition(firstNonZero(buy.input) == [2])
  buy.show(Page(mode: MarketCounter, cursor: cursor))
  let other = cursor == 0 ? 1 : 0
  buy.select(.counter(other))
  let walk = firstNonZero(buy.input)
  precondition(walk.first != 2 && !walk.contains(2))
}
// Stock product id 0 is the closing row, wherever it appears in the list.
let stockCases: [(Int, [Row], Int)] = [
  (0, [Row(id: 0), Row(id: 10), Row(id: 20)], 0),
  (1, [Row(id: 10), Row(id: 0), Row(id: 20)], 1),
  (2, [Row(id: 10), Row(id: 20), Row(id: 0)], 2),
]
for (cursor, rows, target) in stockCases {
  buy.show(Page(mode: MarketBrowse, cursor: cursor, rows: rows))
  buy.select(.row(target))
  precondition(firstNonZero(buy.input) == [2])
}
buy.show(Page(mode: MarketBrowse, cursor: 0, rows: [Row(id: 10), Row(id: 20)]))
buy.select(.row(1))
let stockWalk = firstNonZero(buy.input)
precondition(stockWalk.first == 128 && !stockWalk.contains(2))
buy.show(Page(mode: MarketCounter, cursor: 0))
buy.select(.counter(2))
var manual = Pad(); manual.keys = 1
let interrupted = buy.input(manual)
precondition(interrupted.keys == 1 && interrupted.taps == 0)
precondition(firstNonZero(buy.input) == [])
let sale = SellMenu()
let saleCases: [(Int, [Row], Int)] = [
  (0, [Row(id: 0), Row(id: 10), Row(id: 20)], 0),
  (1, [Row(id: 10), Row(id: 0), Row(id: 20)], 1),
  (2, [Row(id: 10), Row(id: 20), Row(id: 0)], 2),
]
for (cursor, rows, target) in saleCases {
  sale.show(Page(mode: SellBrowse, cursor: cursor, rows: rows))
  sale.select(.row(target))
  precondition(firstNonZero(sale.input) == [2])
}
sale.show(Page(mode: SellBrowse, cursor: 0, rows: [Row(id: 10), Row(id: 20)]))
sale.select(.row(1))
let saleWalk = firstNonZero(sale.input)
precondition(saleWalk.first == 128 && !saleWalk.contains(2))
print("MARKET_SELL_CANCEL_OK")
"""
        self.run_swift(program)

        feeding = (SOURCE / "Feeding.swift").read_text()
        header = feeding[:feeding.index("  func sample()")]
        methods = feeding[feeding.index("  func select("):]
        program = r"""
import CoreGraphics
import Foundation
struct Pad { var keys: Int32 = 0, taps: Int32 = 0, digital: Int32 = 0 }
""" + header + methods + r"""
func firstNonZero(_ input: (Pad) -> Pad) -> [Int32] {
  var out: [Int32] = []
  for _ in 0..<20 {
    let r = input(Pad())
    let key = r.taps | r.keys | r.digital
    if key != 0 { out.append(key) }
  }
  return out
}
extension Feeding {
  func show(_ p: Feeding.Page) {
    page = p; request = nil; release = false; closing = false
  }
}
func member(_ i: Int) -> Feeding.Member {
  Feeding.Member(name: "M\(i)", species: i, level: 5, stats: [1, 2, 3])
}
func pickPage(_ cursor: Int) -> Feeding.Page {
  Feeding.Page(party: [0, 1, 2].map(member), index: cursor, mode: .pick,
    block: "", caption: "", color: 0, progress: 0, labels: [], gains: [],
    actor: nil, projectile: nil, held: false)
}
let feed = Feeding()
for cursor in [0, 1, 3] {
  feed.show(pickPage(cursor))
  feed.select(.row(3))
  precondition(firstNonZero(feed.input) == [2])
  feed.show(pickPage(cursor))
  let target = cursor == 0 ? 1 : cursor == 1 ? 2 : 0
  feed.select(.row(target))
  let walk = firstNonZero(feed.input)
  precondition(!walk.contains(2))
}
print("FEEDING_CANCEL_OK")
"""
        self.run_swift(program)

        berry = (SOURCE / "BerryCase.swift").read_text()
        header = berry[:berry.index("  func reset()")]
        methods = berry[berry.index("  func select("):]
        program = r"""
import Foundation
struct Pad { var keys: Int32 = 0, taps: Int32 = 0, digital: Int32 = 0 }
struct BerryCaseBlock { var raw: UInt64 = 0; var name: UInt64 = 0 }
func berryText<T>(_ v: T) -> String { "BERRY" }
func cartridgeText(_ a: UInt32, until: UInt8 = 0xff) -> String { "CASE" }
enum EmeraldLabels {
  static func text(_ s: String) -> String { s }
  static func format(_ f: String, _ a: CVarArg...) -> String { f }
}
""" + header + methods + r"""
func firstNonZero(_ input: (Pad) -> Pad) -> [Int32] {
  var out: [Int32] = []
  for _ in 0..<20 {
    let r = input(Pad())
    let key = r.taps | r.keys | r.digital
    if key != 0 { out.append(key) }
  }
  return out
}
extension BerryCase {
  func show(_ p: BerryCase.Page) {
    page = p; intent = nil; release = 0; ready = true
  }
}
func page(cursor: Int, moving: Bool = false, action: Int = -1,
          message: String = "", choices: [String] = [], ids: [Int] = []) -> BerryCase.Page {
  let a = BerryCase.Block(BerryCaseBlock(raw: 1, name: 1))
  let b = BerryCase.Block(BerryCaseBlock(raw: 2, name: 2))
  return BerryCase.Page(blocks: [a, b], mode: .normal, cursor: cursor, action: action,
    source: moving ? 0 : -1, message: message, choices: choices, actionIDs: ids)
}
let berry = BerryCase()
for cursor in [0, 1, 2] {
  berry.show(page(cursor: cursor))
  berry.select(.row(2))
  precondition(firstNonZero(berry.input) == [2])
}
berry.show(page(cursor: 0, moving: true))
berry.select(.row(2))
let moving = firstNonZero(berry.input)
precondition(moving.first == 128 && !moving.contains(2))
let commandCases: [(Int, [String], [Int], Int)] = [
  (0, ["Use", "Toss", "Cancel"], [2, 0, 0], 0),
  (1, ["Use", "Toss", "Cancel"], [0, 2, 0], 1),
  (2, ["Use", "Toss", "Cancel"], [0, 0, 2], 2),
]
for (cursor, choices, ids, target) in commandCases {
  berry.show(page(cursor: cursor, action: cursor, choices: choices, ids: ids))
  berry.select(.command(target))
  precondition(firstNonZero(berry.input) == [2])
}
berry.show(page(cursor: 0, action: 0, choices: ["Use", "Toss", "Cancel"], ids: [0, 2, 0]))
berry.select(.command(0))
precondition(firstNonZero(berry.input).first == 1)
// YES/NO prompts never inherit the command cancel id.
berry.show(page(cursor: 0, action: 0, message: "No?", choices: ["Yes", "No"], ids: [2, 2, 2]))
berry.select(.command(1))
let no = firstNonZero(berry.input)
precondition(no.first == 128 && !no.contains(2))
print("BERRYCASE_CANCEL_OK")
"""
        self.run_swift(program)



    def test_cancel_index_and_dex_search(self):
        book = (SOURCE / "IndexBook.swift").read_text()
        head = book[book.index("  enum Request"):book.index("  func sample()")]
        methods = book[book.index("  func reset()"):book.index("\n// The same sea")]
        program = r"""
import Foundation
struct Pad { var keys: Int32 = 0, taps: Int32 = 0, digital: Int32 = 0 }
func indexBookTab() -> Int32 { 0 }
struct IndexBookState {
  var count: Int32 = 0, cursor: Int32 = 0, seen: Int32 = 0, caught: Int32 = 0
  var order: Int32 = 0, menu: Int32 = -1
  var detail = false, ready = true, leaving = false, national = false
}
final class IndexBook {
  struct Row {
    let number: String
    let species: Int32
    let caught: Bool
    let name: String
    var seen: Bool { species != 0 }
  }
  final class Catalog {
    let rows: [Row]
    init(rows: [Row]) { self.rows = rows }
  }
""" + head + methods + r"""
func firstNonZero(_ input: (Pad) -> Pad) -> [Int32] {
  var out: [Int32] = []
  for _ in 0..<20 {
    let r = input(Pad())
    let key = r.taps | r.keys | r.digital
    if key != 0 { out.append(key) }
  }
  return out
}
extension IndexBook {
  func show(_ state: IndexBookState, rows: [Row]) {
    self.state = state; catalog = Catalog(rows: rows); request = nil
    jump = nil; release = false; remaining = 480
  }
}
let book = IndexBook()
let rows = (0..<5).map { IndexBook.Row(number: String($0), species: Int32($0 + 1),
  caught: false, name: "N\($0)") }
for cursor in [0, 2, 4] {
  var state = IndexBookState()
  state.count = 5; state.cursor = Int32(cursor); state.menu = 0; state.detail = true; state.ready = true
  // Back to list shortcut 0 is a direct B, not cursor movement then A.
  book.show(state, rows: rows)
  book.select(.shortcut(0))
  precondition(firstNonZero(book.input) == [2])
  book.show(state, rows: rows)
  book.select(.back)
  precondition(firstNonZero(book.input) == [2])
  // Other shortcuts still walk the menu; Close Pokedex (3) stays untouched.
  for shortcut in [1, 2, 3] {
    book.show(state, rows: rows)
    book.select(.shortcut(shortcut))
    let walk = firstNonZero(book.input)
    precondition(walk.first != 2 && !walk.contains(2))
  }
}
var locked = IndexBookState()
locked.count = 5; locked.cursor = 2; locked.menu = 0; locked.detail = true; locked.ready = true
book.show(locked, rows: rows)
book.select(.shortcut(0))
var manual = Pad(); manual.keys = 1
let interrupted = book.input(manual)
precondition(interrupted.keys == 1 && interrupted.taps == 0)
precondition(firstNonZero(book.input) == [])
print("INDEXBOOK_CANCEL_OK")
"""
        self.run_swift(program)

        search_text = (SOURCE / "DexSearch.swift").read_text()
        request = search_text[search_text.index("  enum Request"):search_text.index("  struct Page:")]
        select = search_text[search_text.index("  func select(_ request: Request)"):search_text.index("  func input(_ pad: Pad)")]
        input_ = search_text[search_text.index("  func input(_ pad: Pad)"):search_text.index("\n// The available")]
        program = r"""
import Foundation
struct Pad { var keys: Int32 = 0, taps: Int32 = 0, digital: Int32 = 0 }
struct IndexBook { struct Row {} }
let DexTabs: Int32 = 0, DexFields: Int32 = 1, DexOptions: Int32 = 2, DexComplete: Int32 = 3
let DexEmpty: Int32 = 4, DexSearching: Int32 = 5, DexResults: Int32 = 6
let DexShortcuts: Int32 = 7, DexResultEntry: Int32 = 8, DexLeaving: Int32 = 9
struct DexSearchState { var mode: Int32 = 0; var ready = true }
struct Page {
  var mode: Int32
  var tab = 0, field = 0, count = 0, cursor = 0, menu = 0, order = 0, choice = 0
  var values: [Int] = []
  var form: Bool { mode == DexTabs || mode == DexFields }
  var listing: Bool { mode == DexResults || mode == DexShortcuts || mode == DexResultEntry }
  func enabled(_ index: Int) -> Bool { true }
}
final class DexSearch {
""" + request + r"""
  private(set) var state: DexSearchState?
  private(set) var page: Page?
  private(set) var pending: Request?
  private var remaining = 0
  private var pressing: Int32 = 0
  private var holdFrames = 0
  private var choices = [[String]]()
  private var rows = [IndexBook.Row]()
  var display: Page? { page }
""" + select + input_ + r"""
extension DexSearch {
  func show(_ p: Page) {
    page = p; state = DexSearchState(mode: p.mode, ready: true); pending = nil
    remaining = 180; pressing = 0; holdFrames = 0
  }
}
func pulse(_ r: Pad) -> Int32 { r.taps | r.keys | r.digital }
let dex = DexSearch()
// CANCEL tab 2 sends one B and retires the request in both form layers.
for mode in [DexTabs, DexFields] {
  for tab in [0, 1, 2] {
    for field in [0, 2, 5] {
      dex.show(Page(mode: mode, tab: tab, field: field))
      dex.select(.tab(2))
      let first = dex.input(Pad())
      precondition(pulse(first) == 2 && dex.pending == nil)
      // The existing hold/release contract repeats only the same B, never a direction or A.
      for _ in 0..<12 {
        let r = dex.input(Pad())
        precondition(r.taps == 0 || r.taps == 2)
        precondition(r.keys == 0 && r.digital == 0)
      }
      precondition(dex.input(Pad()).taps == 0)
    }
  }
}
// In DexFields, B backs out exactly one layer: pending is cleared, so it
// cannot continue walking to the CANCEL tab or into a new layer.
dex.show(Page(mode: DexFields, tab: 0, field: 1))
dex.select(.back)
precondition(dex.pending == .back)
precondition(dex.input(Pad()).taps == 2 && dex.pending == nil)
precondition(dex.input(Pad()).taps == 2)  // held button repeat, still B only
for _ in 0..<8 { _ = dex.input(Pad()) }
precondition(dex.input(Pad()).taps == 0)
// Other tabs still use A/navigation.
dex.show(Page(mode: DexTabs, tab: 0))
dex.select(.tab(0))
let accept = dex.input(Pad())
precondition(accept.taps == 1 && dex.pending == nil)
// Shortcut 3 (Close Pokedex) remains cursor navigation, not B.
dex.show(Page(mode: DexShortcuts, menu: 0))
dex.select(.shortcut(3))
let shortcut = dex.input(Pad())
precondition(shortcut.taps == 128 && dex.pending != nil)
// A physical key interrupts a queued cancel without residual B.
dex.show(Page(mode: DexFields, tab: 0))
dex.select(.tab(2))
var manual = Pad(); manual.taps = 1
let interrupted = dex.input(manual)
precondition(interrupted.taps == 1 && dex.pending == nil)
precondition(dex.input(Pad()).taps == 0)
print("DEXSEARCH_CANCEL_OK")
"""
        self.run_swift(program)



    def test_cancel_storage_rows_and_manual_interrupt(self):
        source = (SOURCE / "Storage.swift").read_text()
        top = source[:source.index("final class StorageMenu")]
        head = source[source.index("final class StorageMenu"):source.index("  func reset()")]
        methods = source[source.index("  func select("):]
        methods = methods.replace("#if canImport(UIKit) || DIALOGUE_REPLAY", "").replace("#endif", "")
        program = r"""
import Foundation
struct Pad { var keys: Int32 = 0, taps: Int32 = 0, digital: Int32 = 0 }
typealias StorageMode = Int32
typealias StorageFlight = Int32
let StorageTerminal: Int32 = 0, StoragePersonal: Int32 = 1, StorageItems: Int32 = 2
let StorageSystem: Int32 = 3, StorageNotice: Int32 = 4, StorageBrowse: Int32 = 5
let StorageActions: Int32 = 6, StorageTags: Int32 = 7, StoragePicker: Int32 = 8
let StorageAlert: Int32 = 9, StorageConfirm: Int32 = 10, StorageRelease: Int32 = 11
let StorageBusy: Int32 = 12, StorageInbox: Int32 = 13, StorageLetter: Int32 = 14
let StorageErase: Int32 = 15, StorageRecipient: Int32 = 16
let StorageStill: Int32 = 0, StorageLeaving: Int32 = 1, StorageAway: Int32 = 2
let StorageReturning: Int32 = 3, StorageReturned: Int32 = 4
let StorageRows = 11, StorageMailboxOption = 4, StorageRefusedOption = 5
let StorageRecipientFree = 0, StorageRecipientHeld = 1, StorageRecipientEgg = 2
struct WaldaDesign {
  var visible = true
  var ground: UInt16 = 0, ink: UInt16 = 0
  var icon: Int32 = 0, pattern: Int32 = 0
}
struct StorageAction { var label = ""; var id = 0; init() {} }
struct StorageCell {
  var species = 0, marks = 0
  var nickname = ""
  var holdingItem = false
  var movingSpecies = 0, movingMarks = 0
  var movingName = ""
  init() {}
}
func cartridgeText(_ a: UInt32, until: UInt8 = 0xfe) -> String { "BOX" }
func emeraldAddress(_ a: UInt32) -> UInt32 { a }
""" + top + head + methods + r"""
func firstPulses(_ input: (Pad) -> Pad, frames: Int = 20) -> [Int32] {
  var out: [Int32] = []
  for _ in 0..<frames {
    let r = input(Pad())
    let key = r.taps | r.keys | r.digital
    if key != 0 { out.append(key) }
  }
  return out
}
func member(_ i: Int = 1) -> StorageMember {
  StorageMember(species: i, marks: 0, name: "M", holdingItem: false)
}
func page(mode: Int32, labels: [String], cursor: Int, ready: Bool = true,
          option: Int = 0, area: Int = 0, slot: Int = 0, rowIDs: [Int] = []) -> StoragePage {
  StoragePage(mode: mode, cursor: cursor, ready: ready, prompt: "", labels: labels,
    box: 0, option: option, area: area, slot: slot, wallpaper: 0, filled: 0,
    boxName: "BOX", selected: member(), level: 5, heldItem: "", carriedItem: "",
    carrying: false, quick: false, cells: [], flight: StorageStill, iconScale: 1,
    checkingHM: false, hmMoves: "", design: nil, rowIDs: rowIDs)
}
extension StorageMenu {
  func show(_ p: StoragePage) {
    page = p; reward = nil; icons = [:]; request = nil; budget = 128
    cornerReady = false; dragStarted = false
  }
}
let menu = StorageMenu()
// Mark menu tag row 5 is CANCEL from first, middle and last cursor positions.
for cursor in [0, 1, 5] {
  menu.show(page(mode: StorageTags, labels: ["A", "B", "C", "D", "E", "MOVE ITEMS"],
    cursor: cursor))
  menu.select(.row(5))
  precondition(firstPulses(menu.input) == [2])
}
// OK in the mark menu and picker box arrows still navigate, never B.
menu.show(page(mode: StorageTags, labels: ["A", "B", "C", "D", "E", "MOVE ITEMS"], cursor: 0))
menu.select(.row(4))
let okWalk = firstPulses(menu.input)
precondition(okWalk.first == 128 && !okWalk.contains(2))
menu.show(page(mode: StoragePicker, labels: ["PREVIOUS BOX", "BOX", "NEXT BOX"], cursor: 1))
menu.select(.row(2))
let boxWalk = firstPulses(menu.input)
precondition(boxWalk == [16])
// Non-mailbox cancel labels map to the same B path.
for cursor in [0, 1, 2] {
  menu.show(page(mode: StorageTerminal, labels: ["ITEM", "SAVE", "EXIT"], cursor: cursor))
  menu.select(.row(2))
  precondition(firstPulses(menu.input) == [2])
}
let cancelLabels = ["CANCEL", "CLOSE", "SEE YA!", "EXIT", "QUIT", "BACK"]
for label in cancelLabels {
  menu.show(page(mode: StorageItems, labels: [label], cursor: 0))
  menu.select(.row(0))
  precondition(firstPulses(menu.input) == [2])
}
// YES/NO confirmations and forced-release dialogs keep NO as a cursor choice.
for mode in [StorageConfirm, StorageRelease] {
  for labels in [["YES", "NO"]] {
    menu.show(page(mode: mode, labels: labels, cursor: 0))
    menu.select(.row(1))
    let no = firstPulses(menu.input)
    precondition(no.first == 128 && !no.contains(2))
  }
}
// Mailbox last row/back are direct; an ordinary mailbox action is not.
for cursor in [0, 1, 2] {
  menu.show(page(mode: StorageActions, labels: ["WITHDRAW", "MAIL", "CANCEL"], cursor: cursor,
    option: StorageMailboxOption))
  menu.select(.row(2))
  precondition(firstPulses(menu.input) == [2])
}
menu.show(page(mode: StorageActions, labels: ["WITHDRAW", "MAIL", "CANCEL"], cursor: 0,
  option: StorageMailboxOption))
menu.select(.row(1))
let mailAction = firstPulses(menu.input)
precondition(mailAction.first == 128 && !mailAction.contains(2))
menu.show(page(mode: StorageActions, labels: ["WITHDRAW", "MAIL", "CANCEL"], cursor: 1,
  option: StorageMailboxOption))
menu.select(.back)
precondition(firstPulses(menu.input) == [2])
// A physical press interrupts a queued cancel and leaves no residual B.
menu.show(page(mode: StorageTags, labels: ["A", "B", "C", "D", "E", "MOVE ITEMS"], cursor: 0))
menu.select(.row(5))
var manual = Pad(); manual.keys = 1
let interrupted = menu.input(manual)
precondition(interrupted.keys == 1 && interrupted.taps == 0)
precondition(firstPulses(menu.input) == [])
print("STORAGE_CANCEL_OK")
"""
        self.run_swift(program)



    def test_cancel_hud_paths_and_verified_b_semantics(self):
        def read(name):
            return (SOURCE / name).read_text()

        start = read("StartHUD.swift")
        self.assertIn("page.rows[i] == 7 ? -1 : i", start)
        start = read("StartMenu.swift")
        self.assertIn("target = row >= 0 && page.rows[row] == 7 ? -1 : row", start)
        self.assertIn("if target == -1 {\n      next.taps = 2", start)

        party = read("PartyHUD.swift")
        self.assertIn("slot == pocket.count - 1 ? -1 : slot", party)
        self.assertIn("(page.actions[i] == 2 || page.actions[i] == 9)", party)
        party = read("PartyMenu.swift")
        self.assertIn("slot == page.pocket!.count - 1", party)
        self.assertIn("(page.actions[slot] == 2 || page.actions[slot] == 9)", party)
        self.assertIn("page.mode == .browse && page.pocket == nil && !page.list", party)

        partner = read("PartnerSelect.swift")
        self.assertIn("page.phase == PartnerActions, page.actions.indices.contains(index),\n      page.actions[index].id == 2", partner)
        self.assertIn("target = -1", partner)

        bag = read("BagHUD.swift")
        self.assertIn("page.list, !page.moving, !page.blending, row == page.count - 1", bag)
        self.assertIn("!page.blending, page.actions.indices.contains(i), page.actions[i] == 4", bag)
        self.assertIn("self.request(.scroll(", bag)
        bag = read("BagMenu.swift")
        self.assertIn("page.list, !page.moving, !page.blending,\n      index == page.count - 1", bag)
        self.assertIn("!page.blending, page.actions.indices.contains(index),\n      page.actions[index] == 4", bag)
        self.assertIn("page.actions[index] != 14", bag)

        market = read("Market.swift")
        self.assertIn("page.mode == MarketCounter, i == 2", market)
        self.assertIn("page.rows[i].id == 0", market)
        self.assertIn("i == 2 ? .back : .counter(i)", market)
        sell = read("SellMenu.swift")
        self.assertIn("page.mode == SellBrowse, page.rows.indices.contains(i),\n      page.rows[i].id == 0", sell)
        self.assertIn("if page.rows[index].id == 0 {\n              self.request(.back)", sell)

        feeding = read("FeedingHUD.swift")
        self.assertIn("i == page.party.count ? .back : .row(i)", feeding)
        feeding = read("Feeding.swift")
        self.assertIn("page.mode == .pick, i == page.party.count", feeding)

        berry_h = read("Berry.h")
        self.assertIn("int actionIDs[3];", berry_h)
        berry_reader = read("BerryCaseReader.h")
        self.assertIn("out->actionIDs[i] = (int)id;", berry_reader)
        berry = read("BerryCase.swift")
        self.assertIn("!page.moving && i == page.blocks.count", berry)
        self.assertIn("page.actionIDs[i] == 2", berry)
        berry_hud = read("BerryCaseHUD.swift")
        self.assertIn("!page.moving && index == page.blocks.count ? .back : .row(index)", berry_hud)
        self.assertIn("page.actionIDs[index] == 2", berry_hud)

        storage = read("Storage.swift")
        self.assertIn("if mode == StorageTags { return i == 5 }", storage)
        self.assertIn("let intent: Request = p.cancels(intent) ? .back : intent", storage)
        self.assertIn("page.cancels(.row(index))", read("StorageHUD.swift"))

        book = read("IndexBook.swift")
        self.assertIn("if i == 0 { action = .back }", book)
        self.assertIn("i == 0 ? .back : .shortcut(i)", book)
        self.assertNotIn("i == 3 ? .back", book)
        self.assertIn("self?.request(i == 0 ? .back : .shortcut(i))", book)

        dex = read("DexSearch.swift")
        self.assertIn("if i == 2 { request = .back }", dex)
        self.assertIn("bind(button, i == 2 ? .back : .tab(i), tabs[i])", dex)
        self.assertIn("case .back: return tap(2)", dex)
        self.assertIn("select(.shortcut(3))", dex)

        # Remaining B semantics stay unchanged.


