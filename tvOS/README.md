# Apple TV Classic prototype

This optional host runs one locally supplied test cartridge using the shared
engine. It targets tvOS 18 or later on arm64. It has no on-device import,
enhancements, profiles or durable save storage. Use disposable test saves.
The game, battery save and quick resume in the app cache can be evicted.

## Build on an Apple silicon Mac

Install Xcode with the tvOS SDK, CMake and XcodeGen. From the repository root,
use your own homebrew test file (lowercase .gb, .gbc or .gba).

```sh
bash tvOS/prepare.sh appletvos /path/to/Sunseed.gba
open .local/SuperdreamTV.xcodeproj
```

For a simulator, install a tvOS runtime and use appletvsimulator in place of
appletvos. Prepare each SDK before switching destinations. Preparation uses
the project's verified mGBA download and stages a single game in .local/TVGame.
Keep that folder private and reserved for this script. Its contents are copied
into the app. Never publish the build or commit the game. Clean the build
folder when switching cartridges.

For hardware, set your own bundle identifier and team in Signing & Capabilities
after generation. Select the paired Apple TV and run. Regenerating the project
resets any local signing choices.

## Test on the TV

1. Choose Play. Check the picture, sound and responsiveness.
2. Try the Siri Remote directional ring or touch surface. Center click is A
   and Play/Pause is B. Back pauses. Pick Start, Select, L or R in the pause
   menu to send a short press and resume. Use a gamepad for held combinations.
3. Try an extended gamepad. Use the D-pad or left stick, A and B, X for
   Select, Y for Start and the shoulder buttons for L and R. Menu pauses.
4. Pause, relaunch and check quick resume. Backgrounding should also pause.
   Test with a controller disconnected and reconnected during play.

This is a single-player prototype. Connected controllers share one input.
