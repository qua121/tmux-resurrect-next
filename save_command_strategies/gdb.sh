#!/usr/bin/env bash

# "gdb save strategy"
#
# Makes the bash in the pane write its history, and takes the last line of it.

PANE_PID="$1"

main() {
	local file
	[ -n "$PANE_PID" ] || return
	file="$(mktemp "${TMPDIR:-/tmp}/bash_history.XXXXXX")" || return
	gdb -batch --eval "attach $PANE_PID" --eval "call write_history(\"$file\")" --eval 'detach' --eval 'q' >/dev/null 2>&1
	tail -n 1 "$file"
	rm -f "$file"
}
main
