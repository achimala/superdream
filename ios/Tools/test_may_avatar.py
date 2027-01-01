"""Synthetic fixture tests. No personal pack, game or save required."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

import numpy as np

from may_avatar import create_layer


class MayTest(unittest.TestCase):
    def test_field_and_throw(self):
        with tempfile.TemporaryDirectory() as work:
            base, out = (Path(work) / name for name in ("base", "out"))
            points = np.zeros((19, 3, 10), dtype="<i2")
            points[:, :, :3] = [[-100, 160, 30], [100, 160, 30], [0, 500, 0]]
            raw = points.tobytes() + np.array([0, 1, 2], dtype="<u4").tobytes()
            bike = dict(tex=0, actor=1, poses=19, stride=60, vertex=0, start=points.nbytes, count=3)
            for slot in ("90", "91"):
                folder = base / "humans" / slot
                folder.mkdir(parents=True)
                (folder / "scene.json").write_text(json.dumps(dict(bytes=len(raw), chunks=[bike])))
                (folder / "scene.bin").write_bytes(raw)
            create_layer(base, out)
            slots = [*range(89, 94), *range(105, 110), 112, 138, 192, 194, "mayPitch"]
            self.assertEqual({p.name for p in (out / "humans").iterdir()}, set(map(str, slots)))
            for slot in slots:
                folder = out / "humans" / str(slot)
                scene = json.loads((folder / "scene.json").read_text())
                binary = (folder / "scene.bin").read_bytes()
                self.assertEqual(scene["bytes"], len(binary))
                part = scene["chunks"][0]
                self.assertEqual(part["start"], part["stride"] * part["poses"])
                indices = np.frombuffer(binary, "<u4", part["count"], part["start"])
                self.assertEqual(len(indices) % 3, 0)
                self.assertLess(indices.max(), part["stride"] // 20)
                if slot == "mayPitch":
                    self.assertEqual(part["actor"], 410)
                    self.assertEqual(part["poses"], 13)
                    self.assertEqual(np.shape(scene["grip"]), (13, 3))
                    self.assertTrue(np.isfinite(scene["grip"]).all())
                else:
                    self.assertEqual(scene["graphics"], slot)
                    self.assertEqual(part["actor"], 1)
                if slot in (90, 91, 106, 107):
                    self.assertEqual(binary[scene["chunks"][1]["vertex"]:], raw)
                else:
                    self.assertEqual(len(scene["chunks"]), 1)

    def test_female_player(self):
        path = Path(__file__).parents[1] / "Packages/Emerald/Sources/HumanCatalog.swift"
        source = path.read_text()
        start = source.index("  static func femalePlayer(")
        function = source[start:source.index("\n  }", start) + 4]
        program = """
        struct GameReadPort {
          var advanced = true, crc32: UInt32 = 0x1f1c08fb, address: UInt32 = 0x02001000
          var gender: UInt8 = 1
          func word(_ p: UInt32) -> UInt32 { precondition(p == 0x03005d90); return address }
          func byte(_ p: UInt32) -> UInt8 { precondition(p == 0x02001008); return gender }
        }
        enum Fixture {
        """ + function + """
        }
        precondition(Fixture.femalePlayer(.init()))
        precondition(!Fixture.femalePlayer(.init(gender: 0)))
        precondition(!Fixture.femalePlayer(.init(gender: 2)))
        precondition(!Fixture.femalePlayer(.init(advanced: false)))
        precondition(!Fixture.femalePlayer(.init(crc32: 0)))
        for probe: UInt32 in [0, 0x02001001, 0x0203fffc, 0xffffffff] {
          precondition(!Fixture.femalePlayer(.init(address: probe)))
        }
        """
        subprocess.run(["swift", "-"], input=program, text=True, check=True)


if __name__ == "__main__":
    unittest.main()
