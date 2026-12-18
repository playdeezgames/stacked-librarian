#!/usr/bin/env bash
# Page art, rendered from the game itself: assets/cover.png (630x500) and assets/screenshots/ (1280x800).
# Builds the game, copies it to build/art with tools/art.js injected, serves it, stages each scene in
# headless Chrome at 4x, reads the canvas back with --dump-dom, and composes the images with
# tools/make_art.py. Needs google-chrome and Pillow. Uploads nothing.
set -euo pipefail
cd "$(dirname "$0")/.."
PORT=8974
ZOOM=4
tools/build.sh >/dev/null
rm -rf build/art
mkdir -p build/art/site build/art/raw
cp -r build/web/. build/art/site/
cp tools/art.js build/art/site/
sed -i 's#</body>#<script src="art.js"></script>\n</body>#' build/art/site/index.html
grep -q 'src="art.js"' build/art/site/index.html
python3 -m http.server -d build/art/site "$PORT" >/dev/null 2>&1 &
srv=$!
trap 'kill "$srv" 2>/dev/null' EXIT
timeout 10 bash -c "until curl -sf http://localhost:$PORT/ >/dev/null; do sleep 0.1; done"
for n in 1 2 3 4 5 6 7; do
	profile=$(mktemp -d)
	google-chrome --headless=new --no-sandbox --disable-gpu --hide-scrollbars --user-data-dir="$profile" \
		--window-size=$((320 * ZOOM + 10)),$((200 * ZOOM + 300)) --force-device-scale-factor=1 \
		--virtual-time-budget=8000 --dump-dom "http://localhost:$PORT/#$n" 2>/dev/null >"build/art/raw/dom-$n.html"
	rm -rf "$profile"
done
python3 -I tools/make_art.py build/art/raw assets/font/m5x7.png assets "$ZOOM"
ls -la assets/cover.png assets/screenshots
