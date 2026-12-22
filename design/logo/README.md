# Selancar logo

Selancar means surfing. The mark is two drops gliding around each other, and the calm path between them is an S.

![Selancar app icon](final/icon-1024.png)

## Directions

| Direction | Idea | Strength | Weakness |
| --- | --- | --- | --- |
| **Drops** (recommended) | Two drops circle each other; the space between them is the S. | The initial, balance and motion are one shape, and it reads as a round world. | Related to yin and yang, and a similar stock logo exists (see Similar marks). |
| Wave | A wave rises around a resting sun. | The clearest picture of surfing, and the most its own. | No link to the initial. |
| Circle | A flowing S completes a round world. | The most readable S. | An S in a circle is a common idea. |

Each is in `directions/` as a flat mark, a flat icon, a layered `.icon` and a 1024 px render. Earlier sketches are in git history: `git show --stat 6cdba20:design/logo/explorations`.

## Geometry

The mark is 90 units wide and made only of circles.

- Rim radius 45, hollow radius 30, round head radius 20. Each is two thirds of the one before.
- The gap that forms the S is 10 wide at the center.
- The tail tips are rounded with a radius of 2.
- One drop is the other turned by 180 degrees.
- In the app icon, the mark is 66% of the icon's width. The smallest sizes use a larger one so the S stays open.

## Colors

| Name | Value | Use |
| --- | --- | --- |
| Mango | `#FFC02E` | Lower drop on dark backgrounds |
| Mango, icon gradient | `#FFCB45` to `#FFB61F` | Icon background, top to bottom |
| Amber | `#F08C00` | Upper drop on light backgrounds |
| Lagoon | `#0E3B36` | Lower drop and wordmark on light backgrounds |
| Lagoon, icon gradient | `#174B45` to `#0A2E2A` | Dark icon background, top to bottom |
| White | `#FFFFFF` | Upper drop in the icon and on dark backgrounds |

Why mango: Dock browsers are mostly blue, blue-green, red, orange or multicolored. A yellow tile is rare among them (Chrome Canary is the main one), and it is warm and calm.

Contrast: lagoon is 7.6:1 on mango and 12.4:1 on white. Amber on white is 2.5:1 and white on mango is 1.6:1, so the upper drop is always the quieter half. Use the black or white mark where every part must be clear.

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

The layers hold flat shapes only. macOS adds the glass edges, highlights and rounded corners.

**A clean S:** nothing sits in the gap, so the S is only the icon's background. The drops have no shadow, because it fell into the gap and made the S look dirty. A colored layer behind the drops was tried and removed for the same reason.

**Translucency:** off. With translucent drops, the lower one turned muddy and the white one faded.

**Clear and tinted looks:** the two drops keep different tones there, so the shape reads without color.

Renders of all six looks are in `final/looks/`. They come from Apple's `ictool`. The compiled files were also drawn by macOS itself through a temporary test app.

## Other files

| Need | File |
| --- | --- |
| Mark | `final/mark/mark-color.svg`, `mark-on-dark.svg`, `mark-black.svg`, `mark-white.svg` |
| Name only | `final/wordmark/wordmark-*.svg` |
| Mark and name | `final/lockup/horizontal-*.svg`, `final/lockup/stacked-*.svg` |
| Icon pictures | `final/icon-1024.png`, `final/icon-1024-dark.png` |
| Flat icon for other systems | `final/icon-light.svg`, `final/icon-dark.svg`, and single layers in `final/icon-layers/` |
| Favicon | `final/small/favicon.svg`, `favicon-16.png`, `favicon-32.png`, `favicon-48.png` |
| Menu bar | `final/small/MenuBarTemplate.png`, `MenuBarTemplate@2x.png`, `MenuBarTemplate.svg` |
| Motion | `animation/selancar-settle.svg` |

The flat logo has no glass effects. Use it on websites, in documents and on other systems.

## Clear space and smallest size

- Keep one round head (40 units, about 45% of the mark's width) free on every side.
- Standard mark: 24 px or more. Below that, use `final/small/mark-16.svg`, which has a wider gap so the S stays open.
- Horizontal lockup: 24 px high or more. Stacked lockup: 64 px high or more.

## Motion

The two drops lie apart like a calm wave, glide together, turn upright, go slightly too far and settle into the S. It takes 1.8 seconds and plays once. The last frame is the static mark. With Reduce Motion on, the mark fades in without moving.

Use it for rare moments such as first launch or an About window, not each time a window or tab opens.

## Do not

- Add dots inside the drops. That makes it the yin and yang symbol.
- Close the gap, or change its width at normal sizes.
- Use the lying pose as the static logo, or mirror the mark. Mirrored, the S is backwards.
- Use only one drop as the logo.
- Use a blue or blue-green gradient, which moves it towards Microsoft Edge.
- Put the color mark on a photo or busy background. Use black or white.
- Put a color, line or shadow in the gap.
- Add your own shadow, gloss or rounded corners to the icon layers.
- Retype the name in another typeface.

## Typeface

The wordmark is set in Plus Jakarta Sans Bold by Tokotype, an Indonesian type foundry, with slightly tighter spacing. It is converted to outlines, so no font is needed. The font uses the SIL Open Font License 1.1, included as `final/wordmark/PlusJakartaSans-OFL.txt`.

## Similar marks

A quick web and image search on 22 December 2026 found:

- **Close:** a stock logo on Vecteezy, titled "Yin Yang Decorative Letter S", also uses two dotless drops in teal and slate with an S between them. Selancar's mark was drawn separately from three circles, but the basic idea is the same.
- Other stock logos combine yin and yang with an S, most with dots or gradients.
- No browser was found with a similar mark. Deta Surf uses a white paper plane on blue, and Surf browser uses the word "surf." on a blue-green tile.

**This is not a trademark check.** Because of the close stock logo, have a proper one done before the public beta. If it finds a problem, the Wave direction is the safer choice.
