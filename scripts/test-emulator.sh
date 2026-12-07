#!/usr/bin/env bash
# Render and exercise the dashboard in KOReader's desktop build, headless, without touching the Kindle.
# Needs Podman (or Docker). Screenshots and log go to test-output/.
#   scripts/test-emulator.sh              # with sample tasks and notes
#   DASHTEST_EMPTY=1 scripts/test-emulator.sh   # first-run state
#   DASHTEST_MONTH=8 scripts/test-emulator.sh   # calendar 8 months ahead (6-week months)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KO_VERSION="${KO_VERSION:-v2026.07.1}"   # keep in step with the Kindle's KOReader
CACHE="$ROOT/.cache"
OUT="$ROOT/test-output"
IMAGE="kindledash-test:2"

ENGINE="${CONTAINER_ENGINE:-}"   # force one with CONTAINER_ENGINE=docker|podman
if [ -z "$ENGINE" ]; then
    if command -v podman >/dev/null; then ENGINE=podman
    elif command -v docker >/dev/null; then ENGINE=docker
    else echo "Install Podman or Docker first." >&2; exit 1; fi
fi

if [ "$ENGINE" = podman ] && [ "$(uname)" = Darwin ]; then
    podman machine inspect --format '{{.State}}' 2>/dev/null | grep -q running || podman machine start
fi

case "$(uname -m)" in
    arm64|aarch64) KO_ARCH=arm64 ;;
    x86_64) KO_ARCH=x86_64 ;;
    *) echo "Unsupported host architecture $(uname -m)" >&2; exit 1 ;;
esac
KO_DIR="$CACHE/koreader-$KO_VERSION-$KO_ARCH"
if [ ! -f "$KO_DIR/lib/koreader/reader.lua" ]; then
    mkdir -p "$KO_DIR"
    echo "Downloading KOReader $KO_VERSION ($KO_ARCH) ..."
    curl -fsSL "https://github.com/koreader/koreader/releases/download/$KO_VERSION/koreader-linux-$KO_ARCH-$KO_VERSION.tar.xz" \
        | tar -xJ -C "$KO_DIR"
fi

if ! $ENGINE image exists "$IMAGE" 2>/dev/null && ! $ENGINE image inspect "$IMAGE" >/dev/null 2>&1; then
    echo "Building test image ..."
    $ENGINE build -t "$IMAGE" -f - "$ROOT" <<'EOF'
FROM docker.io/library/debian:trixie
RUN apt-get update -qq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq libsdl3-0 ca-certificates locales curl >/dev/null \
 && sed -i 's/# en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen && locale-gen >/dev/null \
 && rm -rf /var/lib/apt/lists/*
EOF
fi

rm -rf "$OUT" && mkdir -p "$OUT"
# The plugin is copied into a scratch copy of KOReader so the cached download stays clean.
SCRATCH="$(mktemp -d)"
trap 'rm -rf "$SCRATCH" 2>/dev/null || true' EXIT
cp -R "$KO_DIR/lib/koreader" "$SCRATCH/ko"

$ENGINE run --rm \
    -e DASHTEST_WAIT="${DASHTEST_WAIT:-15}" -e DASHTEST_MONTH="${DASHTEST_MONTH:-}" -e DASHTEST_EMPTY="${DASHTEST_EMPTY:-0}" \
    -v "$SCRATCH/ko:/ko" -v "$ROOT:/repo:ro" -v "$OUT:/out" \
    "$IMAGE" sh /repo/tests/run-in-container.sh | tee "$OUT/result-summary.txt"

grep -E "DASHTEST (ok|FAIL)" "$OUT/log.txt" | sed 's/^.*DASHTEST /  /' || true
echo "Screenshots: $OUT"
grep -q '^PASS' "$OUT/result-summary.txt"
