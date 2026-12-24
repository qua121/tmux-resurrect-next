#!/usr/bin/env bash

# "linux_procfs save strategy"
#
# Reads the command of the first child of the pane's shell from /proc.
# The default strategy does this too, and also finds out which child is in the
# foreground.

PANE_PID="$1"

main() {
	local pid argument
	[ -n "$PANE_PID" ] || return
	pid="$(pgrep -P "$PANE_PID" | head -n 1)"
	[ -n "$pid" ] || return
	while IFS= read -r -d '' argument; do
		printf '%q ' "$argument"
	done < "/proc/$pid/cmdline"
}
main
