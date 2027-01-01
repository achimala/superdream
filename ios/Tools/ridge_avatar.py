"""Build an optional personal Emerald avatar overlay, entirely from local inputs.

The character is procedural. This tool neither fetches nor embeds game assets.
The base archive is required only at runtime to preserve linked scene geometry.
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

FIELD_MODES = (0, 1, 2, 3, 63, 111, 137, 191, 193)
# HumanCatalog shares these player slots when a base has no male rival.
RIVAL_MODES = {100: 0, 101: 1, 102: 63, 103: 2, 104: 3}


def preserve_rivals(base, layer):
    """Give each missing rival slot the costume it resolved to before Ridge."""
    paths = set()
    for rival, mode in RIVAL_MODES.items():
        name = f"humans/{rival}"
        if (base / name / "scene.json").exists():
            continue
        src = base / "humans" / str(mode)
        scene = json.loads((src / "scene.json").read_text())
        require(scene["graphics"] == mode, "Unexpected fallback graphics")
        scene["graphics"] = rival
        for chunk in scene["chunks"]:
            require(chunk["actor"] in (1, 400 + mode), "Unexpected fallback actor")
            if chunk["actor"] != 1:
                chunk["actor"] = 400 + rival
        dest = layer / name
        dest.mkdir(parents=True)
        (dest / "scene.json").write_bytes(pack.encode(scene))
        paths.add(f"{name}/scene.json")
        for file in ["scene.bin", *(f"t{i}.png" for i in range(1, scene["textures"]))]:
            shutil.copyfile(src / file, dest / file)
            paths.add(f"{name}/{file}")
    return paths


def replace_actor(base, dest, new, actor, texture, *, grip=None):
    """Splice one new actor into a local scene, preserving every other byte.

    Compatible shared scenes have a contiguous actor span and a dedicated
    texture slot. Fail rather than accidentally alter an unrelated model.
    """
    scene = json.loads((base / "scene.json").read_text())
    produced = json.loads((new / "scene.json").read_text())
    draws = [c for c in scene["chunks"] if c["actor"] == actor]
    require(draws and len(produced["chunks"]) == 1, f"Missing actor {actor}")
    require(all(c["actor"] == actor for c in scene["chunks"] if c["tex"] == texture),
            f"Texture slot {texture} is shared")
    require(any(c["tex"] == texture for c in draws), f"Missing texture slot {texture}")
    start = draws[0]["vertex"]
    end = draws[-1]["start"] + 4 * draws[-1]["count"]
    require(0 <= start < end <= scene["bytes"] == (base / "scene.bin").stat().st_size,
            "Unsupported shared-scene geometry")
    cursor = start
    for c in draws:
        require(c.get("skin") is None and c["vertex"] == cursor and
                c["start"] == cursor + c["stride"] * c["poses"], "Noncontiguous actor geometry")
        cursor = c["start"] + 4 * c["count"]
    require(cursor == end, "Noncontiguous actor geometry")
    chunk = produced["chunks"][0]
    size = (new / "scene.bin").stat().st_size
    require(chunk["vertex"] == 0 and chunk["start"] + chunk["count"] * 4 == size,
            "Invalid generated actor")
    chunk.update(actor=actor, vertex=start, start=chunk["start"] + start, tex=texture)
    delta = size - (end - start)
    chunks = []
    for c in scene["chunks"]:
        if c["actor"] == actor:
            if c is draws[0]:
                chunks.append(chunk)
            continue
        for k in ("vertex", "start", "skin"):
            if k in c:
                require(not start <= c[k] < end, "Other actor shares replacement bytes")
                if c[k] >= end:
                    c[k] += delta
        chunks.append(c)
    scene.update(chunks=chunks, bytes=scene["bytes"] + delta)
    if grip is not None:
        scene["grip"] = grip
    dest.mkdir(parents=True, exist_ok=True)
    (dest / "scene.json").write_bytes(pack.encode(scene))
    with (base / "scene.bin").open("rb") as src, (dest / "scene.bin").open("xb") as out:
        remaining = start
        while remaining:
            block = src.read(min(remaining, 1 << 20))
            require(block, "Truncated local scene")
            out.write(block)
            remaining -= len(block)
        with (new / "scene.bin").open("rb") as model:
            shutil.copyfileobj(model, out)
        src.seek(end)
        shutil.copyfileobj(src, out)
    require((dest / "scene.bin").stat().st_size == scene["bytes"], "Incorrect scene length")
    shutil.copyfile(new / "t1.png", dest / f"t{texture}.png")


def create_layer(base, layer, pitch):
    """Create all slots; game source bytes stay in the local working tree."""
    from ridge_rig import field, pedal_tracks

    pedals = pedal_tracks(base)
    for mode in FIELD_MODES:
        if mode in (191, 193):
            # The stock Enhanced renderer lacks dedicated model animations for
            # these modes. Keep the same outfit with a generic walking pose.
            src = layer / "humans/0"
            dest = layer / "humans" / str(mode)
            dest.mkdir(parents=True)
            for name in ("scene.bin", "t1.png"):
                shutil.copyfile(src / name, dest / name)
            scene = json.loads((src / "scene.json").read_text())
            (dest / "scene.json").write_bytes(pack.encode(dict(scene, graphics=mode)))
        else:
            field(mode, base, layer, pitch, pedals)
    field(410, base, layer, pitch, pedals)
    replace_actor(base, layer, layer / "humans/0", 255, 11)
    replace_actor(base / "rescue", layer / "rescue", pitch, 410, 9,
                  grip=json.loads((pitch / "grip.json").read_text()))


def build(args):
    source = regular(args.base, pack.MAX_CONTENT)
    output = args.out
    require(output.suffix.lower() in (".dreampack", ".prismpack"), "Choose a .dreampack or .prismpack output")
    require(not os.path.lexists(output), "Choose a new output file")
    require(source.resolve() != output.resolve(), "Do not overwrite the base")
    require(args.validator or shutil.which("swiftc"), "Install macOS Xcode command line tools for the native artwork check")
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        work = Path(temp)
        base, layer, pitch = (work / name for name in ("base", "layer", "pitch"))
        print("Validating and extracting the local base…", file=sys.stderr, flush=True)
        meta, original, _ = pack.extract(source, base, expected_sha256=args.sha256)
        require(meta["revision"] == REVISION, "Unsupported base revision")
        inventory = json.loads((TOOLS.parent.parent / "assets/Emerald/inventory.json").read_text())
        require(meta["generation"] == inventory["generation"], "The base does not match this checkout's supported generation")
        print("Generating original avatar geometry and poses…", file=sys.stderr, flush=True)
        create_layer(base, layer, pitch)
        rival_files = preserve_rivals(base, layer)
        replacements = [f"humans/{mode}" for mode in FIELD_MODES]
        layer_files = pack.scan(layer)
        allowed = {"scene.json", "scene.bin", "t11.png", "rescue/scene.json", "rescue/scene.bin", "rescue/t9.png"}
        allowed.update(f"{name}/{file}" for name in replacements for file in ("scene.json", "scene.bin", "t1.png"))
        require(set(layer_files) == allowed | rival_files, "Unexpected overlay files")
        expected = pack.compose(original, layer_files, (), replacements)
        candidate = work / "ridge.prismpack"
        info, files, digest = pack.build("overlay", layer, candidate, REVISION,
                                         base=base, replace=replacements)
        require(info["generation"] == pack.identity(REVISION, expected) and files == layer_files,
                "Unexpected overlay composition")
        if output.suffix.lower() == ".dreampack":
            print("Compressing the personal overlay…", file=sys.stderr, flush=True)
            compact = work / "ridge.dreampack"
            _, _, digest = pack.compact(candidate, compact, ["*.bin"], expected_digest=digest)
            candidate = compact
        checked, observed, checksum = pack.inspect(candidate, base)
        require(checked == info and observed == layer_files and checksum == digest, "Personal overlay check failed")
        # Apply the verified layer only to our disposable extraction. The user's
        # pack, app, original installation and save are never altered.
        for path in replacements:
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
    print(json.dumps(dict(output=str(output), bytes=output.stat().st_size, sha256=digest,
                          base=info["base"], generation=info["generation"], files=len(files)), indent=2))


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--base", type=Path, required=True, help="Your own compatible local base archive")
    cli.add_argument("--out", type=Path, required=True, help="New optional personal archive; never overwrite")
    cli.add_argument("--sha256", help="Optional trusted SHA-256 digest of your local archive")
    cli.add_argument("--validator", type=Path, help="Previously compiled native checkModels executable from this checkout")
    args = cli.parse_args()
    try:
        build(args)
    except subprocess.CalledProcessError as error:
        cli.error(f"Native artwork validation failed ({error.returncode}). No overlay published.")
    except (ValueError, KeyError, TypeError, OSError, ImportError) as error:
        cli.error(str(error))


if __name__ == "__main__":
    main()
