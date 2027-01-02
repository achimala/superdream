"""Build just the arm64 glTF mesh decoder and its C bridge with Apple Clang."""

import argparse
import subprocess
import tarfile
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
from pathlib import Path, PurePosixPath
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
BRIDGE = ROOT / "ios/Import/GLB/DracoBridge.cpp"
CACHE = ROOT / ".local/draco"
VERSION = "1.5.9"
URL = f"https://codeload.github.com/google/draco/tar.gz/refs/tags/{VERSION}"
DIGEST = "5b84e0e212ccc7b03ace681760a65a66fe2481a5f54df65154cfc8f0cbb87148"
TARGETS = {
    "macosx": "arm64-apple-macosx13.0",
    "maccatalyst": "arm64-apple-ios18.0-macabi",
    "iphoneos": "arm64-apple-ios18.0",
    "iphonesimulator": "arm64-apple-ios18.0-simulator",
}

# DRACO_GLTF_BITSTREAM in cmake/draco_options.cmake. No encoders, transcoders,
# file loaders, point cloud codecs, test assets, submodules or build scripts.
FEATURES = """#pragma once
#define DRACO_MESH_COMPRESSION_SUPPORTED
#define DRACO_NORMAL_ENCODING_SUPPORTED
#define DRACO_STANDARD_EDGEBREAKER_SUPPORTED
"""
UNITS = [
    "attributes/attribute_octahedron_transform",
    "attributes/attribute_quantization_transform",
    "attributes/attribute_transform",
    "attributes/geometry_attribute",
    "attributes/point_attribute",
    "compression/attributes/attributes_decoder",
    "compression/attributes/sequential_attribute_decoder",
    "compression/attributes/sequential_attribute_decoders_controller",
    "compression/attributes/sequential_integer_attribute_decoder",
    "compression/attributes/sequential_normal_attribute_decoder",
    "compression/attributes/sequential_quantization_attribute_decoder",
    "compression/bit_coders/rans_bit_decoder",
    "compression/decode",
    "compression/entropy/symbol_decoding",
    "compression/mesh/mesh_decoder",
    "compression/mesh/mesh_edgebreaker_decoder",
    "compression/mesh/mesh_edgebreaker_decoder_impl",
    "compression/mesh/mesh_sequential_decoder",
    "compression/point_cloud/point_cloud_decoder",
    "core/bit_utils",
    "core/data_buffer",
    "core/decoder_buffer",
    "core/draco_types",
    "core/options",
    "core/quantization_utils",
    "mesh/corner_table",
    "mesh/mesh",
    "mesh/mesh_attribute_corner_table",
    "metadata/geometry_metadata",
    "metadata/metadata",
    "metadata/metadata_decoder",
    "point_cloud/point_cloud",
]


def digest(path):
    result = sha256()
    with path.open("rb") as handle:
        for data in iter(lambda: handle.read(1 << 20), b""):
            result.update(data)
    return result.hexdigest()


def release(work):
    archive = CACHE / f"draco-{VERSION}.tgz"
    if not archive.exists():
        incoming = work / "download"
        subprocess.run(
            [
                "/usr/bin/curl",
                "--proto",
                "=https",
                "--proto-redir",
                "=https",
                "--fail",
                "--silent",
                "--show-error",
                "--location",
                "--retry",
                "2",
                "--max-time",
                "180",
                "--max-filesize",
                str(64 << 20),
                "--output",
                incoming,
                URL,
            ],
            check=True,
        )
        if digest(incoming) != DIGEST:
            raise SystemExit("Downloaded Draco archive failed SHA-256 verification")
        incoming.replace(archive)
    elif digest(archive) != DIGEST:
        raise SystemExit(f"Draco checksum mismatch. Remove {archive} to retry.")
    return archive


def sources(archive, work):
    base = work / "draco"
    units = [f"{name}.cc" for name in UNITS]
    prefix = f"draco-{VERSION}/src/draco/"
    with tarfile.open(archive, "r|gz") as tar:
        for entry in tar:
            if not entry.isfile() or not entry.name.startswith(prefix):
                continue
            name = entry.name[len(prefix) :]
            path = PurePosixPath(name)
            if path.is_absolute() or ".." in path.parts:
                raise SystemExit("Invalid Draco source path")
            if name not in units and path.suffix != ".h":
                continue
            target = base / path
            target.parent.mkdir(exist_ok=True, parents=True)
            with tar.extractfile(entry) as stream:
                target.write_bytes(stream.read())
    (base / "draco_features.h").write_text(FEATURES)

    # Bound the total descriptors before Draco sizes its per-attribute storage.
    # These changes are confined to the temporary build of the pinned archive.
    decoder = base / "compression/attributes/attributes_decoder.cc"
    source = decoder.read_text()
    changes = {
        "if (num_attributes == 0)": (
            "if (num_attributes == 0 || num_attributes > 16 || "
            "point_cloud_->num_attributes() + num_attributes > 16)"
        ),
        "if (num_components == 0)": "if (num_components == 0 || num_components > 4)",
    }
    for old, new in changes.items():
        if source.count(old) != 1:
            raise SystemExit("Unexpected Draco attribute decoder source")
        source = source.replace(old, new)
    decoder.write_text(
        "// Modified locally to cap glTF attribute counts and widths.\n" + source
    )
    return [base / name for name in units] + [BRIDGE]


def build(sdk):
    xcrun_sdk = "macosx" if sdk == "maccatalyst" else sdk
    out_dir = "macosx" if sdk == "maccatalyst" else sdk
    def tool(*args):
        return subprocess.check_output(
            ["xcrun", "--sdk", xcrun_sdk, *args], text=True
        ).strip()

    compiler = tool("--find", "clang++")
    libtool = tool("--find", "libtool")
    flags = [
        compiler,
        "-target",
        TARGETS[sdk],
        "-isysroot",
        tool("--show-sdk-path"),
        "-std=c++17",
        "-Os",
        "-DNDEBUG",
        "-fvisibility-inlines-hidden",
    ]
    output = ROOT / ".local" / out_dir / "libdracodec.a"
    stamp = output.with_suffix(".sha256")
    inputs = (
        flags,
        libtool,
        tool("--show-sdk-build-version"),
        subprocess.check_output([compiler, "--version"]),
        DIGEST,
        digest(Path(__file__)),
        digest(BRIDGE),
        digest(BRIDGE.with_suffix(".h")),
    )
    key = sha256(repr(inputs).encode()).hexdigest()
    if (
        output.is_file()
        and stamp.is_file()
        and stamp.read_text() == f"{key} {digest(output)}\n"
    ):
        return output

    print(f"Building Draco {VERSION} glTF decoder for {sdk}", flush=True)
    CACHE.mkdir(exist_ok=True, parents=True)
    output.parent.mkdir(exist_ok=True, parents=True)
    with TemporaryDirectory(dir=CACHE) as temp:
        work = Path(temp)

        def compile_unit(source):
            obj = work / (source.stem + ".o")
            visibility = [] if source == BRIDGE else ["-fvisibility=hidden"]
            subprocess.run(
                [*flags, *visibility, "-isystem", work, "-c", source, "-o", obj],
                check=True,
            )
            return obj

        files = sources(release(work), work)
        with ThreadPoolExecutor(max_workers=4) as pool:
            objects = list(pool.map(compile_unit, files))
        library = work / output.name
        subprocess.run([libtool, "-static", "-D", "-o", library, *objects], check=True)
        signature = work / stamp.name
        signature.write_text(f"{key} {digest(library)}\n")
        library.replace(output)
        signature.replace(stamp)
    return output


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("sdk", choices=TARGETS)
    print(build(cli.parse_args().sdk))
