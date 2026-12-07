#!/usr/bin/env bash
# Open a shell on the Kindle, or run one command:  scripts/kindle-ssh.sh 'df -h /mnt/us'
. "$(dirname "$0")/common.sh"
require_kindle
if [ "$#" -eq 0 ]; then
    exec ssh -t "${SSH_OPTS[@]/BatchMode=yes/BatchMode=no}" "root@$KINDLE_HOST"
fi
kindle_ssh "$@"
