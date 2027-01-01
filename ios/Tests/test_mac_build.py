"""Exercise the generator and bundle checks without Xcode or a cartridge."""
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

IOS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(IOS / "Console"))
import build


class MacBuild(unittest.TestCase):
    def test_catalyst_is_opt_in(self):
        phone = build.spec(classic=True)["targets"][build.CLASSIC]["settings"]["base"]
        self.assertNotIn("SUPPORTS_MACCATALYST", phone)
        self.assertEqual(phone["TARGETED_DEVICE_FAMILY"], "1")
        self.assertEqual(phone["CONSOLE_PLATFORM"], "$(PLATFORM_NAME)")

        targets = build.spec(catalyst=True)["targets"]
        for name, target in targets.items():
            settings = target["settings"]["base"]
            with self.subTest(target=name):
                self.assertTrue(settings["SUPPORTS_MACCATALYST"])
                self.assertEqual(settings["CONSOLE_PLATFORM[sdk=macosx*]"], "maccatalyst")
                if target["type"] == "application":
                    self.assertTrue(settings["ENABLE_APP_SANDBOX[sdk=macosx*]"])

    def test_bundle_layouts(self):
        for mac in (False, True):
            with self.subTest(mac=mac), tempfile.TemporaryDirectory() as tmp:
                app = Path(tmp) / (build.CLASSIC + ".app")
                resources = app / "Contents/Resources" if mac else app
                binary = app / "Contents/MacOS" if mac else app
                binary.mkdir(parents=True)
                (binary / app.stem).write_bytes(b"test")
                shutil.copytree(IOS / "Console/Hardware", resources / "Hardware")
                shader = resources / "default.metallib"
                shader.touch()
                build.product(app)
                extra = resources / "extra.bin"
                extra.touch()
                with self.assertRaisesRegex(ValueError, "unexpected application payload"):
                    build.product(app)
                extra.unlink()
                shader.unlink()
                with self.assertRaisesRegex(ValueError, "missing compiled shader"):
                    build.product(app)
