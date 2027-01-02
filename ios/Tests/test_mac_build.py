"""Check generated settings, bundle layouts and the Catalyst artwork lookup."""
from pathlib import Path
import platform
import plistlib
import shutil
import subprocess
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

    @unittest.skipUnless(sys.platform == "darwin" and platform.machine() == "arm64",
                         "requires the Apple silicon Mac Catalyst SDK")
    def test_catalyst_library_artwork(self):
        # Exercise the production property in a real bundle, without the emulator or a ROM.
        library = (IOS / "Console/Library/Library.swift").read_text()
        start = library.index("static let hardware =")
        lookup = library[start:library.index("#else", start)]
        sdk = Path(subprocess.check_output(
            ["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip())
        support = sdk / "System/iOSSupport"
        with tempfile.TemporaryDirectory() as tmp:
            contents = Path(tmp) / "Artwork.app/Contents"
            exe = contents / "MacOS/Artwork"
            exe.parent.mkdir(parents=True)
            shutil.copytree(IOS / "Console/Hardware", contents / "Resources/Hardware")
            info = dict(CFBundleExecutable=exe.name, CFBundlePackageType="APPL",
                        CFBundleIdentifier="local.superdream.artwork-test")
            (contents / "Info.plist").write_bytes(plistlib.dumps(info))
            source = Path(tmp) / "main.swift"
            source.write_text("import Foundation\nenum Library {\n" + lookup + """
}
for path in ["deck/deck.json", "shelf/stills.bin"] {
  let url = Library.hardware.appendingPathComponent(path)
  guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), !data.isEmpty else {
    print("Missing or empty artwork at " + url.path)
    exit(1)
  }
}
""")
            subprocess.run([
                "xcrun", "swiftc", "-sdk", sdk, "-target", "arm64-apple-ios18.0-macabi",
                "-F", support / "System/Library/Frameworks", "-I", support / "usr/include",
                "-L", support / "usr/lib", source, "-o", exe,
            ], check=True)
            subprocess.run([exe], check=True)
