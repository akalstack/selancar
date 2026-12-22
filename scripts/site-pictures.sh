#!/bin/sh
# Takes the pictures of the website from the real app, in light and dark, with local test pages and made-up browsers.
# macOS has to allow Screen Recording for the terminal.
set -eu
cd "$(dirname "$0")/.."
scripts/build.sh --debug | tail -1
work="$(mktemp -d)"
python3 Tools/demo/server.py 8126 & server=$!
trap 'kill $server 2>/dev/null; rm -rf "$work"' EXIT
python3 Tools/demo/browsers.py "$work/library" >/dev/null
site=http://127.0.0.1:8126

take() {
  build/Selancar.app/Contents/MacOS/Selancar --scratch --demo --browsers "$work/library" --steps "size:1200,768;$1;quit"
}
for look in light dark; do
  take "look:$look;open:$site/page/7;open:$site/page/2;open:$site/page/3;open:$site/page/6;open:$site/page/4;open:$site/tides;tab#:1;command:w;app:1;group:2,3=Trip to the reef;group:4,5=Read later;tab#:9;repaint;wait:0.8;shot:$work/window-$look.png"
  take "look:$look;open:$site/tides;open:$site/waves;tab#:1;command:w;split:1,2;repaint;wait:0.8;shot:$work/split-$look.png"
  take "look:$look;setup;wait:1.6;enter;wait:0.8;shot:$work/import-$look.png"
  take "look:$look;setup;wait:1.6;enter;wait:0.5;right;wait:0.9;shot:$work/ai-$look.png"
done
# 2 on a Retina screen, which gives sharper pictures.
scale=$(($(sips -g pixelWidth "$work/ai-light.png" | awk '/pixelWidth/ { print $2 }') / 1200))
for picture in "$work"/*.png; do
  # Of the setup only the left side, so its words stay readable in a small picture.
  case "$picture" in
    */ai-* | */import-*)
      sips --cropToHeightWidth $((620 * scale)) $((420 * scale)) --cropOffset $((74 * scale)) $((44 * scale)) "$picture" >/dev/null
      ;;
  esac
  # JPEG has no clear corners, and the page rounds them again.
  sips -s format jpeg -s formatOptions 88 "$picture" --out "website/images/$(basename "$picture" .png).jpg" >/dev/null
done
ls -l website/images
