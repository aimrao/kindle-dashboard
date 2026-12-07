#!/bin/sh
# Runs inside the test container. Mounts: /ko (KOReader linux build), /repo (this repository), /out.
set -e
rm -rf /ko/plugins/kindledash.koplugin /ko/plugins/dashtest.koplugin
cp -r /repo/plugin/kindledash.koplugin /repo/tests/dashtest.koplugin /ko/plugins/
# Tests use the public defaults, not your personal defaults.lua.
rm -f /ko/plugins/kindledash.koplugin/defaults.lua

export HOME=/tmp/kohome KO_MULTIUSER=1 LC_ALL=en_US.UTF-8 TZ="${TZ:-Asia/Kolkata}"
rm -rf "$HOME" && mkdir -p "$HOME/.config/koreader/settings"
if [ "${DASHTEST_EMPTY:-0}" != "1" ]; then
    cp /repo/tests/fixtures/kindledash.lua "$HOME/.config/koreader/settings/kindledash.lua"
fi
# Skip KOReader's first-run colour-rendering notice, which would cover the screenshots.
echo 'return { ["color_rendering"] = false }' > "$HOME/.config/koreader/settings.reader.lua"

export SDL_VIDEODRIVER=dummy SDL_VIDEO_DRIVER=dummy
export EMULATE_READER_W="${EMULATE_READER_W:-1072}" EMULATE_READER_H="${EMULATE_READER_H:-1448}" EMULATE_READER_DPI=300
export DASHTEST=/out
# Acts as the phone for the "edit from phone" test: waits for the URL the dashboard publishes, then edits.
(
    for _ in $(seq 1 150); do [ -s /out/phone_url.txt ] && break; sleep 1; done
    URL=$(cat /out/phone_url.txt 2>/dev/null) || exit 0
    BASE=$(echo "$URL" | sed -E 's#/[^/]+/$#/#')
    sleep 1
    curl -s "$URL" > /out/phone_page.html
    curl -s -o /dev/null -w "%{http_code}" --data-urlencode "text=Call the plumber (from phone)" "${URL}task/add" > /out/phone_add.txt
    curl -s -o /dev/null --data-urlencode "notes=Edited on the phone" "${URL}notes"
    curl -s -o /dev/null -w "%{http_code}" "${BASE}wrongcode/" > /out/phone_bad.txt
    curl -s -o /dev/null -X POST "${URL}stop"
) &

cd /ko
timeout 200 ./reader.lua "$HOME" > /out/log.txt 2>&1 || true
cat /out/result.txt 2>/dev/null || echo "FAIL (no result; see log.txt)"
