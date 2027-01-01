# superdream on the desktop

A native desktop console built on the same emulator driver, library layout and pack format as the iOS app. It has been built and run on Windows 11. Linux should work with the same steps and has not been tried yet.

## What works

- **Classic** for Game Boy, Game Boy Color and Game Boy Advance games. Your ROM and saves stay in one folder on your computer. Closing a game keeps your place, and it resumes there next time. A resume point never outranks your in-game save: if the game was saved and then ended without closing, it starts from that save.
- **The library shelf.** Add games with **Add game** or by dropping files on the window. Rename, start over or remove a game from **More**.
- **Enhanced graphics for Grove.** The Sunseed sample cartridge runs in the emulator while the garden is drawn in 3D, as on iOS. The Meadow surface, normals and shadow passes are ported to OpenGL.
- **Graphics packs.** Import a base or a personal overlay from **Graphics**, switch between Classic and enhanced, or remove them. Plain `PRSMN001` and compact `SDREAM02` archives are both read. Every file is checked against the pack's digests before it is used.
- **The handheld.** The photographed purple shell frames the picture in a landscape window. Keys go down when you press them on the keyboard or gamepad, and you can click them. The 3D key switches between Classic and enhanced for a game that has both.
- Keyboard and gamepad controls, remappable keys, fast-forward, full screen and volume.

## What is not here yet

- **Emerald's 3D presentation.** `ios/Packages/Emerald` is about 335,000 lines of Swift and Metal written against iOS frameworks. None of it is ported. Emerald plays in Classic.
- Meadow's outdoor materials 41 to 47 from `NatureSurface.metal`, and the sky, lens and focus passes. Grove does not use them.
- Automatic downloads from GitHub, graphics updates and rollback to the previous version. The signed catalog lists Emerald only, and there is nothing on the desktop yet to draw it.
- Importing your own GLB models. That reader belongs to the Emerald package.
- Save backup and export, and the upright and folding forms of the handheld.

## Build on Windows

You need Python 3.12 or later, CMake 3.21 or later, and a MinGW-w64 compiler on your `PATH`, for example [llvm-mingw](https://github.com/mstorsjo/llvm-mingw) or MSYS2. Ninja is used when present. Your graphics driver must offer OpenGL 4.5.

```sh
python desktop/setup.py
```

The script downloads mGBA 0.10.5, SDL 3.4.22, Dear ImGui 1.93.1, nlohmann/json 3.12.0, the Brotli 1.2.1 decoder and stb_image into `.local/`, checks each against a pinned SHA-256, builds the emulator core and then the console. The result is `.local/desktop/build/superdream.exe` with `SDL3.dll` beside it. Nothing is installed outside the checkout.

The handheld artwork is stored as HEIC. To include it, run `python -m pip install pillow-heif` before the script. It then converts the three landscape forms to PNG in `.local/desktop/build/shell/`. Without that package the console builds and plays with no shell.

Keep the checkout at a short path such as `C:\dev\superdream`. Windows limits a path to 260 characters and the build tools do not lift that limit.

On Linux, install SDL 3 and its development files with your package manager first. The script then skips the SDL download.

## Try it with the sample cartridge

```sh
python desktop/setup.py sample
```

This needs a `clang` that can assemble for ARM, which llvm-mingw and the usual Linux packages can. It writes `Sunseed.gba` and `Garden.prismpack` to `.local/desktop/sample/`. Drop both files on the window, then choose **Play Enhanced**. Click or drag to guide the bee, or steer with the arrow keys. **Normals** shows the surface normals of the same meshes.

## Run the checks

```sh
python desktop/setup.py check
```

This builds the sample, a personal pack, a damaged pack and a synthetic compact pack, then runs a small program with no window. It adds and runs the Sunseed cartridge, moves the bee with the pad, closes and resumes it, and installs, layers, switches off and removes each pack. A second generated cartridge counts button presses in battery RAM. It is saved, ended without closing, reopened and saved again, to check that an older resume point is never restored over a newer save. The compact pack needs `brotli>=1.2` and `numpy` in your Python, as on a Mac, and is skipped without them.

## Play

| Button | Key | Gamepad |
| --- | --- | --- |
| Directions | Arrow keys | D-pad or left stick |
| A, B | X, Z | Right and bottom face buttons |
| L, R | A, S | Shoulder buttons |
| Start, Select | Enter, Backspace | Start, Back |
| Fast-forward, while held | Tab | Right trigger |
| Game menu | Esc | Guide |
| Full screen | F11 | |

Change the keys under **Settings → Keyboard keys**. You can also click the handheld's own keys, including the library key and the 3D key. Turn the handheld off under **Settings → Window**.

Games, saves, settings and graphics live in one folder: `%APPDATA%\superdream` on Windows. **Settings → Open this folder** shows it. Pass `--data FOLDER` to use a different one.

## Check a build without touching the keyboard

```sh
superdream --data FOLDER --import Sunseed.gba --import Garden.prismpack \
  --play first --frames 120 --screenshot grove.png
```

`--play` takes `first` or a cartridge's 40-digit identifier. `--classic` forces the original picture, `--hold MASK` holds buttons as a GBA key mask, `--size 1400x640` sets the window size, `--open menu|settings|graphics` starts with that panel showing, and `--frames N` exits after N frames, writing `--screenshot FILE` first.

## How the source maps to iOS

| Desktop | iOS counterpart |
| --- | --- |
| `src/Core.c` | `ios/Console/Core.c`. Both include the shared `ios/Platform/Core/GameDriver.h`. |
| `src/Library.*` | `ios/Platform/Engine/Session.swift` |
| `src/Content.*` | The store in `ios/Console/ContentStore.swift`, without downloads or rollback |
| `src/Shell.*` | `ios/Console/Library/DeckShell.swift`, for the forms held sideways |
| `src/Meadow.*`, `src/Gl.*` | `ios/Rendering/MetalCore` and `ios/Rendering/Meadow` |
| `src/Package.h` | `ios/Console/Package.swift` |
| `src/Grove.cpp` | `ios/Packages/Grove` |
| `src/Player.cpp`, `src/Main.cpp` | `ios/Platform/Host/Player.swift` and `ios/Console` |
| `tests/Check.cpp` | The role of `ios/Tests`, for the desktop engine |

To add a game, write its package against `Package.h` the way `Grove.cpp` does and list it in `installedPackages()` in `src/Player.cpp`.

## Names and licenses

The desktop source is original work under the [MIT license](../LICENSE), like the platform it ports. For a fork with its own identity, run `python desktop/setup.py --independent`, or add `--name "Orchard"`. See the [branding guide](../TRADEMARKS.md).

The build links these libraries. Keep their notices with any binary you share.

| Library | Terms |
| --- | --- |
| mGBA 0.10.5, with inih and blip_buf | MPL 2.0, BSD-3-Clause and LGPL 2.1 or later. See the [dependency notices](../DEPENDENCY_NOTICES.md). |
| SDL 3.4.22 | zlib license |
| Dear ImGui 1.93.1 | MIT |
| nlohmann/json 3.12.0 | MIT |
| Brotli 1.2.1, decoder only | MIT |
| stb_image | MIT or public domain |

The interface uses the system's own font and ships none.
