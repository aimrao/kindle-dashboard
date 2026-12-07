#!/usr/bin/env bash
# Switch the Kindle back to the previously deployed version (kept by scripts/deploy.sh).
# Running it again switches forward again: it swaps the current and backup copies.
# Restart KOReader afterwards (☰ > Exit > Restart KOReader).
. "$(dirname "$0")/common.sh"
require_kindle

BACKUP="$KOREADER_DIR/kindledash-backup"
result=$(kindle_ssh "
    set -e
    cd $KOREADER_DIR
    [ -d $BACKUP/$PLUGIN_NAME ] || { echo NO_BACKUP; exit 0; }
    ver() { sed -n 's/.*version *= *\"\\([^\"]*\\)\".*/\\1/p' \"\$1/_meta.lua\" 2>/dev/null | head -1; }
    old=\$(ver plugins/$PLUGIN_NAME); new=\$(ver $BACKUP/$PLUGIN_NAME)
    rm -rf $BACKUP/swap && mv plugins/$PLUGIN_NAME $BACKUP/swap
    mv $BACKUP/$PLUGIN_NAME plugins/$PLUGIN_NAME
    mv $BACKUP/swap $BACKUP/$PLUGIN_NAME
    echo \"SWAPPED \${old:-1.0.0-or-earlier} \${new:-1.0.0-or-earlier}\"
")
case "$result" in
    NO_BACKUP*) echo "No previous version on the Kindle yet (deploy.sh keeps one after the next deploy)." >&2; exit 1 ;;
    SWAPPED*)
        set -- $result
        echo "Rolled back: v$2 → v$3 (v$2 is kept, run this again to switch back)."
        echo "Restart KOReader to load it: ☰ > Exit > Restart KOReader." ;;
    *) echo "Rollback failed: $result" >&2; exit 1 ;;
esac
