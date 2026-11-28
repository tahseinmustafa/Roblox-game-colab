# 11. Art, audio and asset licensing

## Art direction
- Period war-room look: paper map, ink, brass, muted greens, browns and greys. Country colors desaturated.
- Typography: a typewriter or stencil font for headers, a clean sans for numbers.
- Original 3D unit models in a slightly stylized low-poly style, so they read well at small size and stay cheap on mobile.
- Map look details are in [02](02-map-and-supply.md#gritty-hoi4-style-look).

## Asset licensing
**Rule: do not ship base HoI4 models, textures, music or voice lines.** This is a caution, not legal advice; Paradox's current terms have not been checked.

Why:
- HoI4's own assets (unit models, map art, portraits, voice lines, music) belong to Paradox Interactive. Permission from mod authors cannot grant rights to Paradox's assets, because the authors do not own them.
- Millennium Dawn (MD) is a mod built on HoI4. Its authors can only license what they created themselves. Some MD files may be edits of, or derived from, Paradox assets; those would still need Paradox's permission.
- Uploading content we do not have rights to risks takedowns of the assets or the game, and moderation action on the account.

### Using the MD permission
**Status: confirmed** (2026-11-26, Tahsien). The Millennium Dawn team has given permission to use their assets; we decided no written copy is needed.

1. Use files that are MD's own work. Files that are edits of Paradox assets are still Paradox's (see above).
2. Credit the MD team in-game and in the game description.
3. MD is a modern-day mod. Its models (modern tanks, jets) fit the Modern era pack more than a WW2 launch ([01](01-overview-and-eras.md#era-scope-and-release-order)).

Log each MD asset we upload in `assets/LICENSES.md` so credits stay complete.

### Original or licensed alternatives
Ranked WW2 sources with licenses and costs: [asset-sourcing.md](asset-sourcing.md).

- Commission or build low-poly WW2 models (Blender) in our own style. This also makes the game look like its own thing.
- Roblox Creator Store models: check each one's license and quality.
- CC0 asset libraries for textures and props.
- Flags: historical national flags are generally not copyrighted designs, but avoid sensitive symbols (see below).

## Voice lines (DIY)
1. Write a script of about 60 short lines per voice: unit selected, order given, attack, retreat, battle won, encircled, invasion launched, research done.
2. Record ourselves and friends with a USB mic in a quiet room. Accent is optional; the radio filter does most of the work.
3. Process in Audacity (free): noise reduction, band-pass EQ (around 300 Hz to 3 kHz) for a field-radio sound, light distortion, a click or static burst at start and end.
4. Alternative: a text-to-speech or voice tool whose license explicitly allows commercial game use. Read the terms first.
5. Upload through Roblox's audio upload and check the account's upload limits.

## Roblox sensitivity
Roblox moderation is strict about Nazi symbols and extremist imagery. Use neutral or invented emblems (e.g. a plain national tricolor, iron-cross-free insignia); no swastikas, SS runes or real propaganda. This is a common approach for WW2 games on Roblox (community practice, not a formal rule); check Roblox's Community Standards before launch.
