#!/usr/bin/env bash
# Shared settings for the scripts. Values come from ../.env when present.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "$ROOT/.env" ]; then
    set -a
    # shellcheck disable=SC1091
    . "$ROOT/.env"
    set +a
fi

KINDLE_HOST="${KINDLE_HOST:-}"
if [ -z "$KINDLE_HOST" ]; then
    echo "Set KINDLE_HOST in $ROOT/.env (copy .env.example). KOReader shows the IP when you start its SSH server." >&2
    exit 1
fi
KINDLE_PORT="${KINDLE_PORT:-2222}"
KINDLE_KEY="${KINDLE_KEY:-$HOME/.ssh/kindle_dashboard_ed25519}"
KINDLE_KNOWN_HOSTS="${KINDLE_KNOWN_HOSTS:-$HOME/.ssh/kindle_dashboard_known_hosts}"
KOREADER_DIR="/mnt/us/koreader"
PLUGIN_NAME="kindledash.koplugin"

# HostKeyAlias keeps host-key checking stable when the Kindle gets a new IP from DHCP.
SSH_OPTS=(
    -F /dev/null -p "$KINDLE_PORT" -i "$KINDLE_KEY"
    -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=8
    -o HostKeyAlias=kindle-dashboard -o StrictHostKeyChecking=yes
    -o UserKnownHostsFile="$KINDLE_KNOWN_HOSTS"
)

kindle_ssh() {
    ssh "${SSH_OPTS[@]}" "root@$KINDLE_HOST" "$@"
}

require_kindle() {
    if [ ! -f "$KINDLE_KEY" ]; then
        echo "SSH key not found: $KINDLE_KEY (see docs/ssh.md)" >&2
        exit 1
    fi
    if ! kindle_ssh true </dev/null 2>/dev/null; then
        cat >&2 <<EOF
Cannot reach the Kindle at $KINDLE_HOST:$KINDLE_PORT.
On the Kindle: open KOReader > Network > SSH server and start it.
If the IP changed, set KINDLE_HOST in .env (the SSH popup shows the IP).
EOF
        exit 1
    fi
}
