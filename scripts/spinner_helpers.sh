# shellcheck shell=bash
# Shows that a save or restore is at work, for users who started it with a key.

start_spinner() {
	[ -z "$OUTPUT" ] && is_anybody_watching || return 0
	"$CURRENT_DIR/tmux_spinner.sh" "$1" &
	SPINNER_PID=$!
}

stop_spinner() {
	[ -n "$SPINNER_PID" ] || return 0
	kill "$SPINNER_PID" 2>/dev/null
	wait "$SPINNER_PID" 2>/dev/null
	SPINNER_PID=""
}
