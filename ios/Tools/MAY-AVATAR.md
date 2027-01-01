# Optional May avatar for Enhanced Emerald

Use a compatible personal base archive and a build with the optional May
throw scene. On macOS with Xcode, install NumPy, Pillow and Brotli in a
Python environment. From the repository root run

```sh
python3 -B ios/Tools/test_may_avatar.py
python3 -B ios/Tools/may_avatar.py --base /path/to/base.prismpack --out May.dreampack
```

Install the generated overlay using the app’s artwork importer. Keep the
archive local. The tool reads the bicycle from your base, generates the
trainer mesh, texture and poses, and validates the composed artwork before
writing a new archive. It never writes to the input archive.

The green bandanna and red outfit follow the Emerald trainer design.
Slots 89–93 and 105–109 cover the player and rival field sets. The other
field slots are 112, 138, 192 and 194. The optional humans/mayPitch scene
supplies actor 410 and its 13 palm positions for a female player. An absent
scene or unknown player leaves the existing throw in place. Male trainer
slots and the shared rescue scene are unchanged. This works independently
of the optional Ridge overlay in #43.

For a visual check, try a female save on foot, on a bike and in a wild
battle. Check ball release in a capture. With a male save, meet the rival
and verify the player still uses the original or custom male throw.
Classic uses the cartridge graphics.
