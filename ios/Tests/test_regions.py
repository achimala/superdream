"""Run with python3 -B ios/Tests/test_regions.py [path-to-English-Emerald]."""

import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
import regions
import region_preview as preview
from build_region_check import build, profiles
from region_symbols import translate

ROM = Path(sys.argv.pop()) if __name__ == "__main__" and len(sys.argv) == 2 and not sys.argv[-1].startswith("-") else None


class RegionTests(unittest.TestCase):
    def test_edition_tables(self):
        releases = profiles()
        html = build()
        self.assertNotIn("__METADATA__", html)
        self.assertIn("default-src 'none'", html)
        # Independent task addresses include the Thumb flag.
        anchors = {"BPED": (0x08085e79, 0x08098171, 0x0809fa51),
                   "BPEF": (0x08085e6d, 0x08098165, 0x0809fa49),
                   "BPEI": (0x08085e71, 0x08098169, 0x0809fa49),
                   "BPES": (0x08085e71, 0x08098169, 0x0809fa49)}
        for code, expected in anchors.items():
            with self.subTest(code=code):
                table = preview.load(code)
                sha, *offsets = releases[code]
                self.assertIn(sha, html)
                self.assertEqual([table[a] for a in (0x08486578, 0x083185c8, 0x0831977c)],
                                 [regions.BASE + x for x in offsets])
                self.assertEqual(tuple(table[a] for a in (0x08085e5d, 0x08098155, 0x0809fa35)),
                                 expected)
                self.assertTrue(all(regions.BASE <= x < 0x09000000
                                    for pair in table.items() for x in pair))
                if code in ("BPED", "BPEF"):
                    for start, end in [(0x08274320, 0x082745a0), (0x0827e38d, 0x0827e3c2),
                                       (0x085e9b96, 0x085e9bb5), (0x085cc834, 0x085cc980)]:
                        self.assertLess(table[start], table[end])
                    self.assertNotEqual(table[0x085e9bb5] - table[0x085e9b96], 31)

    def test_reject_modified_and_unsupported(self):
        for code in ("BPEE", "BPEJ", "BPED", "BPEF", "BPES", "BPEI"):
            data = bytearray(1 << 24)
            data[0xac:0xb0] = code.encode()
            with self.assertRaises(ValueError):
                preview.mapping(code, data)

    def test_preview_rewrites_only_literals(self):
        table = {0x08000123: 0x0800045e}
        text = '0x0800_0123+i "0x08000123" /* 0x08000123 */ // 0x08000123'
        self.assertEqual(preview.rewrite(text, table),
                         '(0x0800045e)+i "0x08000123" /* 0x08000123 */ // 0x08000123')
        # Adjacent odd script data must never inherit a Thumb bit.
        self.assertEqual(translate({0x08080301, 0x08280301}, {
            0x08080300: 0x08080310, 0x08280300: 0x08280400}), {0x08080301: 0x08080311})

    def test_bracketed_callbacks(self):
        candidates = {"08001001": "08001011", "08001101": "08001111",
                      "08001201": "08001221", "08002201": "08002221"}
        table = {}
        preview.supplement(table, candidates, {0x08001021, 0x08001022, 0x08001121, 0x08001221})
        self.assertEqual(table[0x08001021], 0x08001031)
        for key in (0x08001022, 0x08001121, 0x08001221):
            self.assertNotIn(key, table)
        with self.assertRaises(ValueError):
            preview.supplement({0x08001001: 0x08001021}, candidates, set())

    def test_callback_relocation(self):
        data = bytearray(4096)
        # Synthetic PUSH, BL and literal pool. Relocation changes both offsets.
        def put(slot, offset, delta):
            struct.pack_into("<I", data, slot, regions.BASE + offset + 1)
            struct.pack_into("<HHHHI", data, offset, 0xb510, 0xf001, 0xf800 + delta,
                             0x4770, regions.BASE + delta)

        put(0, 1024, 1)
        original = regions.fingerprints(data)
        self.assertEqual(list(original.values()), ["0x08000401"])
        put(0, 2048, 23)
        self.assertEqual(regions.fingerprints(data), {next(iter(original)): "0x08000801"})
        put(4, 1024, 1)
        self.assertEqual(regions.fingerprints(data), {})
        data[1025] = 0
        self.assertEqual(len(regions.fingerprints(data)), 1)

    @unittest.skipUnless(ROM, "requires a local English reference")
    def test_english(self):
        data = ROM.read_bytes()
        reference = json.loads((regions.HERE / "region_reference.json").read_text())
        report = regions.inspect(data, reference)
        self.assertEqual(report["mapsChecked"], 518)
        self.assertEqual(report["gridsChecked"], 441)
        self.assertTrue(report["sameMapLayoutIDs"])
        self.assertFalse(report["changedGrids"])
        self.assertEqual(len(report["terrain"]), 28)
        self.assertEqual(set(report["terrain"].values()), {"same"})
        self.assertEqual(report["callbackCandidateCount"], report["callbackReferenceCount"])
        self.assertEqual(report["callbackCandidates"]["0x08085e5d"], "0x08085e5d")
        self.assertTrue(all(k == v for k, v in report["callbackCandidates"].items()))

    @unittest.skipUnless(ROM, "requires a local English reference")
    def test_shifted_tables_and_moves(self):
        # Compile the production enum on its own without depending on Metal.
        source = (regions.EMERALD / "Sources/BattleBeat.swift").read_text()
        enum = source[source.index("  enum Move:"):source.index("  let move: Move\n")]
        with tempfile.TemporaryDirectory() as tmp:
            main = Path(tmp) / "main.swift"
            main.write_text("import Foundation\n" + enum + CHECKS)
            binary = Path(tmp) / "checks"
            subprocess.run(["swiftc", "-D", "EMERALD_PACKAGE", "-module-cache-path", tmp + "/cache",
                            *(regions.EMERALD / (name + ".swift") for name in ("Cartridge", "Terrain", "Rules")),
                            main, "-o", binary], check=True)
            subprocess.run([binary], input=ROM.read_bytes(), check=True)


CHECKS = r"""
let original = FileHandle.standardInput.readDataToEndOfFile()
let english = try TerrainCartridge(original)
let region = english.region
precondition(region.code == "BPEE")
var data = original
func write(_ location: Int, _ offset: Int) {
    var value = UInt32(offset + 0x08000000).littleEndian
    withUnsafeBytes(of: &value) { data.replaceSubrange(location..<location+4, with: $0) }
}
func relocate(_ start: Int, _ size: Int, _ target: Int) {
    data.replaceSubrange(target..<target+size, with: original[start..<start+size])
    data.resetBytes(in: start..<start+size)
}
func resolve() throws -> EmeraldLayout {
    try EmeraldLayout.resolve(data, code: "TEST", groups: 0xf00000, species: 0xe80000, moves: 0xe90000)
}
relocate(region.groups, 34*4, 0xf00000)
relocate(region.layouts, 441*4, 0xf10000)
write(0x144, 0xe80000)
write(0x148, 0xe90000)
let shifted = try resolve()
precondition(shifted.layouts == 0xf10000 && shifted.banks == region.banks)
precondition((try? TerrainCartridge(data)) == nil)
data[0xaf] = 0x53
precondition((try? TerrainCartridge(data)) == nil)
data.replaceSubrange(region.layouts..<region.layouts+441*4,
                     with: original[region.layouts..<region.layouts+441*4])
precondition((try? resolve()) == nil)
write(0x144, 0x3185c8)
precondition((try? resolve()) == nil)
precondition(Move.cartridge(0) == nil && Move.cartridge(355) == nil && Move.cartridge(-1) == nil)
var seen = Set<Move>()
for i in 1...354 {
    let start = 0x31977c + 13*i
    let label = original[start..<start+13].prefix { $0 != 255 }.map { byte -> String in
        switch byte {
        case 187...212: return String(UnicodeScalar(byte - 187 + 65))
        case 161...170: return String(byte - 161)
        default: return " "
        }
    }.joined()
    guard let move = Move.cartridge(Int32(i)), Move.printed(label[...]) == move,
          seen.insert(move).inserted else { fatalError("Move ID mismatch at \(i)") }
}
precondition(seen.count == Move.allCases.count)
"""

if __name__ == "__main__":
    unittest.main()
