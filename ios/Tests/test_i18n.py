"""The app's own text in other languages."""
import json
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
PACKS = ROOT / "ios/Console/Localization"
TEXT = r'"((?:[^"\\]|\\.)*)"'
PROBE = r"""
import Foundation
let work = URL(fileURLWithPath: CommandLine.arguments[1])
func file(_ name: String, _ body: String) throws -> URL {
  let url = work.appendingPathComponent(name)
  try Data(body.utf8).write(to: url)
  return url
}
func rejected(_ name: String, _ body: String) throws -> Bool {
  let url = try file(name, body)
  return (try? I18n.shared.importPack(from: url)) == nil
}
// The test starts this with English first and Chinese second on the device.
precondition(I18n.shared.selectedCode == "auto" && I18n.ui("Done") == "Done")
let broken = try rejected("bad.json", "{")
let newer = try rejected("new.json", #"{"schema":9,"code":"qa","nativeName":"x","ui":{}}"#)
precondition(broken && newer)
for code in ["../x", "", "en", "auto", "template"] {
  let bad = try rejected("code.json", #"{"schema":1,"code":"\#(code)","nativeName":"x","ui":{}}"#)
  precondition(bad, code)
}
let good = try file("good.json", #"{"schema":1,"code":"zh-Hans","nativeName":"Mine","ui":{"Done":"OK!","Remove %@":"%@ gone","%@ of %@":"%s %n %@","Preview %@":"100% %@"}}"#)
let mine = try I18n.shared.importPack(from: good)
precondition(mine.code == "zh-Hans")
precondition(I18n.shared.selectedCode == "zh-Hans")
precondition(I18n.ui("Done") == "OK!" && I18n.ui("Not in the pack") == "Not in the pack")
precondition(I18n.format("Remove %@", "%@ %s") == "%@ %s gone")
precondition(I18n.format("Preview %@", "A") == "100% A")
precondition(I18n.format("%@ of %@", "1", "2") == "1 of 2")
I18n.shared.setLanguage("auto")
precondition(I18n.ui("Done") == "Done")
I18n.shared.setLanguage("zh-Hans")
try I18n.shared.removePack("zh-Hans")
precondition(I18n.ui("Done") == "Done" && I18n.shared.selectedCode == "auto")
precondition(I18n.shared.availablePacks.map(\.code) == ["en"])
// Preferences ignore the temporary home folder.
UserDefaults.standard.removeObject(forKey: "appLanguage")
print("ok")
"""


def calls(source):
    """Yield the function and the arguments of each I18n.ui and I18n.format call."""
    for match in re.finditer(r"I18n\.(ui|format)\(", source):
        depth, quoted, end = 1, False, match.end()
        while depth:
            char = source[end]
            if quoted and char == "\\":
                end += 1
            elif char == '"':
                quoted = not quoted
            elif not quoted:
                depth += {"(": 1, ")": -1}.get(char, 0)
            end += 1
        yield match[1], source[match.end():end - 1]


class Localization(unittest.TestCase):
    def setUp(self):
        self.packs = {
            path.stem: json.loads(path.read_text(encoding="utf-8")) for path in PACKS.glob("*.json")}
        self.assertTrue(self.packs)

    def test_packs_keep_the_slots_of_each_label(self):
        for code, pack in self.packs.items():
            self.assertEqual((pack["schema"], pack["code"]), (1, code))
            for key, value in pack["ui"].items():
                self.assertTrue(value, (code, key))
                self.assertEqual(key.count("%@"), value.count("%@"), (code, key))

    def test_packs_translate_every_label(self):
        wanted = set()
        for folder in ("Console", "Platform"):
            for path in (ROOT / "ios" / folder).rglob("*.swift"):
                for name, arguments in calls(path.read_text(encoding="utf-8")):
                    texts = re.findall(TEXT, arguments)
                    wanted.update(texts[:1] if name == "format" else texts)
        # Messages of these errors are translated where they are shown.
        for name in ("Console/ContentStore", "Console/PackDownload", "Console/Library/Library",
                     "Console/Library/SaveBackup", "Platform/Engine/I18n"):
            source = (ROOT / "ios" / (name + ".swift")).read_text(encoding="utf-8")
            body = source.split("var errorDescription", 1)[1]
            wanted.update(re.findall(TEXT, re.split(r"\n {4,6}\}\n {2,4}\}", body)[0]))
        self.assertGreater(len(wanted), 150)
        for code, pack in self.packs.items():
            self.assertEqual(wanted - pack["ui"].keys(), set(), code)

    def test_exported_projects_include_the_packs(self):
        with tempfile.TemporaryDirectory() as temp:
            out = Path(temp) / "ios"
            subprocess.run(
                ["python3", "-B", ROOT / "ios/Console/build.py", "--classic", "--export", out],
                check=True, capture_output=True)
            copied = {path.name: path.read_bytes() for path in (out / "Console/Localization").iterdir()}
            self.assertEqual(copied, {path.name: path.read_bytes() for path in PACKS.glob("*.json")})

    def test_import_select_and_format(self):
        with tempfile.TemporaryDirectory() as temp:
            work = Path(temp)
            (work / "main.swift").write_text(PROBE)
            subprocess.run(
                ["xcrun", "swiftc", "-module-cache-path", work / "cache",
                 ROOT / "ios/Platform/Engine/I18n.swift", work / "main.swift", "-o", work / "probe"],
                check=True)
            result = subprocess.run(
                [work / "probe", work, "-appLanguage", "auto",
                 "-AppleLanguages", "(en-US, zh-Hans-CN)"],
                capture_output=True, text=True,
                env={"HOME": temp, "CFFIXED_USER_HOME": temp})
            self.assertEqual(result.stdout.strip(), "ok", result.stderr)


if __name__ == "__main__":
    unittest.main()
