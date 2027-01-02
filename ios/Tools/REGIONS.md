# Emerald editions

Import an unmodified English, French, German, Spanish or Italian revision 0
cartridge through the library and install the Emerald graphics pack as usual.
Regional support is in beta. French has checkpoint testing through the postgame. German, Spanish
and Italian still need gameplay testing. Japanese is recognized by the offline
checker only.

The console matches exact cartridge digests to the same package. Pack updates,
personal artwork and enabling or disabling enhancements apply to all five.
Battery saves, resume states and library entries use the actual game digest.
At launch the package validates the cartridge and binds its address table
before reading the first frame. The emulator runs the original cartridge.
Readers use stable English symbol addresses as keys, resolving them before
dereferencing or comparing them with live pointers. Unmapped keys retain
their original values, so missing relocations can cause missed scenes.

The optional offline tools below inspect a local file without launching the
emulator, touching saves or installing a pack. They test layout compatibility
only.

## Send a tester one file

From the repo root, generate the standalone checker with Python 3.9+.

```sh
python3 -B ios/Tools/build_region_check.py > Emerald-Check.html
```

Open the HTML file in a current desktop browser, select your own unzipped
Emerald .gba, then choose **Save JSON report**. You can disconnect from the
internet first. Share only the report. It omits filenames, game text, graphics,
ROM bytes and saves. If checking fails, share the edition and error message.

## Run the native terrain reader

On a Mac with Swift and Python 3.9+, run the following from the repo root.

```sh
python3 -B ios/Tools/regions.py "/path/to/game.gba" > region.json
```

Both tools check 518 map headers against 441 layout entries. The changedGrids
list uses one-based layout IDs and compares dimensions and raw tile words,
including collision and elevation. Map layout IDs are checked separately.
The Mac probe also compares 28 terrain sites using the app's tile rules,
including resolved surfaces, borders, objects, links and warps. It ignores
the relocated layout and event pointers. A changed grid requires review
before reusing a scene. A matching grid alone says nothing about its scripts.

All reported addresses are GBA bus addresses. The callbackCandidates keys
are English Thumb pointers and the values are possible counterparts. Keep
the low bit when comparing callbacks. Only aligned pointer references to
functions beginning with PUSH including LR are considered. The probe
compares 32-byte prefixes after masking likely branch and literal relocations,
discarding duplicate signatures. Short functions, data and similar routines
can produce false matches. Check candidates against symbols, callers and
live frame traces before using them. The app never consumes these reports.

## Gameplay checks

Before the first field, the app can display cartridge video for missing
intro handlers. Later unrecognized screens retain the usual pause and Classic
option. Start menu labels and bag headings follow the cartridge. Some other
controls, battle captions and text-dependent effects still assume English.
Unmatched literals can cause missed scenes or incorrect interpretation.

For an initial smoke test, start a new game, exit the truck, read the first
conversation, enter the house, move, open Start, open the bag and return.
Then try the clock, a save and resume, starter selection, a battle and a map
transition. Report the edition, exact step and whether the display was 3D,
cartridge video or a paused unsupported screen. Keep the game and save local.

### Rebuilding the address metadata

`EditionData.h` holds bus address pairs. The inputs are the public
[English symbols](https://github.com/40Cakes/pokebot-gen3/blob/main/modules/data/symbols/pokeemerald.sym)
and [regional overrides](https://github.com/40Cakes/pokebot-gen3/blob/main/modules/data/symbols/patches/language/pokeemerald.yml)
from 40Cakes, plus symbol listings from the
[German source](https://github.com/WalterWoshid/pokeemerald-german/tree/3fec19f6fea2610245e1c9157b3fb0119de1f4d7)
and [French source](https://github.com/kleeenexfeu/pokeemerald-french/tree/33d96d47a6d1b6c1f658ac463671f61864abbe9a).
Select GERMAN and apply the German data overlays for the German build.
Use `arm-none-eabi-nm -anS` on each matching link. The initial listings came
from partial links through the last read-only object before sound data,
retaining driver RAM reservations and excluding later sections from matching.
No external source, linked game, audio, artwork or cartridge bytes are needed
to use the committed tables.

```sh
python3 -B ios/Tools/region_symbols.py pokeemerald.sym pokeemerald.yml \
  --german de.nm --french fr.nm > /tmp/EditionData.h
diff ios/Packages/Emerald/Sources/EditionData.h /tmp/EditionData.h
```

The generator checks key RAM locations, matches names and infers some
interior addresses between nearby labels with equal shifts. Text boundaries
need separate handling. For Spanish and Italian the app supplements
public entries with header pointers and unique masked callback matches
from the local cartridge at launch. Public entries take precedence.
Missing and ambiguous matches are skipped. Neither the app nor the builder
accepts an external JSON report as input.

## Developer checks

```sh
python3 -B ios/Tests/test_regions.py
python3 -B ios/Tests/test_regions.py "/path/to/english-rev0.gba"
python3 -B ios/Tools/regions.py --reference "/path/to/english-rev0.gba" > /tmp/reference.json
diff ios/Tools/region_reference.json /tmp/reference.json
```

The first command checks regional anchors, rejection of modified inputs,
switching editions in one process, synthetic callback relocation and ambiguity.
The English run also checks all move IDs, map and terrain equivalence,
relocation of map tables, duplicate layout tables and modified ROM rejection.
The reference contains digests and addresses only. Regenerate it after
reviewing intentional changes to terrain interpretation or reader addresses.

## Data sources

The regional facts were cross-checked against 40Cakes' pokebot-gen3
[release hashes](https://github.com/40Cakes/pokebot-gen3/blob/main/modules/roms.py)
and [language offsets](https://github.com/40Cakes/pokebot-gen3/blob/main/modules/data/symbols/patches/language/pokeemerald.yml).
See pret's [Game Freak header](https://github.com/pret/pokeemerald/blob/master/src/rom_header_gf.c)
and [map group order](https://github.com/pret/pokeemerald/blob/master/data/maps/map_groups.json)
for field definitions and counts. No external code or game assets are required
at probe runtime.
