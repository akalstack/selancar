# Selancar logo

Selancar means surfing. The mark is two drops gliding around each other, and the calm path between them is an S.

![Selancar app icon](final/icon-1024.png)

## Directions

| Direction | Idea | Strength | Weakness |
| --- | --- | --- | --- |
| **Drops** (used) | Two drops circle each other; the space between them is the S. | The initial, balance and motion are one shape, and it reads as a round world. | Related to yin and yang, and a similar stock logo exists (see Similar marks). |
| Wave (not used) | A wave rises around a resting sun. | The clearest picture of surfing, and the most its own. | No link to the initial. |
| Circle (not used) | A flowing S completes a round world. | The most readable S. | An S in a circle is a common idea. |

`directions/` holds all three as they were first drawn, in the old yellow and green. They are kept as history and are not used. The logo in use is in `final/`. Earlier sketches are in git history: `git show --stat 6cdba20:design/logo/explorations`.

## Geometry

The mark is 90 units wide and made only of circles.

- Rim radius 45, hollow radius 31.5, round head radius 19.5.
- The gap that forms the S is 12 wide at the center, about 13% of the mark's width.
- The tail tips are rounded with a radius of 2.
- One drop is the other turned by 180 degrees.
- In the app icon, the mark is 66% of the icon's width. The favicon and the smallest `.icns` sizes use a larger mark with a slightly wider gap, so the S stays open.

## Colors

Each drop has a soft gradient from its thin tail to its round head, like light on water. The owner chose this depth on 22 December 2026. The colors:

| Part | Tail | Head | Use |
| --- | --- | --- | --- |
| Lower drop | `#3C95FF` | `#97D1FF` | Icon and dark backgrounds |
| Upper drop | `#9CC4F5` | `#FFFFFF` | Icon and dark backgrounds |
| Lower drop | `#2268D6` | `#4B94F0` | Light backgrounds |
| Upper drop | `#33599B` | `#122850` | Light backgrounds |

| Name | Value | Use |
| --- | --- | --- |
| Navy, icon gradient | `#24508F` to `#0F2A57` | Icon background, top to bottom |
| Night, icon gradient | `#12294F` to `#070F22` | Dark icon background, top to bottom |
| Navy | `#16305F` | Wordmark on light backgrounds |
| White | `#FFFFFF` | Wordmark on dark backgrounds, and the upper drop where the mark is flat |
| Sky | `#6DB3FF` | Lower drop where the mark is flat, on dark backgrounds |
| Blue | `#2F7BE0` | Lower drop where the mark is flat, on light backgrounds |

**The gradient:** in the 96 unit box, the lower drop's runs in a straight line from (13, 20) to (60, 88), with the tail color at 10% and the head color at 100%. The upper drop's is the same line turned by 180 degrees with the shape, from (83, 76) to (36, 8).

**Where the mark stays flat:** the black, white and menu bar versions, the clear and tinted looks, and drawings made for 16 px. A gradient there makes the two drops look alike or the thin tails fade.

The blue drop is always the lower one.

Why navy: it is deep and calm, like open water, and the same navy and blue carry the browser's own interface. White and light blue stand out clearly on it, so the S reads well. Many browsers are blue, but most use a bright blue. The dark navy tile and the empty gap are what set Selancar apart, so keep both.

Lowest contrast anywhere along a drop's edge, against the background at that point:

| Where | Lower drop | Upper drop |
| --- | --- | --- |
| Icon | 3.1:1 at the tail | 6.3:1 |
| Dark icon | 5.3:1 at the tail | 9.6:1 |
| Mark on white | 3.1:1 at the head | 6.9:1 |

Do not make the lower drop's tail darker on navy. The first sketch used `#2A78E4`, which is only 2.2:1. The gap shows the plain background, so the S has the same contrast as the drops on each side of it.

## Mac app icon

| File | Use |
| --- | --- |
| `final/Selancar.icon` | Icon Composer source: background, lower drop and upper drop |
| `final/Assets.car` | Compiled from it with `actool`, for macOS 26 and later |
| `final/Selancar.icns` | Fallback for older macOS, including Intel Macs |

It is set up the same way as Ramu's icon. `scripts/build.sh` copies `Assets.car` and `Selancar.icns` from here into the app's `Contents/Resources`, and `Resources/Info.plist` sets `CFBundleIconName` and `CFBundleIconFile` to `Selancar`.

To compile again after a change:

```sh
xcrun actool Selancar.icon --compile out --app-icon Selancar --platform macosx \
  --minimum-deployment-target 12.0 --output-partial-info-plist out/partial.plist
```

The layers hold the two shapes with their gradients and nothing else. The gradients are inside the layer SVGs, because the gradient setting in `icon.json` is measured from each drop's own edges and squeezes the blend. macOS adds the glass edges, highlights and rounded corners.

**A clean S:** nothing sits in the gap, so the S is only the icon's background. The drops have no shadow, because it fell into the gap and made the S look dirty. A colored layer behind the drops was tried and removed for the same reason.

**Translucency:** off. With translucent drops, the lower one turned muddy and the white one faded.

**Clear and tinted looks:** the drops are flat there and keep different tones, so the shape reads without color.

Renders of all six looks are in `final/looks/`. They come from Apple's `ictool`. macOS also draws the compiled icon correctly for the built app.

## Other files

| Need | File |
| --- | --- |
| Mark | `final/mark/mark-color.svg`, `mark-on-dark.svg`, `mark-black.svg`, `mark-white.svg` |
| Name only | `final/wordmark/wordmark-*.svg` |
| Mark and name | `final/lockup/horizontal-*.svg`, `final/lockup/stacked-*.svg` |
| Icon pictures | `final/icon-1024.png`, `final/icon-1024-dark.png` |
| Flat icon for other systems | `final/icon-light.svg`, `final/icon-dark.svg`, and single layers in `final/icon-layers/` |
| Favicon | `final/small/favicon.svg`, `favicon-16.svg` (flat), `favicon-16.png`, `favicon-32.png`, `favicon-48.png` |
| Menu bar | `final/small/MenuBarTemplate.png`, `MenuBarTemplate@2x.png`, `MenuBarTemplate.svg` |
| Motion | `animation/selancar-settle.svg` |

The flat logo has no glass effects. Use it on websites, in documents and on other systems.

## Clear space and smallest size

- Keep one round head (39 units, about 43% of the mark's width) free on every side.
- Standard mark: 24 px or more. Below that, use `final/small/mark-16.svg`, which has the same proportions, fitted to a 16 px grid so the gap is a full 2 px.
- Horizontal lockup: 24 px high or more. Stacked lockup: 64 px high or more.

## Motion

The two drops lie apart like a calm wave, glide together, turn upright, go slightly too far and settle into the S. It takes 1.8 seconds and plays once. The last frame is the static mark. With Reduce Motion on, the mark fades in without moving.

Use it for rare moments such as first launch or an About window, not each time a window or tab opens.

## Do not

- Add dots inside the drops. That makes it the yin and yang symbol.
- Close the gap, or change its width at normal sizes.
- Use the lying pose as the static logo, or mirror the mark. Mirrored, the S is backwards.
- Use only one drop as the logo.
- Make the background a bright blue, aqua or blue-green. That moves it towards Sogou Explorer, Safari and Microsoft Edge.
- Make the S white, or put a ring around the drops. That is Sogou Explorer's icon.
- Put the color mark on a photo or busy background. Use black or white.
- Put a color, line, shadow or glow in the gap.
- Add your own shadow, gloss or rounded corners to the icon layers.
- Retype the name in another typeface.

## Typeface

The wordmark is set in Plus Jakarta Sans Bold by Tokotype, an Indonesian type foundry, with slightly tighter spacing. It is converted to outlines, so no font is needed. The font uses the SIL Open Font License 1.1, included as `final/wordmark/PlusJakartaSans-OFL.txt`.

## Similar marks

Quick web and image searches on 22 December 2026 found:

- **Close:** a stock logo on Vecteezy, titled "Yin Yang Decorative Letter S", also uses two dotless drops in teal and slate with an S between them. Selancar's mark was drawn separately from three circles, but the basic idea is the same.
- Other stock logos combine yin and yang with an S, most with dots or gradients.
- **Close, and a browser:** Sogou Explorer, a Chinese browser, uses a white S between two drop shapes, inside a white ring on a bright blue tile. Selancar has no ring, its S is an empty gap, and its drops are white and light blue on navy. The idea is still related, and moving to blue brought the two closer.
- Deta Surf uses a white paper plane on blue, and Surf browser uses the word "surf." on a blue-green tile.

**This is not a trademark check.** Because of Sogou Explorer and the stock logo, have a proper one done before the public beta. If it finds a problem, the Wave direction is the safer choice.
