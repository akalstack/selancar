# Selancar logo

> **Being redrawn (22 December 2026).** The bar at the foot of the S is dropped because it made the bottom look too wide. Simpler drawings built as macOS glass layers are in `explorations/`: `01` to `10` are S shapes, `A` to `H` are the Brush S and the versions that show browsing, `yinyang-1` to `yinyang-6` lock the S and the white together, and `drops-*` and `wave-*` are the current shortlist: the two favourites and their variants. Everything below, `final/`, `directions/` and `animation/` describe the first round until one is chosen.

Selancar means surfing. The mark is the path a surfer draws: a line makes two calm turns, forms an S, and ends in the board that drew it.

![Selancar app icon](final/icon/icon-1024.png)

The recommended direction is **Path**. Two others are in `directions/`, and the choice is still open.

| Direction | Idea | Strength | Weakness |
| --- | --- | --- | --- |
| **Path** (recommended) | A board glides along an S and becomes its last stroke. | The initial, the meaning and the motion are one drawing. | S marks are common, so the separate board has to stay visible. |
| Balance | A board poised on a ball. | The simplest and boldest at small sizes. | Says balance before it says surfing, and has no link to the name. |
| Swell | A board on a rising line that is also the shoulder of a browser tab. | The closest to a browser and a wave. | Needs the most explaining, and is the weakest at 16 px. |

## Geometry

The mark is 86 × 84 units, drawn only with straight lines and circular arcs on whole numbers.

- Line thickness 16, with round ends.
- The top turn has a centre-line radius of 16. The bottom turn has 18, so the path opens as it settles.
- The board is 44 long and 16 thick. The gap before it is 8, half the line.

## Colors

| Name | Value | Use |
| --- | --- | --- |
| Mango | `#FFC02E` | Icon background, and the board on dark backgrounds |
| Mango, icon gradient | `#FFCB45` to `#FFB61F` | Icon background, top to bottom |
| Deep mango | `#F5A400` | The board on light backgrounds |
| Lagoon | `#0E3B36` | The S and the wordmark on light backgrounds |
| Lagoon, icon gradient | `#174B45` to `#0A2E2A` | Dark icon background, top to bottom |
| White | `#FFFFFF` | The board in the icon, and the S on dark backgrounds |

Why mango: Dock browsers are mostly blue, blue-green, red or orange, or multicolored. A full yellow tile is rare among them (Chrome Canary is the main yellow one), and it is warm without looking like a warning.

Contrast is 7.6:1 for lagoon on mango and 12.4:1 for lagoon on white. The board is deliberately quieter: 1.6:1 for white on mango and 2.1:1 for deep mango on white. The S carries recognition by itself. Where every part must be clear, use the black or white version.

## Which file to use

| Need | File |
| --- | --- |
| Mark | `final/mark/mark-color.svg`, `mark-on-dark.svg`, `mark-black.svg`, `mark-white.svg` |
| Name only | `final/wordmark/wordmark-*.svg` |
| Mark and name | `final/lockup/horizontal-*.svg`, `final/lockup/stacked-*.svg` |
| Mac app icon with system glass | `final/icon/Selancar.icon` (Icon Composer; background, S and board are separate) |
| Mac app icon without Icon Composer | `final/icon/Selancar.icns` |
| Icon pictures | `final/icon/icon-1024.png`, `icon-1024-dark.png`, and every macOS look in `final/icon/looks/` |
| Icon layers as plain SVG | `final/icon/layers/`, numbered back to front |
| Favicon | `final/small/favicon.svg`, `favicon-16.png`, `favicon-32.png`, `favicon-48.png` |
| Menu bar | `final/small/MenuBarTemplate.png`, `MenuBarTemplate@2x.png`, `MenuBarTemplate.svg` |
| Motion | `animation/selancar-glide.svg` |

The layers have no shadow, gloss or rounded corners. macOS adds those, and also makes the dark, clear and tinted looks from `Selancar.icon`. The S has its own fill for the tinted and clear looks, because lagoon would nearly disappear there.

The `.icns` uses the Mac icon grid: an 824 px tile on a 1024 px canvas. Its 16 and 32 px pictures use the pixel-fitted drawing.

## Clear space and smallest size

- Keep two board thicknesses (32 units, about 38% of the mark's height) free on every side.
- Standard mark: 24 px high or more. Below that, use `final/small/mark-16.svg`, which is redrawn on the pixel grid.
- Horizontal lockup: 24 px high or more. Stacked lockup: 64 px high or more.

## Motion

The board glides along the S and draws it behind itself, bends through each turn, runs slightly long, then settles. It takes 1.7 seconds and plays once. The last frame is the static mark. With Reduce Motion on, the mark fades in without moving.

Use it for rare moments such as first launch or an About window, not each time a window or tab opens.

## Do not

- Remove the board, close the gap, or move the board elsewhere.
- Tilt, stretch, outline or mirror the mark.
- Add waves, water, a globe or a compass.
- Use a blue or blue-green gradient, which moves it towards Microsoft Edge.
- Put the color mark on a photo or a busy background. Use black or white.
- Add your own shadow, gloss or rounded corners to the icon layers.
- Retype the name in another typeface.

## Typeface

The wordmark is set in Plus Jakarta Sans Bold by Tokotype, an Indonesian type foundry, with slightly tighter spacing. It is converted to outlines, so no font is needed. The font uses the SIL Open Font License 1.1, included as `final/wordmark/PlusJakartaSans-OFL.txt`.

## Similar marks

A quick web and image search on 22 December 2026 found nothing that looked close:

- Deta Surf, a browser: a white paper plane on blue.
- Surf browser, on the App Store: the word "surf." on a blue-green tile.
- S-shaped marks drawn as one line are very common in stock logo sets. None seen had a separate board as the last stroke.
- A shark-fin sketch was dropped early because it was too close to Surfshark.

**This is not a trademark check.** Have one done before a public launch.
