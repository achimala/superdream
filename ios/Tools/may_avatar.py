"""Build a personal May overlay for Enhanced Emerald from a local base.

The generator uses the trainer poses from PR #43 and the local bicycle
geometry. It changes neither the base archive nor any game or save file.
"""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

import prism_pack as pack
from personal_models import REVISION, TOOLS, regular, verify
from prism_pack import require


# Map field graphic IDs to the existing trainer motion curves.
# Rival costumes have independent IDs and take priority over player fallbacks.
MODES = {
    89: 0,
    90: 1,
    91: 63,
    92: 2,
    93: 3,
    105: 0,
    106: 1,
    107: 63,
    108: 2,
    109: 3,
    112: 111,
    138: 137,
    192: 0,
    194: 0,
    "mayPitch": 410,
}
REPLACEMENTS = tuple(f"humans/{graphic}" for graphic in MODES)


def create_layer(base, layer):
    from may_rig import bake, bicycle, pedal_tracks

    pedals = pedal_tracks(base)
    baked = {}
    for graphic, mode in MODES.items():
        folder = layer / "humans" / str(graphic)
        folder.mkdir(parents=True)
        if mode not in baked:
            baked[mode] = bake(mode, pedals)
        part, data, atlas, grip = baked[mode]
        chunks = [dict(part)]
        if mode in (1, 63):
            _, raw, bike = bicycle(base, mode)
            offset = bike["vertex"]
            bike["vertex"] = len(data)
            bike["start"] += len(data) - offset
            data += raw[offset:]
            chunks.append(bike)
        scene = dict(name="May", bytes=len(data), textures=2, chunks=chunks)
        if mode == 410:
            chunks[0]["actor"] = 410
            scene["grip"] = grip
        else:
            scene["graphics"] = graphic
        atlas.save(folder / "t1.png")
        (folder / "scene.bin").write_bytes(data)
        (folder / "scene.json").write_bytes(pack.encode(scene))


def build(args):
    source = regular(args.base, pack.MAX_CONTENT)
    output = args.out
    require(
        output.suffix.lower() in (".dreampack", ".prismpack"), "Choose a .dreampack or .prismpack output"
    )
    require(not os.path.lexists(output), "Choose a new output file")
    require(source.resolve() != output.resolve(), "Do not overwrite the base")
    require(
        args.validator or shutil.which("swiftc"),
        "Install macOS Xcode command line tools for the native artwork check",
    )
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        work = Path(temp)
        base, layer = work / "base", work / "layer"
        print("Validating and extracting the local base…", file=sys.stderr, flush=True)
        meta, original, _ = pack.extract(source, base, expected_sha256=args.sha256)
        require(meta["revision"] == REVISION, "Unsupported base revision")
        inventory = json.loads((TOOLS.parent.parent / "assets/Emerald/inventory.json").read_text())
        require(
            meta["generation"] == inventory["generation"],
            "The base does not match this checkout's supported generation",
        )
        print("Generating original avatar geometry and poses…", file=sys.stderr, flush=True)
        create_layer(base, layer)
        layer_files = pack.scan(layer)
        allowed = set()
        allowed.update(
            f"{name}/{file}" for name in REPLACEMENTS for file in ("scene.json", "scene.bin", "t1.png")
        )
        require(set(layer_files) == allowed, "Unexpected overlay files")
        expected = pack.compose(original, layer_files, (), REPLACEMENTS)
        candidate = work / "may.prismpack"
        info, files, digest = pack.build(
            "overlay", layer, candidate, REVISION, base=base, replace=REPLACEMENTS
        )
        require(
            info["generation"] == pack.identity(REVISION, expected) and files == layer_files,
            "Unexpected overlay composition",
        )
        if output.suffix.lower() == ".dreampack":
            print("Compressing the personal overlay…", file=sys.stderr, flush=True)
            compact = work / "may.dreampack"
            _, _, digest = pack.compact(candidate, compact, ["*.bin"], expected_digest=digest)
            candidate = compact
        checked, observed, checksum = pack.inspect(candidate, base)
        require(
            checked == info and observed == layer_files and checksum == digest,
            "Personal overlay check failed",
        )
        # Apply the verified layer only to our disposable extraction. The user's
        # pack, app, original installation and save are never altered.
        for path in REPLACEMENTS:
            target = base / path
            if target.exists():
                shutil.rmtree(target)
        shutil.copytree(layer, base, dirs_exist_ok=True)
        require(pack.scan(base) == expected, "Assembled tree differs from the overlay")
        print("Checking merged artwork with the native validator…", file=sys.stderr, flush=True)
        if args.validator:
            subprocess.run([args.validator.resolve(), base], check=True)
        else:
            verify(work, base)
        os.link(candidate, output)  # Atomic, no overwrite.
    print(
        json.dumps(
            dict(
                output=str(output),
                bytes=output.stat().st_size,
                sha256=digest,
                base=info["base"],
                generation=info["generation"],
                files=len(files),
            ),
            indent=2,
        )
    )


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--base", type=Path, required=True, help="Your own compatible local base archive")
    cli.add_argument(
        "--out", type=Path, required=True, help="New optional personal archive; never overwrite"
    )
    cli.add_argument("--sha256", help="Optional trusted SHA-256 digest of your local archive")
    cli.add_argument(
        "--validator",
        type=Path,
        help="Previously compiled native checkModels executable from this checkout",
    )
    args = cli.parse_args()
    try:
        build(args)
    except subprocess.CalledProcessError as error:
        cli.error(f"Native artwork validation failed ({error.returncode}). No overlay published.")
    except (ValueError, KeyError, TypeError, OSError, ImportError) as error:
        cli.error(str(error))


if __name__ == "__main__":
    main()
