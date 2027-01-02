"""Run the Start menu reveal and panel handoff probes on macOS."""
from pathlib import Path
import subprocess
import unittest

SOURCE = Path(__file__).resolve().parents[1] / "Packages/Emerald/Sources"


@unittest.skipUnless(SOURCE.exists(), "Emerald is absent from this edition")
class MenuTap(unittest.TestCase):
    def test_start_menu_reveal(self):
        menu = (SOURCE / "StartMenu.swift").read_text()
        page = menu[:menu.index("  var caption:")] + "}\n"
        hud = (SOURCE / "StartHUD.swift").read_text()
        reveal = hud[hud.index("struct StartMenuReveal"):hud.index("\nfinal class StartHUD")]
        program = "import Foundation\n" + page + reveal + """
func page(_ cursor: Int, _ rows: [UInt8] = [2, 4, 6, 7, 5]) -> StartMenuPage {
  StartMenuPage(rows: rows, trainer: "", cursor: cursor, departing: false, detail: 0)
}
var reveal = StartMenuReveal(grace: 3)
// The first opening still paints.
precondition(reveal.arrive(page(0)))
// Bag, dex, party and dialogs hold the page through an overlay; returning
// updates the cursor without replaying the brush.
reveal.vanish(covered: false)
reveal.vanish(covered: true)
for _ in 0..<12 { reveal.vanish(covered: true) }
precondition(!reveal.arrive(page(2)))
precondition(reveal.last == page(2))
// A fast switch between submenus never drops the retained page.
reveal.vanish(covered: false)
reveal.vanish(covered: true)
reveal.vanish(covered: false)
precondition(!reveal.arrive(page(1)))
// A real close to the field clears the page after the grace and paints again.
for _ in 0..<2 { reveal.vanish(covered: false) }
precondition(reveal.last != nil)
reveal.vanish(covered: false)
precondition(reveal.last == nil)
precondition(reveal.arrive(page(1)))
// Returning within the grace still resumes directly.
reveal.vanish(covered: false)
precondition(!reveal.arrive(page(4, [4, 6, 7])))
// A new game session starts with a fresh opening.
reveal.reset()
precondition(reveal.arrive(page(0)))
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)

    def test_screen_cover_transitions(self):
        app = (SOURCE / "App.swift").read_text()
        cover = app[app.index("struct ScreenCover"):app.index("final class GameController")]
        panelled = app[app.index("private var panelled"):app.index("func start(")]
        self.assertIn("startMenu.page != nil", panelled)
        self.assertIn("dialogue.page != nil", panelled)
        program = cover + """
var hold = ScreenCover()
// Roaming the field stays wide without any relayout.
precondition(!hold.step(panelled: false, living: true, original: false) && !hold.covered)
// A panel keeps the wide frame while another page takes its place.
precondition(hold.step(panelled: true, living: false, original: false) && hold.covered)
for _ in 0..<13 { precondition(!hold.step(panelled: true, living: false, original: false)) }
precondition(hold.covered)
// Start menu returning from the bag is still the same wide layout.
precondition(!hold.step(panelled: true, living: false, original: false) && hold.covered)
for _ in 0..<20 { precondition(!hold.step(panelled: true, living: false, original: false)) }
precondition(hold.covered)
// Back in the field, dropping the page does not relayout wide.
precondition(!hold.step(panelled: false, living: true, original: false) && !hold.covered)
// A dialogue page also keeps the full-screen frame until the field returns.
precondition(hold.step(panelled: true, living: false, original: false) && hold.covered)
// Once nothing covers the screen, the fallback relayout only happens after grace.
var changed = false
for _ in 0..<13 { changed = hold.step(panelled: false, living: false, original: false) }
precondition(!changed && hold.covered)
changed = hold.step(panelled: false, living: false, original: false)
precondition(changed && !hold.covered)
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)

    def test_panel_handoff(self):
        app = (SOURCE / "App.swift").read_text()
        handoff = app[app.index("struct PanelHandoff"):app.index("struct ScreenCover")]
        renderer = (SOURCE / "Renderer.swift").read_text()
        panels = (SOURCE / "EmeraldPanels.swift").read_text()
        # The held panel is only released by a presented field drawable, a new
        # page on the same view, a session reset, or the 14-frame timeout.
        self.assertIn("guard field, handoff.presented(token, field: field)", app)
        self.assertIn("holdShield.isHidden = retained.isEmpty", app)
        self.assertIn("view.isUserInteractionEnabled = false", app)
        self.assertGreaterEqual(app.count("presentWithoutHiding("), 11)
        self.assertIn("retain: { [weak self] view, hide in", app)
        self.assertIn("screen.show(nil as (any CartridgePanel)?)", panels)
        self.assertIn("addPresentedHandler", renderer)
        program = handoff + """
var state = PanelHandoff(limit: 3)
precondition(!state.holding && !state.step())
let first = state.hold()
precondition(state.holding && first == state.generation)
// A second missing panel joins the same generation and does not reset lapse.
let same = state.hold()
precondition(same == first && state.lapse == 0)
// Input, a cancel tap and a stray presented frame do not release it early.
for _ in 0..<2 { precondition(!state.step()) }
precondition(state.holding && state.lapse == 2)
precondition(!state.presented(first, field: false))
precondition(state.holding && state.lapse == 2)
precondition(!state.presented(first + 1, field: true))
precondition(state.holding)
precondition(state.presented(first, field: true))
precondition(!state.presented(first, field: true))
let second = state.hold()
precondition(second != first)
state.cancel()
precondition(!state.holding && !state.presented(second, field: true))
let third = state.hold()
state.reset()
precondition(!state.presented(third, field: true))
var timed = PanelHandoff()
let token = timed.hold()
for _ in 0..<13 { precondition(!timed.step()) }
precondition(timed.holding && timed.lapse == 13)
precondition(timed.step())
precondition(!timed.holding)
precondition(!timed.step())
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)


    def run_swift(self, program):
        subprocess.run(["swift", "-"], input=program, text=True, check=True)


if __name__ == "__main__":
    unittest.main()
