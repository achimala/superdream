# Build a superdream graphics pack

superdream runs a cartridge in Classic mode by default. A matching base pack enables its compiled graphics package. A personal overlay can replace as little as one file. No server, separate login, or upload is required for local import.

## Try it with the sample cartridge

Run from the directory containing `ios/` on a Mac with Xcode and Python 3.9+. This example needs a source export that includes the homebrew package. Choose a fresh working directory on each run.

```sh
WORK=$(mktemp -d)
set -- ios/Packages/*/fixture.py
test "$#" -eq 1 && test -f "$1" || exit 1
REV=$(python3 "$1" "$WORK/sample")
ROOT="$WORK/sample/Library/Application Support"
python3 ios/Tools/prism_pack.py base "$ROOT/Packs/$REV/generations/"* \
  "$WORK/base.prismpack" --revision "$REV" --rights "$(dirname "$1")/rights.json"

mkdir "$WORK/my-colors"
printf '%s' '{"version":1,"petals":12003244,"heart":3369727}' > "$WORK/my-colors/flowers.json"
python3 ios/Tools/prism_pack.py overlay "$WORK/my-colors" "$WORK/colors.prismpack" \
  --revision "$REV" --base "$WORK/base.prismpack"
python3 ios/Tools/prism_pack.py extract "$WORK/base.prismpack" "$WORK/extracted"
python3 ios/Tools/prism_pack.py inspect "$WORK/colors.prismpack" --base "$WORK/extracted" --list
printf '%s\n' "$ROOT/Games/$REV.gba" "$WORK/"*.prismpack
```

Transfer the three printed files to Files on the device. In a build with that package enabled, import the cartridge, try Classic, then open **Enhancements → Import from Files** and choose the base. Reopen the game to see the 3D garden. Choose **Enhancements → Open a personal pack** and select the colors pack to change the flowers. **Remove** on the overlay restores the base palette. **Use Classic** keeps the installation available for **Use enhanced graphics**. **Restore previous version** switches between the two most recent validated selections.

## Package native assets

Use the cartridge revision reported by the integration, a lowercase 40-digit hexadecimal identifier. Supply a folder of game-ready data with the exact relative paths expected by the title. For an existing offline installation, use the directory at `Packs/<revision>/generations/<generation>/`. Keep the pointer, cartridge, saves, development sources and output archives outside that directory. Convert source artwork to the title's native mesh, rig, material and texture formats before packaging.

- `base FOLDER OUTPUT --revision REV` includes the entire folder. Distribute only data you have cleared for that audience.
- `extract BASE NEW_FOLDER` unpacks a base archive into a fresh native data folder. It checks the directory, generation, file sizes and every digest before making the folder available. Add `--sha256 DIGEST` to check the whole archive against a trusted lowercase SHA-256 for that release. Keep the archive for reinstallation and attribution. Its header and rights stay outside the extracted data. Allow free space for an extra copy of the contents.
- `inspect BASE --list` shows the names, sizes and hashes to match. For a personal overlay, recreate only the paths you want to change in a separate directory.
- `overlay FOLDER OUTPUT --revision REV --base BASE` accepts either a base archive or its original data directory. An overlay targets the **exact base generation**. Choose a new output path for every build.
- Add `--replace relative/directory` to replace a complete model group, dropping any inherited files under it. Use `--remove relative/file.png` to omit a specific base file. Repeat either flag as needed. Keep linked model, skeleton and texture changes together.
- Use `--complete` **only for a complete target tree**. The tool writes a diff and records every omitted base file as a deletion. Never point this option at a sparse folder.
- `inspect OVERLAY --base BASE` verifies every payload and the result of applying it to that base. The title performs its own validation inside superdream. A digest shows integrity when checked against a trusted value. It cannot establish authorship or redistribution rights.

Keep a separate copy of your source packs. Up to four overlay layers can be installed. The newest wins on conflicts. Removing one reveals the remaining layers. Signed graphics updates retain compatible personal layers. An update that changes files your layers replace leaves the current installation in place. A local overlay archive still needs the base it was made for.

## Compact installations

For either archive format, choose **Import from Files** for a base or **Open a personal pack** for an overlay. On a Mac, working with compact data requires `brotli>=1.2` and `numpy` in your Python environment.

For `--base`, use the matching archive or a copy of the **base** generation directory. A directory with your personal changes already applied describes a different generation. The tool reads compact files one block at a time and compares the expanded content. An unchanged mesh stays out of a personal overlay even when one copy is compressed.

`compact ARCHIVE OUTPUT --mesh 'path/to/scene.bin'` compresses a base or personal archive. Repeat `--mesh` for each pattern supported by the game. Keep the original if your game has no supported patterns. Compression preserves the generation ID and changes the whole-archive digest. Use the digest for the precise file you received. The `extract` command always writes expanded data.

## Embed license and attribution

Use `python3 ios/Tools/prism_pack.py base FOLDER OUTPUT --revision REV --rights PATH` for downloadable bases. Keep PATH outside FOLDER. Supply a UTF-8 JSON object with the following fields. Each value must be a string containing some non-whitespace text. Limits count UTF-8 bytes before JSON escaping. Tab and line feed are the only allowed control characters. Unknown and duplicate keys are invalid.

| Field | Maximum bytes | Meaning |
| --- | ---: | --- |
| `license` | 128 | One SPDX license identifier or `LicenseRef-` followed by a local identifier |
| `attribution` | 4096 | Credit text |
| `source` | 2048 | Public HTTP or HTTPS URL |
| `scope` | 1024 | Material covered by the license |
| `notice` | 16384 | Optional additional terms or notices |

Identifiers start with an ASCII letter or digit and may also contain periods and hyphens. Validation checks syntax only. The publisher must verify the identifier and permissions. Use a lowercase URL scheme and a dotted ASCII host without credentials or a port. Percent-encode spaces and non-ASCII URL characters. The app never fetches this URL.

The base header stores the object as `rights`. Run `python3 ios/Tools/prism_pack.py inspect OUTPUT` to see it. Canonical JSON uses sorted keys, compact separators and lowercase Unicode escapes for non-ASCII characters. Changes to rights change the whole-archive SHA-256 and require new download pins. Staging copies the exact object and archive SHA-256 into the signed catalog. The app verifies the signature and compares every rights field with the header before activation. Direct pinned downloads also require embedded rights.

Files imports still accept older bases without rights. Personal overlays omit this field. Generation and overlay matching use the same file identities as before, so existing installations and saves need no migration. The store keeps the latest supplied base rights in `Packs/<revision>/rights.<base-generation>.json`, outside the game inventory. This copy is for reference. The signed catalog and archive remain the verification sources.

## Find a base on GitHub

When you import a supported ROM, superdream checks GitHub for a signed list of releases. On unmetered Wi-Fi, it automatically installs the first matching base if there’s enough space. Keep the screen open while it downloads and tap **Play Enhanced** when it finishes. **Play Classic** stops the transfer. To opt out, open **Enhancements → Download settings** and turn off **Download on import**. Personal packs always require your approval.

The signed graphics list is attached to the dedicated `graphics` release as `packs.json` and `packs.json.sig`. The app checks this release independently of app updates. With **Update graphics on Wi-Fi** enabled, the app checks it at most once a day when you play. It downloads an entire compatible update and verifies it before switching on the next launch. To choose when to download, disable automatic updates and use **Check for updates** in Enhancements.

To install a local base, press and hold the cartridge and choose **Enhancements → Import from Files**. Choose **Open a personal pack** for a matching overlay. You can play in Classic even if no release matches your ROM. The app checks compatibility on your device. GitHub sees the requested download. Your ROM, saves and personal packs stay local.

## Pin a base download at build time

This step is optional. A pinned download overrides GitHub discovery for that cartridge. Publishers can host a cleared base archive on a versioned HTTPS path, for example a GitHub Releases asset under `/OWNER/REPO/releases/download/v1.0/base.prismpack`. Use the direct asset URL. Check the host's size limits first. Keep private overlays, cartridges, credentials and saves out of the release.

For the example below, first build the sample base with `--rights PATH`. Set the PACK_URL environment variable to the HTTPS address of your release asset. The commands inspect local bytes and generate the Xcode project without contacting the host.

```sh
test -n "$PACK_URL" || exit 1
python3 ios/Tools/prism_pack.py inspect "$WORK/base.prismpack" > "$WORK/verified.json"
python3 - "$WORK/verified.json" "$PACK_URL" > "$WORK/catalog.json" <<'PY'
import json, sys
with open(sys.argv[1]) as source:
    pack = json.load(source)
if pack["kind"] != "base" or "rights" not in pack:
    raise SystemExit("Downloadable bases require rights metadata")
pin = dict(url=sys.argv[2], sha256=pack["sha256"], bytes=pack["bytes"])
print(json.dumps({pack["revision"]: pin}, indent=2))
PY
python3 ios/Console/build.py --catalog "$WORK/catalog.json"
```

For multiple games, combine their entries in one JSON object keyed by revision. Each entry must provide exactly `url`, `sha256` and `bytes`. Pin the SHA-256 and byte count of the **entire archive**. Use a stable public DNS name and a slash-separated ASCII path using letters, digits, periods, underscores, hyphens and tildes. The catalog excludes query strings, fragments, credentials, explicit ports and duplicate keys. The download limit is 8 GiB per archive.

Regenerate and rebuild the app to update a pin. Supply `--catalog` when generating the enhanced project, including after a source export. Only revisions registered by that build can use a pin. Tap **Download** to start a manual transfer. Each uses a fresh session with cookies, credential storage and caching disabled. A request can follow up to four HTTPS redirects, including signed CDN links. Serve the original bytes with HTTP 200 and no content encoding. The app rejects mismatched lengths, digests, revisions and overlay archives before activation. The server sees normal network metadata and the requested asset URL. No cartridge, personal art or save file is sent.

## Emerald trainer actions

The playable trainer's standard field appearance lives in `humans/0` or `humans/89`. A pack may also provide `humans/0Pitch` and `humans/89Pitch` independently. Each directory contains a complete throw, including `scene.json`, `scene.bin` and its numbered textures. Replace the whole directory when changing the mesh.

Set `graphics` to the matching field ID and use actor 410 for every chunk. Each chunk contains 13 consecutive vertex poses with common indices. Supply `grip` as 13 local XYZ palm positions in the scene header, one per pose. The renderer interpolates those positions with the mesh and applies the same movement to both. The ball leaves the hand at zero-based pose 6. Omit `rigs` for these baked poses. If the selected player's throw is absent, the renderer uses the mesh and grip together from `rescue`.

The tutorial uses `humans/wallyPitch` with actor 8135 and a separate `grip.json` travel and palm track. Its walking appearance is `humans/135`. For the two player appearances respectively, the field action directories are 1 and 90 for the Mach Bike, 63 and 91 for the Acro Bike, 2 and 92 for Surf, 3 and 93 for the field gesture, 111 and 112 for Dive, and 137 and 138 for fishing.

## Format and activation

A plain `.prismpack` starts with `PRSMN001`, a little-endian 32-bit directory length, canonical UTF-8 JSON and uncompressed payloads in path order. The compact format starts with `SDREAM02` and uses the same directory. It adds a little-endian 32-bit stored length per entry before the payloads. Compressed `.bin` files start with the reserved marker `SDBLOCK1`, their expanded length and a sequence of blocks of up to 4 MiB each.

Legacy authoring archives require conversion to a native directory first. Use only trusted packs. The loader accepts regular, nonempty `.bin`, `.json` and `.png` data files. Paths use ASCII letters, digits, underscores, dots and hyphens with slash separators. No links, dot segments, case collisions or absolute paths are allowed. Maximums are 8 MiB of metadata, 32,768 files, 512 MiB per file and 16 GiB total. These size limits apply to the expanded content.

superdream checks the revision, sizes and SHA-256 hashes, builds a complete candidate directory, and calls the compiled title validator. It publishes the selection by atomically replacing `active.json` after validation. Failed imports preserve the previous pointer. Existing sessions can keep their immutable directory. The store never edits the cartridge or save directories. Retired managed directories are eligible for cleanup only before a new session starts. Budget space for the input download, staging, current selection and rollback selection. APFS can share unchanged file data.

The source kits include [installer tests](../Tests/test_content_store.py). See [the build guide](../Console/DISTRIBUTION.md#check-the-source-without-building-an-app) to run them on a Mac with synthetic data.
