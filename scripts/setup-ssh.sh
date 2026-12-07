#!/usr/bin/env bash
# First-time SSH setup between this computer and the Kindle (safe to re-run).
#
# Before running, on the Kindle: KOReader > top menu > gear > Network > Wi-Fi on >
#   SSH server > tick "Login without password" > tap "SSH server" to start it.
# This script then:
#   1. creates the key in $KINDLE_KEY if it doesn't exist,
#   2. records the Kindle's host key under the alias "kindle-dashboard",
#   3. authorises the key on the Kindle (koreader/settings/SSH/authorized_keys),
#   4. checks key login works.
# Afterwards, on the Kindle: untick "Login without password", tick "Login with key only", restart SSH.
# Run it again with --verify to confirm password-less login is now refused.
. "$(dirname "$0")/common.sh"

AUTH="$KOREADER_DIR/settings/SSH/authorized_keys"
NOPASS_OPTS=(
    -F /dev/null -p "$KINDLE_PORT" -o ConnectTimeout=8 -o LogLevel=ERROR
    -o HostKeyAlias=kindle-dashboard -o UserKnownHostsFile="$KINDLE_KNOWN_HOSTS"
    -o PreferredAuthentications=password,keyboard-interactive -o PubkeyAuthentication=no
    -o NumberOfPasswordPrompts=1
)
nopass_ssh() {
    # KOReader's "Login without password" accepts an empty password; feed one non-interactively.
    SSH_ASKPASS=/usr/bin/true SSH_ASKPASS_REQUIRE=force DISPLAY=:0 ssh "${NOPASS_OPTS[@]}" "$@" "root@$KINDLE_HOST"
}

if [ "${1:-}" = "--verify" ]; then
    if nopass_ssh -o StrictHostKeyChecking=yes true </dev/null 2>/dev/null; then
        echo "WARNING: password-less login is still accepted. On the Kindle: SSH server > untick 'Login without password'." >&2
        exit 1
    fi
    kindle_ssh true </dev/null && echo "OK: key login works and password-less login is refused."
    exit $?
fi

if ! python3 -c "import socket,sys; socket.create_connection(('$KINDLE_HOST', $KINDLE_PORT), 6)" 2>/dev/null; then
    echo "Can't reach $KINDLE_HOST:$KINDLE_PORT. Start KOReader's SSH server and check KINDLE_HOST in .env." >&2
    exit 1
fi

mkdir -p "$(dirname "$KINDLE_KEY")" && chmod 700 "$(dirname "$KINDLE_KEY")"
if [ ! -f "$KINDLE_KEY" ]; then
    ssh-keygen -q -t ed25519 -N '' -C kindle-dashboard -f "$KINDLE_KEY"
    echo "Created key $KINDLE_KEY"
fi
touch "$KINDLE_KNOWN_HOSTS" && chmod 600 "$KINDLE_KNOWN_HOSTS"

if kindle_ssh true </dev/null 2>/dev/null; then
    echo "Key login already works."
else
    echo "Authorising $KINDLE_KEY.pub on the Kindle (first connection records its host key)..."
    nopass_ssh -o StrictHostKeyChecking=accept-new \
        "mkdir -p $(dirname "$AUTH") && touch $AUTH && { [ ! -s $AUTH ] || [ -z \"\$(tail -c1 $AUTH)\" ] || echo >> $AUTH; } && cat >> $AUTH" \
        < "$KINDLE_KEY.pub" || {
        echo "Password-less login failed. On the Kindle, tick 'Login without password' and (re)start the SSH server." >&2
        exit 1
    }
    kindle_ssh true </dev/null || { echo "Key login still fails; see docs/ssh.md." >&2; exit 1; }
    echo "Key login works."
fi
cat <<EOF

Next, on the Kindle: SSH server > untick "Login without password", tick "Login with key only", restart SSH.
Then run: scripts/setup-ssh.sh --verify
EOF
