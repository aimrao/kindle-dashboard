#!/usr/bin/env bash
# Give the Kindle an exact UTC offset, e.g. +05:30 for India.
#
# Why: when the time is set by hand on a Kindle, it invents a custom zone from the entered time,
# often a minute off (e.g. "GMT+05:29"). Its UTC time stays right, but every clock, the dashboard's
# included, then shows the wrong minute. This writes the same two files the Kindle uses for its zone:
#   /var/local/system/tz     (TZif file: KOReader and Linux tools)
#   /var/local/system/tzVar  (KINDLE_TZ=GMT+hh:mm: the Kindle's own UI, read at boot)
# The originals are backed up once next to them.
#
# Usage: scripts/set-timezone.sh [+HH:MM]   (default: this computer's current UTC offset)
#        scripts/set-timezone.sh --restore  (put the Kindle's original files back)
# Then restart KOReader (☰ > Exit > Restart KOReader). The Kindle's own UI follows after a reboot.
. "$(dirname "$0")/common.sh"

TZ_FILE=/var/local/system/tz
TZ_VAR=/var/local/system/tzVar

if [ "${1:-}" = "--restore" ]; then
    require_kindle
    kindle_ssh "
        [ -e $TZ_FILE.kindledash-backup ] || { echo 'No backup on the Kindle; nothing to restore.' >&2; exit 1; }
        cat $TZ_FILE.kindledash-backup > $TZ_FILE
        cat $TZ_VAR.kindledash-backup > $TZ_VAR
        echo \"Restored \$(cat $TZ_VAR). Kindle time now: \$(date)\"
    "
    echo "Restart KOReader to load it: ☰ > Exit > Restart KOReader."
    exit 0
fi

OFFSET="${1:-$(date +%z)}"
if ! [[ "$OFFSET" =~ ^([+-])([0-9]{2}):?([0-9]{2})$ ]]; then
    echo "Usage: $0 [+HH:MM]   e.g. +05:30 (got '$OFFSET')" >&2
    exit 1
fi
SIGN="${BASH_REMATCH[1]}" HH="${BASH_REMATCH[2]}" MM="${BASH_REMATCH[3]}"
require_kindle

# A fixed-offset TZif v2 file, laid out like the ones the Kindle writes itself.
TZIF=$(mktemp)
trap 'rm -f "$TZIF"' EXIT
python3 - "$SIGN" "$HH" "$MM" "$TZIF" <<'PY'
import struct, sys
sign, hh, mm, out = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
if hh > 14 or mm >= 60:
    sys.exit(f"Not a UTC offset: {sign}{hh:02d}:{mm:02d}")
utoff = (1 if sign == "+" else -1) * (hh * 3600 + mm * 60)
abbr = f"{sign}{hh:02d}{mm:02d}".encode()
posix = f"<{abbr.decode()}>{'-' if sign == '+' else '+'}{hh}:{mm:02d}".encode()  # POSIX sign is inverted
def block(times, width):
    header = b"TZif2" + b"\0" * 15 + struct.pack(">6l", 1, 1, 0, len(times), 1, len(abbr) + 1)
    data = b"".join(struct.pack(">l" if width == 4 else ">q", t) for t in times)
    data += b"\0" * len(times) + struct.pack(">lBB", utoff, 0, 0) + abbr + b"\0" + b"\0\0"
    return header + data
with open(out, "wb") as f:
    f.write(block([], 4) + block([-2208988800], 8) + b"\n" + posix + b"\n")
PY

kindle_ssh "
    set -e
    [ -e $TZ_FILE.kindledash-backup ] || cp -p $TZ_FILE $TZ_FILE.kindledash-backup
    [ -e $TZ_VAR.kindledash-backup ] || cp -p $TZ_VAR $TZ_VAR.kindledash-backup
    cat > $TZ_FILE
    echo KINDLE_TZ=GMT$SIGN$HH:$MM > $TZ_VAR
    echo \"Kindle time zone: GMT$SIGN$HH:$MM (was \$(cut -d= -f2 $TZ_VAR.kindledash-backup)). Kindle time now: \$(date)\"
" < "$TZIF"
echo "Restart KOReader to load it: ☰ > Exit > Restart KOReader. The Kindle's own UI follows after a reboot."
