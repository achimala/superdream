"""Exercise the MIT PlatformKit I18n engine directly on macOS via swiftc."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

IOS = Path(__file__).resolve().parents[1]

PROBE = r"""
import Foundation

@main
struct I18nProbe {
  static func fail(_ msg: String) -> Never {
    FileHandle.standardError.write(Data(("FAIL: " + msg + "\n").utf8))
    exit(1)
  }

  static func expect(_ cond: Bool, _ msg: String) {
    if !cond { fail(msg) }
  }

  static func main() {
    let args = CommandLine.arguments
    guard args.count >= 4 else { fail("missing fixture paths") }
    let packURL = URL(fileURLWithPath: args[1])
    let badURL = URL(fileURLWithPath: args[2])
    let hugeURL = URL(fileURLWithPath: args[3])

    // 1. Default English passthrough
    I18n.shared.setLanguage("en")
    expect(I18n.ui("Settings") == "Settings", "English UI passthrough failed")
    expect(I18n.game("emerald", text: "CLOSE") == "CLOSE", "English game passthrough failed")

    // 2. Reject invalid schema cleanly
    do {
      _ = try I18n.shared.importPack(from: badURL)
      fail("invalid schema should have thrown")
    } catch {}

    // 3. Import valid external pack
    let info: I18n.PackInfo
    do {
      info = try I18n.shared.importPack(from: packURL)
    } catch {
      fail("valid pack import threw: \(error)")
    }
    expect(info.code == "zz-Test", "unexpected pack code: \(info.code)")
    expect(info.isExternal, "imported pack must be marked external")

    // 4. Console UI lookup + passthrough fallback
    expect(I18n.ui("Settings") == "设置", "UI translation failed: \(I18n.ui("Settings"))")
    expect(I18n.ui("Untranslated Label") == "Untranslated Label", "UI fallback failed")

    // 5. Curated UI precedence over bulk hashes
    let closeVal = I18n.game("emerald", text: "CLOSE")
    expect(closeVal == "关闭", "curated ui should beat bulk hash, got: \(closeVal)")

    // 6. Case-insensitive {PLAYER} placeholder substitution with word boundaries
    let greet = I18n.game("emerald", paragraph: "Hello JOEY! Welcome to Littleroot.", playerName: "Joey", isGirl: false)
    expect(greet == "你好 Joey！欢迎来到未白镇。", "player placeholder failed, got: \(greet)")

    // 7. Short 1-char player name must not corrupt unrelated letters
    let safeShort = I18n.game("emerald", paragraph: "Hello A! Welcome to Littleroot.", playerName: "A", isGirl: false)
    expect(!safeShort.contains("{PLAYER}"), "short name leaked placeholder: \(safeShort)")

    // 8. Rejected imports (invalid schema or >32 MiB oversized file) must leave active pack unchanged
    do {
      _ = try I18n.shared.importPack(from: badURL)
      fail("invalid schema import should have thrown while pack is active")
    } catch {}
    expect(I18n.shared.activeCode == "zz-Test", "invalid import mutated activeCode: \(I18n.shared.activeCode)")
    expect(I18n.ui("Settings") == "设置", "invalid import broke active pack translations")

    do {
      _ = try I18n.shared.importPack(from: hugeURL)
      fail("oversized (>32 MiB) import should have thrown")
    } catch {}
    expect(I18n.shared.activeCode == "zz-Test", "oversized import mutated activeCode: \(I18n.shared.activeCode)")
    expect(I18n.ui("Settings") == "设置", "oversized import broke active pack translations")

    // 9. Clean up external pack
    I18n.shared.removeExternalPack("zz-Test")
    I18n.shared.setLanguage("en")
    expect(I18n.ui("Settings") == "Settings", "reset to English failed")
    print("OK")
  }
}
"""


class I18nEngineTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = tempfile.TemporaryDirectory()
        root = Path(cls.work.name)
        probe_src = root / "I18nProbe.swift"
        probe_src.write_text(PROBE, encoding="utf-8")
        cls.probe = root / "i18n_probe"
        subprocess.run(
            [
                "swiftc",
                "-module-cache-path",
                str(root / "modules"),
                str(IOS / "Platform/Engine/I18n.swift"),
                str(probe_src),
                "-o",
                str(cls.probe),
            ],
            check=True,
        )

    @classmethod
    def tearDownClass(cls):
        cls.work.cleanup()

    def test_import_lookup_precedence_and_player_placeholder(self):
        with tempfile.TemporaryDirectory() as td:
            pack_path = Path(td) / "zz-Test.json"
            bad_path = Path(td) / "bad.json"
            def fnv1a64(text: str) -> str:
                h = 0xCBF29CE484222325
                for b in text.encode("utf-8"):
                    h ^= b
                    h = (h * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
                return f"{h:016x}"

            pack = {
                "schema": 1,
                "code": "zz-Test",
                "nativeName": "Test Pack",
                "englishName": "Test Pack",
                "isCJK": True,
                "ui": {"Settings": "设置"},
                "games": {
                    "emerald": {
                        "ui": {"CLOSE": "关闭"},
                        "hashes": {
                            fnv1a64("close"): "近",
                            fnv1a64("hello {player}! welcome to littleroot."): "你好 {PLAYER}！欢迎来到未白镇。",
                        },
                    }
                },
            }
            pack_path.write_text(json.dumps(pack, ensure_ascii=False), encoding="utf-8")
            bad_path.write_text(json.dumps({"schema": 99}), encoding="utf-8")
            huge_path = Path(td) / "huge.json"
            with open(huge_path, "wb") as fp:
                fp.truncate((32 << 20) + 16)

            res = subprocess.run(
                [str(self.probe), str(pack_path), str(bad_path), str(huge_path)],
                text=True,
                capture_output=True,
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            self.assertEqual(res.stdout.strip(), "OK")


if __name__ == "__main__":
    unittest.main()
