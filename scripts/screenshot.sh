#!/usr/bin/env bash
# Save what the Kindle is showing right now as a PNG:  scripts/screenshot.sh [out.png]
# Reads the 8-bit grayscale framebuffer over SSH (Paperwhite 10th gen: stride 1088, 1448 rows).
. "$(dirname "$0")/common.sh"
require_kindle

OUT="${1:-$ROOT/screenshots/kindle-$(date +%Y%m%d-%H%M%S).png}"
mkdir -p "$(dirname "$OUT")"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

read -r BPP STRIDE < <(kindle_ssh 'cd /sys/class/graphics/fb0 && echo "$(cat bits_per_pixel) $(cat stride)"')
if [ "$BPP" != "8" ]; then
    echo "Unsupported framebuffer depth: ${BPP} bpp (this script handles 8-bit grayscale)" >&2
    exit 1
fi
# The visible page is the first screen-height of the taller virtual buffer.
HEIGHT="${KINDLE_SCREEN_HEIGHT:-1448}"

kindle_ssh "dd if=/dev/fb0 bs=$STRIDE count=$HEIGHT 2>/dev/null" > "$TMP/fb.raw"
python3 - "$TMP/fb.raw" "$TMP/fb.pgm" "$STRIDE" "$HEIGHT" <<'EOF'
import sys
raw, out, w, h = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
data = open(raw, "rb").read()[: w * h]
if len(data) != w * h:
    sys.exit(f"Short read: got {len(data)} bytes, expected {w * h}")
open(out, "wb").write(b"P5\n%d %d\n255\n" % (w, h) + data)
EOF
if command -v sips >/dev/null; then
    sips -s format png "$TMP/fb.pgm" --out "$OUT" >/dev/null
elif command -v convert >/dev/null; then
    convert "$TMP/fb.pgm" "$OUT"
else
    OUT="${OUT%.png}.pgm"; cp "$TMP/fb.pgm" "$OUT"
fi
echo "$OUT"
