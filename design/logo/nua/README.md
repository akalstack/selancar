# Nua logo

The mark is a lowercase n made of two simple shapes: a straight stem and one soft arch. "Nua" is Irish for "new". It is calm and simple, but not flat, and it has no waves.

![Nua app icon](icon-1024.png)

The older logo, an S of two drops, is in [`../final/`](../README.md).

## Geometry

The mark is drawn in a box of 96, is 80 units wide and high, and has only straight lines and quarter circles.

- Stem and arch are 22 thick. Their feet are half circles, and so is the top of the stem.
- The gap between them is 5.5.
- The arch has an outer radius of 40 and an inner one of 20. The corners beside the stem have a radius of 5.
- In the app icon the mark is 59% of the tile's width: one unit is 7.5 of 1024, and the box begins at 152.
- Below 24 px use `small/mark-16.svg`. It sits on the pixels of a 16 px grid: 4 px thick, with a gap of 2 px.
- The favicon has the mark at 75% of its tile, 3 px thick with a gap of 1.25 px. The 16 and 32 px pictures in the `.icns` have a drawing of their own, because the tile there is only 14 of 16.

## Colors

The colors are those of the S. Only the direction of the light on the stem is new: it is brightest at its top, beside the arch, so the letter holds together when it is small.

| Part | Foot | Top | Use |
| --- | --- | --- | --- |
| Stem | `#3C95FF` | `#97D1FF` | Icon and dark backgrounds |
| Arch | `#9CC4F5` | `#FFFFFF` | Icon and dark backgrounds |
| Stem | `#2268D6` | `#4B94F0` | Light backgrounds |
| Arch | `#33599B` | `#122850` | Light backgrounds |

| Name | Value | Use |
| --- | --- | --- |
| Navy, icon gradient | `#24508F` to `#0F2A57` | Icon background, top to bottom |
| Night, icon gradient | `#12294F` to `#070F22` | Dark icon background, top to bottom |
| Navy | `#16305F` | Name, and the arch where the mark is flat, on light backgrounds |
| White | `#FFFFFF` | Name, and the arch where the mark is flat, on dark backgrounds |
| Blue | `#2F7BE0` | Stem where the mark is flat, on light backgrounds |
| Sky | `#6DB3FF` | Stem where the mark is flat, on dark backgrounds |

**The gradients** in the box of 96: the stem's runs from (19, 94) up to (19, 8), the arch's from (83, 76) to (36, 8). The foot color is at 10%, the top color at 100%.

Lowest contrast of a part against the background beside it:

| Where | Stem | Arch |
| --- | --- | --- |
| Icon | 4.1:1 | 6.3:1 |
| Dark icon | 6.0:1 | 9.7:1 |
| Mark on white | 3.1:1 | 6.9:1 |

## Mac app icon

| File | Use |
| --- | --- |
| `Nua.icon` | Icon Composer source: background, and for stem and arch each a face and a side |
| `Assets.car` | Compiled from it with `actool`, for macOS 26 and later |
| `Nua.icns` | For older macOS, and for the disk image |

To compile again after a change, from this folder. `actool` needs the full path, with a relative one it does not find the icon:

```sh
out="$(mktemp -d)"
xcrun actool "$PWD/Nua.icon" --compile "$out" --app-icon Nua --platform macosx \
  --minimum-deployment-target 12.0 --output-partial-info-plist "$out/partial.plist"
cp "$out/Assets.car" .
```

Take only `Assets.car`. The `Nua.icns` that `actool` writes beside it has fewer sizes than ours.

It is raised as the S was: each part is 14 of 1024 thick, with its side as a second glass layer, `#1F57BD` under the stem and `#6F97D1` under the arch. The face is 7 higher and the side 7 lower. Edges, highlights, shadow and rounded corners come from macOS. Translucency is off. In the clear and tinted looks both parts are flat and keep different tones.

`looks/` has all six looks, drawn by Apple's `ictool`.

## Other files

| Need | File |
| --- | --- |
| Mark | `mark/mark-color.svg`, `mark-on-dark.svg`, `mark-black.svg`, `mark-white.svg` |
| Name only | `wordmark/wordmark-*.svg` |
| Mark and name | `lockup/horizontal-*.svg`, `lockup/stacked-*.svg` |
| Icon pictures | `icon-1024.png`, `icon-1024-dark.png` |
| Flat icon for other systems | `icon-light.svg`, `icon-dark.svg`, and single layers in `icon-layers/` |
| Favicon | `small/favicon.svg`, `favicon-16.svg` (flat), `favicon-16.png`, `favicon-32.png`, `favicon-48.png` |
| Menu bar | `small/MenuBarTemplate.png`, `MenuBarTemplate@2x.png`, `MenuBarTemplate.svg` |
| Motion | `animation/nua-settle.svg` |

The name is set in Plus Jakarta Sans Bold with 2% tighter spacing and converted to outlines. The font uses the SIL Open Font License 1.1, see `wordmark/PlusJakartaSans-OFL.txt`.

## Motion

The stem comes up, then the arch comes to it. It takes 0.9 seconds and plays once. With Reduce Motion on, the mark only fades in.

## Do not

- Turn the arch into a wave, or add water or a surfer.
- Close the gap, or change its width at normal sizes.
- Swap the colors of stem and arch, or make the background a bright blue.
- Put the color mark on a photo or busy background. Use black or white.
- Add your own shadow, gloss or rounded corners to the icon layers.
