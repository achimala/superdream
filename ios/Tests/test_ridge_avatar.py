"""Synthetic tests: no game archive, sprite, texture, or ROM is needed."""
import json
from argparse import Namespace
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import subprocess
import sys

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
import ridge_avatar as ridge
from ridge_avatar import FIELD_MODES, build, replace_actor
from ridge_rig import bake


def draw(actor, tex, vertex):
    return dict(actor=actor, tex=tex, vertex=vertex, stride=60,
                poses=1, start=vertex + 60, count=3)


def scene(path, chunks, data):
    path.mkdir()
    (path / "scene.json").write_text(json.dumps(dict(chunks=chunks, bytes=len(data))))
    (path / "scene.bin").write_bytes(data)
    (path / "t1.png").write_bytes(b"synthetic texture sentinel")


class RidgeTest(unittest.TestCase):
    def test_all_generated_modes(self):
        # Fake pedal positions only; no local base data is accessed here.
        pedals = {mode: np.repeat([[[100., 160., 30.], [-100., 160., 30.]]], 19, axis=0)
                  for mode in (1, 63)}
        for mode in [m for m in FIELD_MODES if m not in (191, 193)] + [410]:
            with self.subTest(mode=mode):
                chunk, binary, image, grips = bake(mode, pedals)
                self.assertEqual(len(grips), 19 if mode in (1, 2, 63) else 13)
                self.assertTrue(np.isfinite(grips).all())
                self.assertEqual(chunk["start"], chunk["stride"] * chunk["poses"])
                self.assertEqual(len(binary), chunk["start"] + 4 * chunk["count"])
                indices = np.frombuffer(binary, dtype="<u4", offset=chunk["start"])
                self.assertEqual(len(indices) % 3, 0)
                self.assertLess(indices.max(), chunk["stride"] // 20)
                self.assertEqual(image.size, (512, 512))
                self.assertEqual(image.mode, "RGB")

    def test_actor_splice_preserves_other_bytes(self):
        with tempfile.TemporaryDirectory() as work:
            base, new, out = (Path(work) / name for name in ("base", "new", "out"))
            source = b"A" * 72 + b"B" * 144 + b"C" * 72
            scene(base, [draw(1, 1, 0), draw(8, 2, 72), draw(8, 2, 144), draw(9, 3, 216)], source)
            scene(new, [draw(10, 1, 0)], b"R" * 72)
            replace_actor(base, out, new, 8, 2)
            self.assertEqual((out / "scene.bin").read_bytes(), b"A" * 72 + b"R" * 72 + b"C" * 72)
            self.assertEqual((base / "scene.bin").read_bytes(), source)
            result = json.loads((out / "scene.json").read_text())
            self.assertEqual(result["chunks"], [draw(1, 1, 0), draw(8, 2, 72), draw(9, 3, 144)])
            self.assertEqual((out / "t2.png").read_bytes(), (new / "t1.png").read_bytes())

    def test_rival_fallbacks(self):
        with tempfile.TemporaryDirectory() as work:
            base, layer = Path(work) / "base", Path(work) / "layer"
            (base / "humans").mkdir(parents=True)
            for mode in (0, 1, 63, 2, 3):
                src = base / "humans" / str(mode)
                scene(src, [draw(400 + mode, 1, 0)], bytes([mode]) * 72)
                metadata = src / "scene.json"
                metadata.write_text(json.dumps(dict(json.loads(metadata.read_text()),
                                                    graphics=mode, textures=2)))
            scene(base / "humans/104", [draw(1, 1, 0)], b"dedicated")
            original = ridge.pack.scan(base)
            self.assertEqual(ridge.preserve_rivals(base, layer), set(ridge.pack.scan(layer)))
            for rival, mode in [(100, 0), (101, 1), (102, 63), (103, 2)]:
                slot = layer / "humans" / str(rival)
                self.assertEqual((slot / "scene.bin").read_bytes(), bytes([mode]) * 72)
                model = json.loads((slot / "scene.json").read_text())
                self.assertEqual(model["graphics"], rival)
                self.assertEqual(model["chunks"][0]["actor"], 400 + rival)
            self.assertFalse((layer / "humans/104").exists())
            self.assertEqual(ridge.pack.scan(base), original)

    def test_failed_native_check_never_publishes(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            stock, source, out = root / "stock", root / "base.prismpack", root / "out.prismpack"
            (stock / "humans").mkdir(parents=True)
            for mode in ridge.RIVAL_MODES:
                scene(stock / "humans" / str(mode), [draw(1, 1, 0)], b"dedicated")
            info, _, _ = ridge.pack.build("base", stock, source, ridge.REVISION)
            original = source.read_bytes()
            inventory = root / "assets/Emerald/inventory.json"
            inventory.parent.mkdir(parents=True)
            inventory.write_text(json.dumps(info))

            def synthetic_layer(base, layer, pitch):
                scene(layer, [draw(255, 11, 0)], b"root")
                (layer / "t1.png").rename(layer / "t11.png")
                scene(layer / "rescue", [draw(410, 9, 0)], b"pitch")
                (layer / "rescue/t1.png").rename(layer / "rescue/t9.png")
                (layer / "humans").mkdir()
                for mode in FIELD_MODES:
                    scene(layer / "humans" / str(mode), [draw(1, 1, 0)], b"body")

            validator = Path("/usr/bin/false")
            with patch.object(ridge, "TOOLS", root / "ios/Tools"), \
                    patch.object(ridge, "create_layer", synthetic_layer), \
                    self.assertRaises(subprocess.CalledProcessError) as failed:
                build(Namespace(base=source, out=out, validator=validator, sha256=None))
            self.assertEqual(failed.exception.cmd[0], validator.resolve())
            self.assertEqual(source.read_bytes(), original)
            self.assertFalse(out.exists())

    def test_existing_output_is_never_overwritten(self):
        with tempfile.TemporaryDirectory() as work:
            base, out = (Path(work) / name for name in ("base.dreampack", "existing.dreampack"))
            base.write_bytes(b"not a real archive")
            out.write_bytes(b"existing output")
            with self.assertRaisesRegex(ValueError, "new output"):
                build(Namespace(base=base, out=out, validator=None, sha256=None))
            self.assertEqual(out.read_bytes(), b"existing output")
            self.assertEqual(base.read_bytes(), b"not a real archive")

    def test_shared_texture_is_rejected(self):
        with tempfile.TemporaryDirectory() as work:
            base, new, out = (Path(work) / name for name in ("base", "new", "out"))
            scene(base, [draw(1, 2, 0), draw(8, 2, 72)], b"x" * 144)
            scene(new, [draw(10, 1, 0)], b"y" * 72)
            with self.assertRaisesRegex(ValueError, "shared"):
                replace_actor(base, out, new, 8, 2)
            self.assertFalse(out.exists())


if __name__ == "__main__":
    unittest.main()
