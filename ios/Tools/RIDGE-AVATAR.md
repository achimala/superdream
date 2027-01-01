# Ridge: optional personal avatar

Ridge is a procedural, original male explorer character for the Enhanced Emerald renderer. The same costume and geometry are used for on-foot movement, both bicycles, surfing/flight, diving, fishing, field action, fallback, and battle throw. The avatar is an optional personal overlay, not default game artwork or a ROM modification.

This contribution contains **source code only**. All new body, costume, fishing rod, facial feature, palette, and pose data are generated from parametric shapes and original numeric design parameters. No game files, models, portraits, sprites, reference images, logos, archived overlays, downloaded assets, or commercial textures are included. The build tool has no download or network path. It reads a compatible local base archive provided by the person running it, whose rights they are responsible for. The output preserves existing bicycle and unrelated scene geometry from that local input; **do not redistribute the resulting archive unless you have the necessary rights to its contents**. The generator is subject to the repository's game-specific source licensing (see [LICENSING.md](../../LICENSING.md)).

## Build locally (macOS)

Use a current checkout, Python 3.9 or later, NumPy, Pillow, Brotli (for the compact format), and Apple Xcode command line tools. The input must be a compatible, independently obtained Enhanced Emerald base archive matching the checkout's inventory. The tool does not read a ROM, save file or device installation.

```sh
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install numpy pillow brotli
python3 ios/Tools/ridge_avatar.py --base /path/to/your-own-base.dreampack --out /path/to/Ridge.dreampack
```

A `.prismpack` output is also supported for uncompressed testing. The build requires several GB of temporary storage beside the output file. Both formats contain only the optional layer against the exact base generation. If already available, pass `--validator` with a native `checkModels` executable built from this checkout instead of recompiling it. An optional `--sha256` validates the supplied base archive digest. The generator verifies the base, composes the overlay, inspects the archive, checks the entire assembled tree using the same native artwork validator as the game, and atomically publishes only on success. The original base is never modified. The procedural geometry and logical assembly are deterministic; compressed archive bytes can vary across dependency versions.

In the app, open **Enhancements → Open a personal pack** and select the locally generated file. Remove the personal pack to restore stock artwork. No ROM or save modification is needed; import/removal only changes the local artwork overlay selection.

## Pose coverage and limitations

| Slot | Mode | Poses |
| --- | --- | ---: |
| 0 | On foot | 13 |
| 1 / 63 | Mach / Acro bicycle, with the local base bicycle geometry retained | 19 |
| 2 | Surf / flight rider | 19 |
| 3 | Field action / recall | 13 |
| 111 | Underwater | 13 |
| 137 | Fishing, including the original rod and aligned line-tip anchors | 13 |
| 191 / 193 | Watering / decorating (generic on-foot pose fallback) | 13 |
| 255 | Root scene fallback | 13 |
| 410 | Battle throw and linked rescue scene, including grip position track | 13 |

Watering and decorating have no dedicated prop animation. Actor 410 is shared in the upstream Enhanced artwork; while this personal male overlay is active, a female save may also display Ridge for that specific scene. Female field slots and dedicated rival models stay intact. For missing male rival slots 100–104, the overlay preserves the original player models that the rival would otherwise share.

## Asset-free tests

```sh
python3 -B -m unittest discover -s ios/Tests -p test_ridge_avatar.py
```

These tests generate original procedural models using synthetic pedal positions and synthetic byte arrays. They verify pose counts, triangle bounds, texture size, preservation of unrelated actor bytes, refusal to replace a shared texture, rival fallback preservation, and refusal to publish a failed validation or overwrite an existing output. They do not require a game, a base archive, a ROM, or a network connection.
