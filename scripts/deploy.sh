#!/usr/bin/env bash
# Copy the dashboard plugin to the Kindle and verify it arrived intact.
#
#   scripts/deploy.sh            # deploy your working copy
#   scripts/deploy.sh v1.0.0     # deploy a released version (any git tag/commit)
#
# The version currently on the Kindle is kept in koreader/kindledash-backup/, so
# scripts/rollback.sh can switch back. Your personal defaults.lua is always included.
# KOReader loads plugins at start-up: restart KOReader afterwards (☰ > Exit > Restart KOReader).
. "$(dirname "$0")/common.sh"
require_kindle

REF="${1:-}"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

if [ -n "$REF" ]; then
    git -C "$ROOT" rev-parse --verify --quiet "$REF^{commit}" >/dev/null || {
        echo "Unknown version '$REF'. Available: $(git -C "$ROOT" tag -l 'v*' | tr '\n' ' ')" >&2
        exit 1
    }
    git -C "$ROOT" archive "$REF" "plugin/$PLUGIN_NAME" | tar -x -C "$STAGE"
    mv "$STAGE/plugin/$PLUGIN_NAME" "$STAGE/$PLUGIN_NAME" && rm -rf "$STAGE/plugin"
else
    cp -R "$ROOT/plugin/$PLUGIN_NAME" "$STAGE/$PLUGIN_NAME"
fi
# Personal defaults are git-ignored, so add them from the working copy.
[ -f "$ROOT/plugin/$PLUGIN_NAME/defaults.lua" ] && cp "$ROOT/plugin/$PLUGIN_NAME/defaults.lua" "$STAGE/$PLUGIN_NAME/"
rm -f "$STAGE/$PLUGIN_NAME"/._* "$STAGE/$PLUGIN_NAME"/.DS_Store

SRC="$STAGE/$PLUGIN_NAME"
for f in "$SRC"/*.lua; do
    luac -p "$f" 2>/dev/null || luajit -bl "$f" >/dev/null || { echo "Syntax error in $f" >&2; exit 1; }
done
VERSION=$(sed -n 's/.*version *= *"\([^"]*\)".*/\1/p' "$SRC/_meta.lua" | head -1)

echo "Deploying $PLUGIN_NAME ${VERSION:+v$VERSION }${REF:+($REF) }to $KINDLE_HOST ..."
BACKUP="$KOREADER_DIR/kindledash-backup"
# COPYFILE_DISABLE stops macOS adding ._ metadata files to the archive.
(cd "$STAGE" && COPYFILE_DISABLE=1 tar -cf - "$PLUGIN_NAME") | kindle_ssh "
    set -e
    cd $KOREADER_DIR/plugins
    rm -rf $PLUGIN_NAME.new && mkdir $PLUGIN_NAME.new
    tar -xf - -C $PLUGIN_NAME.new
    if [ -d $PLUGIN_NAME ]; then
        rm -rf $BACKUP && mkdir -p $BACKUP && mv $PLUGIN_NAME $BACKUP/$PLUGIN_NAME
    fi
    mv $PLUGIN_NAME.new/$PLUGIN_NAME $PLUGIN_NAME && rmdir $PLUGIN_NAME.new"

remote=$(kindle_ssh "cd $KOREADER_DIR/plugins/$PLUGIN_NAME && md5sum *.lua" | sort)
local_sums=$(cd "$SRC" && for f in *.lua; do printf '%s  %s\n' "$(md5 -q "$f" 2>/dev/null || md5sum "$f" | cut -d' ' -f1)" "$f"; done | sort)
if [ "$remote" != "$local_sums" ]; then
    echo "Checksum mismatch after copy:" >&2
    diff <(echo "$local_sums") <(echo "$remote") >&2 || true
    exit 1
fi
prev=$(kindle_ssh "sed -n 's/.*version *= *\"\\([^\"]*\\)\".*/\\1/p' $BACKUP/$PLUGIN_NAME/_meta.lua 2>/dev/null | head -1" || true)
echo "Deployed and verified${VERSION:+ v$VERSION}.${prev:+ Previous version (v$prev) kept for scripts/rollback.sh.}"
echo "Restart KOReader to load it: ☰ > Exit > Restart KOReader."
