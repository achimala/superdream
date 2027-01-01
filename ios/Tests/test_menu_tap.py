"""Run the actual tap geometry and Start cursor on macOS with synthetic input."""
from pathlib import Path
import subprocess
import unittest

SOURCE = Path(__file__).resolve().parents[1] / "Packages/Emerald/Sources"


@unittest.skipUnless(SOURCE.exists(), "Emerald is absent from this edition")
class MenuTap(unittest.TestCase):
    def test_swipe(self):
        controls = (SOURCE / "TouchControls.swift").read_text()
        swipe = controls[controls.index("struct MenuSwipe"):controls.index("struct MenuTapArea")]
        program = "import CoreGraphics\n" + swipe + """
func key(_ x: CGFloat, _ y: CGFloat) -> Int32? { MenuSwipe.direction(CGPoint(x: x, y: y)) }
precondition(key(0, 0) == nil && key(23, 0) == nil)
precondition(key(32, 30) == nil && key(-40, 40) == nil)
precondition(key(24, 0) == 16 && key(-70, 5) == 32)
precondition(key(-3, -27) == 64 && key(7, 45) == 128)
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)

    def test_distance_and_visible_neighbors(self):
        controls = (SOURCE / "TouchControls.swift").read_text()
        swipe = controls[controls.index("struct MenuSwipe"):controls.index("struct MenuTapArea")]
        program = "import CoreGraphics\n" + swipe + """
func grid(_ columns: Int, _ count: Int) -> [Int: CGRect] {
  var frames: [Int: CGRect] = [:]
  for i in 0..<count {
    frames[i] = CGRect(x: i % columns * 160, y: i / columns * 60, width: 156, height: 56)
  }
  return frames
}
func stroke(_ x: CGFloat, _ y: CGFloat) -> Int {
  var drag = MenuSwipe.Drag()
  return drag.move(CGPoint(x: x, y: y), grid: false)?.steps ?? 0
}
for (y, n) in [(0, 0), (23, 0), (24, 1), (80, 1), (96, 2), (168, 3), (600, 9)] {
  precondition(stroke(0, -CGFloat(y)) == n && stroke(CGFloat(y), 1) == n)
}
var drag = MenuSwipe.Drag()
func slide(_ y: Int) -> MenuSwipe.Motion? { drag.move(CGPoint(x: 0, y: y), grid: false) }
precondition(slide(-60)?.direction == 64)
precondition(slide(-59) == nil && slide(-60) == nil && slide(-38) == nil)
precondition(slide(-30)?.direction == 128 && slide(-56)?.direction == 64)
precondition(slide(-22)?.direction == 128 && slide(44)?.steps == 1)
var slow = MenuSwipe.Drag()
var sum = 0
for y in 1...600 { sum += slow.move(CGPoint(x: 0, y: y), grid: false)?.steps ?? 0 }
precondition(sum == stroke(0, 600))
precondition(slow.move(CGPoint(x: 0, y: 570), grid: false)?.direction == 64)
let square = grid(2, 4)
func party(_ i: Int) -> MenuSwipe { MenuSwipe("party", i, frames: square) }
precondition(party(0).isGrid && !MenuSwipe("row", 0, frames: grid(4,4)).isGrid)
for (key, result) in [(16, [1,1,3,3]), (32, [0,0,2,2]), (64, [3,1,0,1]), (128, [2,3,2,0])] {
  for i in 0..<4 {
    precondition(party(i).destination(Int32(key), steps: 1) == result[i])
  }
}
for (x,y,i,j) in [(38,30,0,3), (-32,40,1,2), (44,-40,2,1), (-48,-33,3,0)] {
  let key = MenuSwipe.direction(CGPoint(x: x, y: y), grid: true)!
  precondition(party(i).destination(key, steps: 1) == j)
}
func moved(_ menu: MenuSwipe, _ key: Int32, _ steps: Int = 1) -> MenuSwipe.Travel {
  var trip = MenuSwipe.Travel(menu)
  precondition(trip.move(.init(direction: key, steps: steps, turning: true), on: menu))
  return trip
}
var trip = moved(party(0), 128)
precondition(trip.pulse(party(0)) == 128)
precondition(trip.pulse(party(0)) == 0)
precondition(trip.pulse(party(0)) == 0)
precondition(trip.pulse(party(1)) == 128)
precondition(trip.pulse(party(2)) == 0)
precondition(trip.pulse(MenuSwipe("other", 2, frames: square)) == nil)
func native(_ i: Int) -> MenuSwipe { MenuSwipe("moves", i, frames: square, route: .grid) }
var cross = moved(native(0), 144)
precondition(cross.goal == 3 && cross.pulse(native(0)) == 128)
precondition(cross.pulse(native(2)) == 0 && cross.pulse(native(2)) == 16)
precondition(cross.pulse(native(3)) == 0)
precondition(cross.move(.init(direction: 96, steps: 1, turning: true), on: native(3)))
precondition(cross.goal == 0)
let split = MenuSwipe("start", 0, frames: [0:square[0]!, 1:square[2]!, 2:square[1]!, 3:square[3]!])
precondition(split.destination(16, steps: 1) == 2)
precondition(split.destination(128, steps: 3) == 1)
func stock(_ i: Int) -> MenuSwipe { MenuSwipe("stock", i, count: 40) }
var list = moved(stock(9), 64, 3)
precondition(list.goal == 6)
precondition(list.pulse(stock(9)) == 64 && list.pulse(stock(8)) == 0)
precondition(list.move(.init(direction: 128, steps: 1, turning: true), on: stock(8)))
precondition(list.goal == 9 && list.pulse(stock(8)) == 128)
precondition(stock(9).destination(16, steps: 1) == nil)
precondition(stock(0).destination(64, steps: 1) == 39)
precondition(stock(39).destination(128, steps: 1) == 0)
precondition(stock(1).destination(64, steps: 6) == 0)
var fastWrap = moved(stock(0), 64, 8)
precondition(fastWrap.goal == 39)
precondition(fastWrap.move(.init(direction: 64, steps: 2, turning: false), on: stock(39)))
precondition(fastWrap.goal == 39)
precondition(fastWrap.move(.init(direction: 128, steps: 1, turning: true), on: stock(39)))
precondition(fastWrap.goal == 0)
precondition(moved(party(0), 64, 4).goal == 3)
precondition(moved(party(3), 128, 4).goal == 0)
var stalled = moved(stock(3), 128)
var presses: [Int32] = []
for _ in 0..<18 {
  guard let key = stalled.pulse(stock(3)) else { break }
  if key != 0 { presses.append(key) }
}
precondition(presses == [128,128] && stalled.pulse(stock(3)) == nil)
var wrap = moved(stock(0), 64)
precondition(wrap.pulse(stock(0)) == 64 && wrap.pulse(stock(39)) == 0)
precondition(wrap.pulse(stock(39)) == 0)
var clipped = moved(stock(39), 128)
precondition(clipped.pulse(stock(39)) == 128)
for _ in 0..<4 { precondition(clipped.pulse(stock(39)) == 0) }
precondition(clipped.pulse(stock(39)) == 64)
precondition(MenuSwipe("dex", 0, count: 386, route: .paged).key(to: 385) == 16)
let wide = grid(4,4)
let battle = MenuSwipe("battle", 1, frames: wide, route: .grid)
precondition(battle.destination(16, steps: 1) == 2)
let hole = MenuSwipe("moves", 1, frames: grid(2,3), route: .grid)
precondition(hole.key(to: 2) == 32 && hole.destination(144, steps: 1) == 1)
let bag = MenuSwipe("bag", 0, frames: [0:square[0]!, 2:square[1]!, 3:square[2]!], route: .grid)
precondition(bag.key(to: 3) == 128)
let answers = MenuSwipe("answer", 1, frames: grid(2,2))
precondition(answers.destination(32, steps: 2) == 0 && answers.key(to: 0) == 64)
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)


    def test_acceleration(self):
        controls = (SOURCE / "TouchControls.swift").read_text()
        swipe = controls[controls.index("struct MenuSwipe"):controls.index("struct MenuTapArea")]
        program = "import CoreGraphics\n" + swipe + """
func travel(_ distance: Int, _ speed: CGFloat, _ pieces: Int, grid: Bool = false) -> Int {
  var drag = MenuSwipe.Drag(), steps = 0
  for i in 1...pieces {
    let point = CGPoint(x: 0, y: CGFloat(distance * i) / CGFloat(pieces))
    let motion = drag.move(point, grid: grid, velocity: CGPoint(x: 0, y: speed))
    steps += motion?.steps ?? 0
    precondition(drag.move(point, grid: grid, velocity: CGPoint(x: 0, y: 3000)) == nil)
  }
  return steps
}
for n in [1, 3, 12, 24, 48, 144] {
  precondition(travel(23, 3000, n) == 0 && travel(40, 3000, n) == 1)
  precondition(travel(144, 200, n) == 2)
  precondition(travel(144, 1000, n) == 4)
  precondition(travel(144, 1800, n) == 6)
  precondition(travel(144, 1800, n, grid: true) == 4)
  precondition(travel(500, 3000, n) == 10)
}
var drag = MenuSwipe.Drag()
let brisk = CGPoint(x: 2000, y: 0)
precondition(drag.move(CGPoint(x: 90, y: 0), grid: false, velocity: brisk)?.steps == 3)
let reversed = drag.move(CGPoint(x: 30, y: 0), grid: false, velocity: brisk)
precondition(reversed?.steps == 1 && reversed?.direction == 32)
precondition(drag.move(CGPoint(x: 0, y: 0), grid: false, velocity: .zero) == nil)
precondition(drag.move(CGPoint(x: -6, y: 0), grid: false, velocity: .zero)?.steps == 1)
precondition(travel(80, .nan, 1) == 1 && travel(80, .infinity, 1) == 1)
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)

    def test_landscape_start_and_battle(self):
        controls = (SOURCE / "TouchControls.swift").read_text()
        swipe = controls[controls.index("struct MenuSwipe"):controls.index("struct MenuTapArea")]
        start = (SOURCE / "StartHUD.swift").read_text()
        layout = start[start.index("    let columns ="):start.index("\n  }\n\n  func update")]
        layout = layout.replace("page.rows.indices", "0..<count").replace("buttons[i].frame", "frames[i]")
        program = "import CoreGraphics\n" + swipe + """
struct Caption { var frame = CGRect.zero }
func start(_ count: Int, _ i: Int, _ height: CGFloat = 240) -> MenuSwipe {
  let space = CGRect(x: 88, y: 59, width: 526, height: height)
  let head: CGFloat = 0
  var caption = Caption(), frames = [Int: CGRect]()
""" + layout + """
  return MenuSwipe("start", i, frames: frames)
}
for count in 6...8 {
  let rows = (count + 1) / 2
  for i in 0..<count {
    let page = start(count, i)
    precondition(page.isGrid)
    precondition(page.destination(16, steps: 1) == (i + rows < count ? i + rows : i))
    precondition(page.destination(32, steps: 1) == (i >= rows ? i - rows : i))
    if i + 1 < count && i != rows - 1 { precondition(page.destination(128, steps: 1) == i + 1) }
    if i > 0 && i != rows { precondition(page.destination(64, steps: 1) == i - 1) }
  }
  precondition(start(count, 0).destination(144, steps: 1) == rows + 1)
}
let first = start(7, 0)
var trip = MenuSwipe.Travel(first)
precondition(trip.move(.init(direction: 16, steps: 1, turning: true), on: first))
for i in 0...3 {
  precondition(trip.pulse(start(7, i)) == 128)
  precondition(trip.betweenButtons(start(7, i + 1)) == (i < 3))
  precondition(trip.pulse(start(7, i + 1)) == 0)
}
precondition(trip.pulse(start(7, 4)) == 0)
precondition(trip.pulse(start(7, 4, 600)) == nil)
// A single visible row still uses the original two-column cursor.
let strip = Dictionary(uniqueKeysWithValues: (0..<4).map {
  ($0, CGRect(x: $0 * 185, y: 222, width: 175, height: 62))
})
func battle(_ i: Int) -> MenuSwipe { MenuSwipe("battle", i, frames: strip, route: .grid) }
var cross = MenuSwipe.Travel(battle(1))
precondition(cross.move(.init(direction: 16, steps: 1, turning: true), on: battle(1)))
precondition(cross.goal == 2 && cross.pulse(battle(1)) == 128)
precondition(cross.betweenButtons(battle(3)))
var reverse = cross
precondition(reverse.move(.init(direction: 32, steps: 1, turning: true), on: battle(3)))
precondition(reverse.goal == 1)
precondition(cross.pulse(battle(3)) == 0 && cross.pulse(battle(3)) == 32)
precondition(!cross.betweenButtons(battle(2)))
// A centered third option overlaps both columns. A missing fourth does not.
var cards = [0: CGRect(x: 0, y: 0, width: 300, height: 44),
             1: CGRect(x: 300, y: 0, width: 300, height: 44),
             2: CGRect(x: 150, y: 44, width: 300, height: 44)]
for i in [0,1] {
  precondition(MenuSwipe("tactics", i, frames: cards).destination(128, steps: 1) == 2)
}
cards[2]?.origin.x = 0
precondition(MenuSwipe("tactics", 1, frames: cards).destination(128, steps: 1) == 1)
precondition(MenuSwipe("tactics", 1, frames: cards).destination(160, steps: 1) == 2)
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)

    def test_party_sheet_layouts(self):
        controls = (SOURCE / "TouchControls.swift").read_text()
        swipe = controls[controls.index("struct MenuSwipe"):controls.index("struct MenuTapArea")]
        party = (SOURCE / "PartyHUD.swift").read_text()
        sheet = party[party.index("private struct PartySheet"):party.index("final class PartyHUD")]
        program = "import CoreGraphics\n" + swipe + sheet + """
for (width, height) in [(402, 778), (748, 304), (264, 540)] {
  for count in 2...8 {
    let area = CGRect(x: 0, y: 0, width: width, height: height)
    let sheet = PartySheet(area, commands: count, question: count == 2, lines: 0, hasSubject: true)
    let frames = Dictionary(uniqueKeysWithValues: sheet.rows.enumerated().map { ($0, $1) })
    let columns = count == 2 || (count > 3 && width >= 286) ? 2 : 1
    for i in 0..<count {
      let start = MenuSwipe("commands", i, frames: frames)
      if columns == 2 && i % 2 == 0 && i + 1 < count {
        precondition(start.destination(16, steps: 1) == i + 1)
        if i + 3 < count { precondition(start.destination(144, steps: 1) == i + 3) }
      }
      if columns == 2 && i % 2 == 1 { precondition(start.destination(32, steps: 1) == i - 1) }
      if i + columns < count { precondition(start.destination(128, steps: 1) == i + columns) }
      if i >= columns { precondition(start.destination(64, steps: 1) == i - columns) }
    }
  }
}
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)

    def test_mart(self):
        # Use the real shop input handlers with small synthetic cartridge pages.
        controls = (SOURCE / "TouchControls.swift").read_text()
        swipe = controls[controls.index("struct MenuSwipe"):controls.index("struct MenuTapArea")]
        program = "import CoreGraphics\n" + swipe + """
struct Pad { var keys: Int32 = 0, taps: Int32 = 0, digital: Int32 = 0 }
let MarketCounter = 1, MarketBrowse = 2, MarketQuantity = 3, MarketConfirm = 4
let SellBrowse = 5, SellQuantity = 6, SellConfirm = 7
struct Page {
  var mode: Int
  var ready = true, talking = false, waiting = false
  var cursor = 1, pocket = 0, choice = 0
}
"""
        for file, name in [("Market", "MarketMenu"), ("SellMenu", "SellMenu")]:
            text = (SOURCE / (file + ".swift")).read_text()
            program += text[text.index("final class "):text.index("  private(set) var page")]
            program += "  var page: Page?\n"
            program += text[text.index("  private var target:"):text.index("  private var held =")]
            program += "  var held = false, tapped = false, release = false, neutral = true\n"
            i = text.index("  private func cancel()")
            program += text[i:text.index("\n  }", i) + 4] + "\n"
            i = text.index("  func input(_ pad:")
            program += text[i:text.index("\n}", i) + 2] + "\n"
        program += """
let buy = MarketMenu(), sell = SellMenu()
func verify(_ input: (Pad) -> Pad) {
  for (x,y,key) in [(0,45,128), (0,-50,64), (-35,0,32), (50,0,16)] {
    let edge = MenuSwipe.direction(CGPoint(x: x, y: y))!
    precondition(input(Pad(taps: edge)).taps == Int32(key))
    precondition(input(Pad()).taps == 0)
  }
  precondition(input(Pad(taps: 1)).taps == 1)
  precondition(input(Pad()).taps == 0)
}
for mode in [MarketCounter, MarketBrowse, MarketQuantity, MarketConfirm] {
  buy.page = Page(mode: mode)
  verify(buy.input)
}
for mode in [SellBrowse, SellQuantity, SellConfirm] {
  sell.page = Page(mode: mode)
  verify(sell.input)
}
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)

    def test_buffers_and_cursor(self):
        controls = (SOURCE / "TouchControls.swift").read_text()
        area = controls[controls.index("struct MenuTapArea"):controls.index("  static func allows")]
        menu = (SOURCE / "StartMenu.swift").read_text()
        menu = menu[:menu.index("  var caption:")] + "}\n" + menu[menu.index("final class StartMenu"):]
        menu = menu[:menu.index("  func sample()")] + menu[menu.index("  func select(row:"):]
        program = "import CoreGraphics\n" + menu + area + """}
struct Pad { var keys = 0, taps = 0, digital = 0 }
extension StartMenu {
  func sample(cursor: Int, departing: Bool) {
    page = StartMenuPage(rows: [2, 4, 6], trainer: "", cursor: cursor, departing: departing, detail: 0)
  }
}
for safe in [CGRect(x: 0, y: 62, width: 402, height: 778),
             CGRect(x: 62, y: 0, width: 750, height: 381)] {
  let top = CGRect(x: safe.maxX - 56, y: safe.minY + 10, width: 50, height: 50)
  let row = CGRect(x: safe.maxX - 175, y: safe.midY, width: 160, height: 44)
  func allowed(_ x: CGFloat, _ y: CGFloat) -> Bool {
    MenuTapArea.clear(CGPoint(x: x, y: y), in: safe, controls: [top, row])
  }
  precondition(allowed(safe.minX + 45, safe.midY))
  precondition(!allowed(safe.midX, safe.minY + 45))
  precondition(!allowed(top.midX, top.maxY + 17))
  precondition(!allowed(row.midX, row.midY))
  precondition(!allowed(row.minX - 19, row.midY))
  precondition(!allowed(row.maxX + 8, row.maxY + 8))
  precondition(!allowed(row.midX, row.minY - 15))
  precondition(allowed(row.minX - 21, row.midY))
  precondition(!allowed(safe.minX - 1, safe.midY))
}
let start = StartMenu()
start.sample(cursor: 2, departing: false)
start.select(row: start.page!.cursor)
precondition(start.input(Pad()).taps == 1)
precondition(start.input(Pad()).taps == 0)
start.select(row: 2)
precondition(start.input(Pad(taps: 2)).taps == 2)
precondition(start.input(Pad()).taps == 0)
start.sample(cursor: 0, departing: true)
start.select(row: 0)
precondition(start.input(Pad()).taps == 0)
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)


if __name__ == "__main__":
    unittest.main()
