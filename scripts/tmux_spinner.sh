#!/usr/bin/env bash
#
# Shows a message with a spinner in the status line until it is killed.
# Usage: tmux_spinner.sh "Working..." &

MESSAGE="$1"
SPIN='-\|/'

i=0
while true; do
	i=$(((i + 1) % 4))
	tmux display-message " ${SPIN:$i:1} $MESSAGE" || exit
	sleep 0.1
done
