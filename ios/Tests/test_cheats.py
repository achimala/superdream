"""Exercise CheatCodeParser, CheatStore, GamePlaybackSettings, and AudioSync on macOS."""
from pathlib import Path
import subprocess
import tempfile
import unittest

IOS = Path(__file__).resolve().parents[1]
KEY = "a1" * 20


class CheatsAndPlaybackTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = tempfile.TemporaryDirectory()
        cls.probe = Path(cls.work.name) / "cheat-probe"
        subprocess.run(
            [
                "swiftc",
                "-module-cache-path",
                cls.probe.parent / "modules",
                IOS / "Platform/Engine/Cheats.swift",
                IOS / "Platform/Engine/Playback.swift",
                IOS / "Packages/Emerald/Sources/AudioSync.swift",
                IOS / "Tests/CheatStoreProbe.swift",
                "-o",
                cls.probe,
            ],
            check=True,
        )

    @classmethod
    def tearDownClass(cls):
        cls.work.cleanup()

    def run_probe(self, *args):
        result = subprocess.run([self.probe, *args], text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result.stdout.strip()

    def test_code_parser_normalization_and_validation(self):
        self.assertEqual(self.run_probe("parser"), "parser-ok")

    def test_cheat_store_persistence_toggles_and_safety(self):
        with tempfile.TemporaryDirectory() as directory:
            self.assertEqual(self.run_probe("store", directory, KEY), "store-ok")

    def test_playback_speed_and_audio_sync(self):
        self.assertEqual(self.run_probe("playback"), "playback-ok")


if __name__ == "__main__":
    unittest.main()
