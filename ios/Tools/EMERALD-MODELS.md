# Personal models for Emerald

The public graphics pack is playable on its own. The iPhone importer supports individual Pokémon, including shiny forms. Trainer models aren’t available in this picker.

Make your own models or choose ones you have permission to use. Third-party models are for personal play at your own risk. Keep them out of issues, pull requests and shared packs.

## Supported ROM

Enhanced graphics support the original unmodified English, French, German, Spanish and Italian editions of Emerald (revision 0). [Regional support](REGIONS.md) is in beta. All five use one graphics pack. Each edition keeps its own saves.

## Import on your iPhone

Use self-contained glTF 2.0 `.glb` files up to 64 MiB each. Embed any textures in the file.

1. Press and hold Emerald in the library and choose **Enhancements**. With the public pack installed, tap **Import models** under **Personal artwork**. If you’re in Classic, tap **Use enhanced graphics** first.
2. Choose **GLB files**, **ZIP archive** or **Folder** to open Files. Or tap **GitHub repository**, paste the HTTPS link to a public repository or a folder inside it and tap **Scan repository**. The app asks GitHub for a file list and downloads only the models you select.
3. Check the suggested matches. For example, `027.glb` and `027-shiny.glb` match different appearances. Tap a name to change it or **Choose appearance** to assign an unmatched file. Choose which files to include, then tap **Prepare models** or **Download and prepare**.
4. Tap **Preview** to check each result. Drag to rotate, pinch to zoom or double-tap to reset. Adjust your selection, then tap **Create personal pack**.
5. Tap **Install pack** to play or **Save to Files** to keep the `.dreampack`. You can do both before closing.

The importer currently checks motion for Gyarados, Rayquaza, Hypno, Cacturne and the four opening characters below. Other imports can be used in a static pose or left out. The game still animates the original placeholders.

Emerald supplies the battle animations. **Partial animation** means the body moves, but expressions and painted details may differ. **Static pose** shows your model in its original pose. All usable matches start selected. Choose **Select → Animated only** to keep the existing art wherever your model lacks body animation. Failed and skipped files leave your current artwork in place.

The regular forms of Treecko, Torchic, Mudkip and Zigzagoon also appear in the opening battle. Keep the original body texture and full set of eye expressions. If a replacement can’t animate in that scene, the app skips it. Shiny forms are separate.

If interrupted, reopen **Import models** and tap **Resume** while the saved work is available. For a large repository, try a link to a smaller folder.

## Check which artwork is in use

In **Enhancements**, choose **Compare models** and search for a name or number. The left portrait is the public version. The right portrait is the model in use. Check the regular and shiny appearances separately. **Preview** opens the model so you can rotate it and check for body motion.

The import progress counter measures files processed. On the review screen, check the selected count and tap **Skipped only** to see any problems. After installation, **Pack contents** lists what each pack supplies. If two packs replace the same appearance, the newest one wins. The older file stays installed.

If an older build processed a large folder but installed only a few models, import the folder again and check the selected count. You can install the new pack over the old one if a slot is free. There is no need to remove your game or save.

## Reuse or remove a pack

A phone export contains only the converted models you chose to include. A compatible version of superdream combines them with the exact public pack you used. Keep the original models in case you change public packs.

To install a matching `.dreampack` or `.prismpack`, choose **Enhancements → Open a personal pack**. **Remove** reveals the artwork underneath. **Use Classic** keeps the packs installed.

## Build on a Mac instead

Use your local models and the same public graphics pack you installed on your phone. The tool builds one file containing your changes. It never edits your models, ROM or public archive.

### Ask a coding agent

> Build a local personal pack using ios/Tools/personal_models.py. I'll provide the public archive, a folder of my models, and optionally my ROM for name matching. Keep inputs, temporary files and output outside source control. Don't search for models, upload anything or change my originals. Run --plan first and show me the proposed replacements, including shiny and alternate forms. Ask me about every ambiguous filename or conflicting assignment. Use a local --map file for corrections and skip only the files I specify. Build one new .dreampack, confirm the validator passed and give me the file path, size, digest and replacement count.

### Run it yourself on a Mac

Use the enhanced source kit, Xcode command line tools with Swift, Python 3.9 or newer and Pillow. Compact archives also need Brotli 1.2 or newer and NumPy. For loose GLBs, use Node 22.2 or newer and Three.js 0.180.0. The compiler runs offline once these dependencies are installed.

One way to set up a dedicated folder is to extract the enhanced source into `$HOME/ModelTools/Source`. Install only the developer dependencies alongside it. If your environment already has these, skip the setup.

```sh
cd "$HOME/ModelTools"
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install Pillow 'brotli>=1.2' numpy
npm install --prefix "$PWD" --no-save --package-lock=false --ignore-scripts three@0.180.0
cd Source
```

From the top of the source kit, set the paths for your files. Keep several GB free on a local disk for an expanded public pack and a temporary working copy. APFS can share unchanged data.

```sh
BASE="$HOME/Downloads/1-Base.dreampack"
MODELS="$HOME/Documents/My Models"
ROM="$HOME/Documents/My Game.gba"
OUT="$HOME/Documents/My Artwork.dreampack"
python3 -B ios/Tools/personal_models.py --base "$BASE" --models "$MODELS" --rom "$ROM" --plan
```

Omit `--rom "$ROM"` for numbered files or compiled models. Name matching reads the species table directly from your [supported ROM](#supported-rom). The names and ROM stay out of the pack. The planner checks the catalog against the [recorded public generation](../../assets/Emerald/inventory.json). For a different compatible release, pass `--sha256` with the trusted digest of that exact archive to both commands.

The tool searches subfolders. It rejects duplicate assignments and reports unmatched models. For example, `027.glb` selects National 27 and `shiny/027.glb`, `027-shiny.glb` or `Shiny 027.glb` selects its shiny version. With a ROM, a species name or number followed by that name also works. Spacing, punctuation and capitalization are ignored.

For corrections, create a separate JSON file with paths relative to the models folder. Values are exact assignments. Use a National number, a name from your ROM, or an internal catalog key prefixed by `i:`. Use `null` to skip a file. Unlisted files still match automatically.

```json
{
  "Set A/My first character.glb": 27,
  "Set B/Gold.glb": "027-shiny",
  "Alternate.glb": "386-normal",
  "Unused draft.glb": null
}
```

Add `--map "$HOME/Documents/assignments.json"` to both commands when using a map. Rerun the plan until every assignment is correct. Then replace `--plan` with `--out`.

```sh
python3 -B ios/Tools/personal_models.py --base "$BASE" --models "$MODELS" --rom "$ROM" --out "$OUT"
```

Choose a new path outside your inputs. Use `.dreampack` for compact output or `.prismpack` for plain output. The build verifies the full base, assembles the selected replacements, runs the game's Swift artwork validator, and checks the overlay against the base before writing it. Transfer the result to Files. When adding more models later, rebuild one combined pack and remove the earlier personal layer first. Overlapping layers share one model catalog. Keep your originals for a rebuild after a public pack update.

### What works on a Mac

- **GLBs** must be self-contained binary glTF 2.0, at most 128 MiB each. Use a Y-up model facing +Z, ordinary triangles and embedded PNG, JPEG or WebP base colors with the first UV set, or solid and vertex colors. The tool fits the full model, renders a square portrait and keeps the texture layout. Bake procedural materials and lighting into base colors. Use opaque or cutout materials. External references, morph targets, blended transparency, vertical mirrored repeats and more than four weights per vertex are unsupported.
- **Rigs** keep their bone hierarchy, pivots and skin weights in the game format. Up to 64 joints fit the runtime palette. Static meshes and larger skeletons up to 256 joints use the bind pose. The game supplies the motion. Specialized animations depend on matching joint names, order and structure. It doesn't retarget unfamiliar skeletons or import animation clips. Check the result in game.
- **Compiled folders** need their original matching `manifest.json`, `scene.json`, `scene.bin`, square `face.png` and every numbered atlas from `t1.png` onward. The parent catalog is optional. Compiled models keep their identities. Don't rename one to impersonate another slot. The runtime mesh limit is 8 MiB. The portrait limit is 1024 square. Use up to 63 RGB or RGBA 8-bit PNG atlases, at most 4096 pixels per side. Missing files, damaged images, incompatible dimensions, links and invalid skeletons fail the build.
- **Forms** are separate assignments. A loose 386 defaults to speed. The paths regular/386.glb and shiny/386.glb on iPhone select the normal form, leaving the separate speed form available. The importer also accepts `386-speed`, `386-normal`, `386-attack` and `386-defense`. Append `-shiny` for a shiny variant. National 201 supports only `201-f` and `201-o-shiny`. National 351 supports the normal weather form only. Public variants keep the original public rig when needed. A `-template` folder in the overlay preserves that dependency.
- **Opening actors** for regular National 252, 255, 258 and 263 depend on a linked rescue scene. The models-only command refuses these four. Authors with a complete compatible generation including that scene can use `merge_models.py` without `--keys`, then `prism_pack.py overlay --complete` as described in [the pack tools guide](PACKS.md).
