#!/usr/bin/env bash
# Copy the dashboard plugin to the Kindle and verify it arrived intact.
# KOReader loads plugins at start-up: restart KOReader afterwards (☰ > Exit > Restart KOReader).
. "$(dirname "$0")/common.sh"
require_kindle

SRC="$ROOT/plugin/$PLUGIN_NAME"
for f in "$SRC"/*.lua; do
    luac -p "$f" 2>/dev/null || luajit -bl "$f" >/dev/null || { echo "Syntax error in $f" >&2; exit 1; }
done

echo "Deploying $PLUGIN_NAME to $KINDLE_HOST ..."
# COPYFILE_DISABLE stops macOS adding ._ metadata files to the archive.
(cd "$ROOT/plugin" && COPYFILE_DISABLE=1 tar -cf - "$PLUGIN_NAME") | kindle_ssh "
    set -e
    cd $KOREADER_DIR/plugins
    rm -rf $PLUGIN_NAME.new && mkdir $PLUGIN_NAME.new
    tar -xf - -C $PLUGIN_NAME.new
    rm -rf $PLUGIN_NAME && mv $PLUGIN_NAME.new/$PLUGIN_NAME $PLUGIN_NAME && rmdir $PLUGIN_NAME.new
    rm -f $PLUGIN_NAME/._*"

remote=$(kindle_ssh "cd $KOREADER_DIR/plugins/$PLUGIN_NAME && md5sum *.lua" | sort)
local_sums=$(cd "$SRC" && for f in *.lua; do printf '%s  %s\n' "$(md5 -q "$f" 2>/dev/null || md5sum "$f" | cut -d' ' -f1)" "$f"; done | sort)
if [ "$remote" != "$local_sums" ]; then
    echo "Checksum mismatch after copy:" >&2
    diff <(echo "$local_sums") <(echo "$remote") >&2 || true
    exit 1
fi
echo "Deployed and verified. Restart KOReader to load it: ☰ > Exit > Restart KOReader."
