#!/bin/sh
# Takes the pictures of the website from the real app, in light and dark, with made-up sites, a pretend AI and made-up browsers.
#   NUA_APP=build/chromium-arm64/Nua.app scripts/site-pictures.sh [folder, default website/images]
#   ONLY=themes takes only those of the themes, ONLY=task only those of the task, ONLY=phone only the files for phones,
#   and LOOKS=dark only the dark ones.
# The app must be one of our own builds, which another library may join.
# macOS has to allow Screen Recording for the terminal. The Mac may be locked. Needs Pillow for python3, to write WebP.
# With a mouse connected macOS draws wide scroll bars. The pictures never have them.
# Every picture is taken with four pixels for each point, whatever screen is attached: sharp-screen.m makes a screen,
# sharp-window.m lets the app draw that fine, and sharp-photo.swift takes the picture. A phone needs three for each point.
set -eu
cd "$(dirname "$0")/.."
app="${NUA_APP:-build/chromium-arm64/Nua.app}"
to="${1:-website/images}"
work="$(mktemp -d)"
python3 -B Tools/demo/locked.py 8230 "$work" >/dev/null 2>&1 & sites=$!
PACE=1.2 python3 -B Tools/demo/pretend_ai.py 8227 >/dev/null 2>&1 & ai=$!
clang -fobjc-arc -framework Cocoa scripts/sharp-screen.m -o "$work/sharp-screen"
clang -dynamiclib -fobjc-arc -framework Cocoa -F/System/Library/PrivateFrameworks -framework SkyLight scripts/sharp-window.m -o "$work/sharp-window.dylib"
swiftc -O scripts/sharp-photo.swift -o "$work/sharp-photo"
"$work/sharp-screen" >"$work/screen" & screen=$!
# Asleep it would only give black pictures.
caffeinate -u -t 1
caffeinate -d -w $$ &
# Without a real screen macOS would keep ours as the last one it had, until the display is woken once.
trap 'kill $sites $ai $screen 2>/dev/null; sleep 1; caffeinate -u -t 1; rm -rf "$work"' EXIT
python3 Tools/demo/browsers.py "$work/library" >/dev/null
while [ ! -s "$work/trusted.key" ]; do kill -0 $sites; sleep 0.1; done
while [ ! -s "$work/screen" ]; do kill -0 $screen; sleep 0.1; done

take() {
  DYLD_INSERT_LIBRARIES="$work/sharp-window.dylib" NUA_PHOTOGRAPHER="$work/sharp-photo" \
    "$app/Contents/MacOS/Selancar" --scratch --ai --ai-api http://127.0.0.1:8227/v1 -knowsAIActs YES -AppleShowScrollBars WhenScrolling --browsers "$work/library" \
    --disable-backgrounding-occluded-windows --mute-audio "--ignore-certificate-errors-spki-list=$(cat "$work/trusted.key")" \
    "--host-resolver-rules=MAP *.example 127.0.0.1:8240" --steps "sharp;size:${2:-1200,768};look:$look;$1;quit" >"$work/log" 2>&1 ||
    { cat "$work/log"; exit 1; }
}
# The click into the empty part of the sidebar gives the window the colors it has while somebody uses it.
tabs="open:https://boards.example/page/1;open:https://reef.example/page/2;open:https://wind.example/page/3;open:https://journal.example/page/4;open:https://swell.example/page/5"
order="wait:1;tab#:1;command:w;tab#:1;run:togglePin;tab#:2;run:togglePin;wait:0.3;group:3,4=Trip to Bali"
tidy="$order;click:100,640"
# A whole window of 1200 points has letters of four points on a phone. So phones get about the smallest window, in the same shape.
small="775,496"
for look in ${LOOKS:-light dark}; do
  shot() { echo "shot:$work/$1-$look.png"; }
  if [ "${ONLY:-}" != themes ]; then
  # One task from the question to its Replay.
  take "$tabs;open:https://coastletters.example/;$tidy;tab#:9;wait:2.5;$(shot window);ask:Book a surf lesson for two on Saturday;wait:0.3;button;wait:2;$(shot task-ask);wait:6.7;$(shot task-work);wait:8.9;growPicture;wait:7;$(shot task-card);answer:Buy;wait:6.5;click:500,640;wait:0.5;$(shot task-done);${REPLAY:-replay:3};wait:3;$(shot task-replay)"
  fi
  [ "${ONLY:-}" != task ] || continue
  if [ "${ONLY:-}" != themes ]; then
    take "$tabs;open:https://coastletters.example/;$order;click:100,440;tab#:9;wait:2.5;$(shot phone-window)" "$small"
    take "$tabs;open:https://tides.example/;$order;click:100,440;tab#:9;wait:2.5;$(shot phone-split)" "$small"
  fi
  # The same window in other clothes, so nothing but the look differs.
  wear() {
    echo "command:t;wait:1;$(shot "$1-own")"
    for theme in deep-sea carbon night-drive orbit summit night-city cherry-blossom; do echo ";wear:selancar-$theme;wait:1.5;$(shot "$1-$theme")"; done
  }
  take "$tabs;open:https://coastletters.example/;$order;click:100,440;$(wear phone-theme | tr -d '\n')" "$small"
  [ "${ONLY:-}" != phone ] || continue
  take "$tabs;open:https://coastletters.example/;$tidy;$(wear theme | tr -d '\n')"
  [ "${ONLY:-}" != themes ] || continue
  take "$tabs;open:https://tides.example/;open:https://surfschool.example/;$tidy;split:6,7;wait:1.5;$(shot split)"
  take "setup;wait:1.6;enter;wait:0.6;right;wait:0.6;right;wait:0.9;$(shot ai)"
done
python3 - "$work" "$to" "${ONLY:-}" <<'END'
import io
import pathlib
import sys

from PIL import Image, ImageCms


def in_srgb(file):
    """macOS saves a picture in the colors of the screen. WebP goes out without its profile, so the colors are changed to
    the ones a browser takes for granted, or all of them come out dull."""
    picture = Image.open(file)
    profile = picture.info.get("icc_profile")
    picture = picture.convert("RGB")
    if not profile:
        return picture
    return ImageCms.profileToProfile(picture, ImageCms.ImageCmsProfile(io.BytesIO(profile)), ImageCms.createProfile("sRGB"))


work, to = map(pathlib.Path, sys.argv[1:3])
is_only_phone = sys.argv[3] == "phone"
PHONE = {
    "ask": (848, 8, 1192, 294), "work": (848, 8, 1192, 294), "card": (848, 242, 1192, 642), "done": (848, 215, 1192, 464),
    "replay": (242, 425, 590, 733),
}
# Pixels for each point in what was taken.
FINE = 4
TAKEN, LARGE, SMALL = (4800, 3072), (2400, 1536), (1200, 768)
# A phone shows a whole window up to 440 points wide. A little more than three times of that, in the same shape.
TAKEN_PHONE, WINDOW_PHONE = (3100, 1984), (1350, 864)
files = sorted(work.glob("*.png"))
blurred = [file.name for file in files if Image.open(file).size != (TAKEN_PHONE if file.stem.startswith("phone-") else TAKEN)]
if blurred or not files:
    sizes = [f"{name} {Image.open(work / name).size}" for name in blurred]
    sys.exit(f"Not sharp, so nothing was changed: {sizes or 'no pictures'}")
black = [file.name for file in files if max(high for _, high in in_srgb(file).getextrema()) < 100]
if black:
    sys.exit(f"The display was asleep, so nothing was changed: {black}")
for file in files:
    picture = in_srgb(file)
    def save(part, name, quality=82):
        part.save(to / f"{name}.webp", quality=quality, method=6)
    def cut(box):
        return picture.crop([side * FINE for side in box])
    # Of the setup only the left side, so its words stay readable in a small picture.
    if file.stem.startswith("ai-"):
        part = cut((8, 62, 412, 482))
        save(part.resize((part.width // 2, part.height // 2), Image.LANCZOS), file.stem)
        continue
    if file.stem.startswith("phone-"):
        save(picture.resize(WINDOW_PHONE, Image.LANCZOS), file.stem[len("phone-"):] + "-small", 80)
        continue
    # The large one for sharp screens, and one of half the size. index.html names both, with their widths.
    if not is_only_phone:
        save(picture.resize(LARGE, Image.LANCZOS), f"{file.stem}-2x")
        save(picture.resize(SMALL, Image.LANCZOS), file.stem, 86)
    # A phone gets only what each step is about, with every pixel. index.html has the same sizes.
    if file.stem.startswith("task-"):
        save(cut(PHONE[file.stem.split("-")[1]]), file.stem + "-close", 80)
    # For the preview of a link. Not every app shows WebP there.
    if file.stem == "window-light" and not is_only_phone:
        picture.resize(SMALL, Image.LANCZOS).save(to / "share.jpg", quality=86)
END
ls -l "$to"
# A new picture under an old name stays away from a phone for a day, see _headers. Then index.html has to ask for its next number, as in "?2".
if [ "$to" = website/images ]; then node scripts/site-sharp.mjs; fi
