"""Check the actual Emerald language lookup without a cartridge or simulator."""
from pathlib import Path
import subprocess
import tempfile
import unittest

IOS = Path(__file__).resolve().parents[1]
LABELS = IOS / 'Packages/Emerald/Sources/EmeraldLabels.swift'


@unittest.skipUnless(LABELS.exists(), 'Emerald is absent from Classic builds')
class EmeraldLabels(unittest.TestCase):
    def test_preferred_languages(self):
        with tempfile.TemporaryDirectory() as directory:
            main = Path(directory) / 'main.swift'
            binary = Path(directory) / 'labels'
            main.write_text("""
import Foundation

for languages in [["zh-CN"], ["zh-Hans-SG"], ["fr", "zh-Hans", "en"]] {
  let labels = EmeraldLabels.table(for: languages)
  precondition(labels["Talk"] == "对话")
  precondition(labels["Step north"] == "向上走一步")
  precondition(labels["Save"] == "保存")
  precondition(labels["Use"] == "使用")
  precondition(labels["Fight"] == "战斗")
}
for languages in [[], ["en-US", "zh-CN"], ["fr"], ["zh-TW"], ["zh-Hant-HK"]] {
  precondition(EmeraldLabels.table(for: languages).isEmpty)
}
precondition(EmeraldLabels.text("Unknown") == "Unknown")
""", encoding='utf-8')
            subprocess.run(['swiftc', LABELS, main, '-o', binary], check=True)
            subprocess.run([binary], check=True)
