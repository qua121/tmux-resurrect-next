#!/usr/bin/env bash
#
# Restores the last save when the tmux server starts, and then saves periodically.
# resurrect.tmux starts it. It ends when both are switched off, or with the server.
#
# The original tmux-continuum put its timer into the status line. It stopped
# without a word when a theme replaced the status line, when the status line was
# off, or when no client was attached.

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$CURRENT_DIR/variables.sh"
source "$CURRENT_DIR/helpers.sh"

server() { tmux display-message -p "#{pid} #{start_time}" 2>/dev/null; }

# --- one of us, and one server ---

# Reloading the configuration starts this script again. The new one takes over,
# because the plugin may have been updated.
take_over() {
	local old
	old="$(get_tmux_option "$background_pid_option" "")"
	tmux set-option -gq "$background_pid_option" "$$"
	[ -n "$old" ] && [ "$old" != "$$" ] && ps -o args= -p "$old" 2>/dev/null | grep -q "background.sh" && kill "$old"
}

is_still_in_charge() {
	[ "$(server)" = "$SERVER" ] && [ "$(get_tmux_option "$background_pid_option" "")" = "$$" ]
}

# Servers with the same save directory would overwrite each other's saves, so
# only one of them saves periodically: the first one that is still running.
owner_file() { printf '%s' "$RESURRECT_DIR/.server"; }

another_server_is_in_charge() {
	local owner socket
	{ IFS= read -r owner; IFS= read -r socket; } 2>/dev/null < "$(owner_file)" || return 1
	[ "$owner" != "$SERVER" ] && [ "$(command tmux -S "$socket" display-message -p "#{pid} #{start_time}" 2>/dev/null)" = "$owner" ]
}

claim_directory() {
	local owner=""
	another_server_is_in_charge && return 1
	mkdir -p "$RESURRECT_DIR" || return
	[ -f "$(owner_file)" ] && IFS= read -r owner < "$(owner_file)"
	if [ "$owner" != "$SERVER" ] && [ -f "$(last_resurrect_file)" ]; then
		# Periodic saves of this server will replace the last save. Keep the one
		# from before the restart within reach, in case it was not restored yet.
		point_to "$(previous_resurrect_file)" "$(readlink "$(last_resurrect_file)")"
	fi
	printf '%s\n%s\n' "$SERVER" "$RESURRECT_SOCKET" > "$(owner_file)"
}

# --- automatic restore ---

server_just_started() {
	local delay
	delay="$(get_tmux_option "$auto_restore_max_delay_option" "$default_auto_restore_max_delay")"
	[ "$(($(date +%s) - ${SERVER#* }))" -le "$delay" ]
}

restore_on_start() {
	[ "$(get_tmux_option "$auto_restore_option" "off")" = "on" ] && [ ! -f "$auto_restore_halt_file" ] || return
	[ -f "$(last_resurrect_file)" ] || return
	# The configuration may not be read to its end yet, and the first session may
	# not be there.
	sleep 1
	"$CURRENT_DIR/restore.sh"
}

# --- periodic save ---

# Seconds between two saves, 0 when periodic saves are off.
interval() {
	local value
	value="$(get_tmux_option "$auto_save_interval_option" "0")"
	case "$value" in
		*[!0-9s]* | s* | "") echo 0 ;;
		*s) echo "${value%s}" ;;
		*) echo "$((value * 60))" ;;
	esac
}

save_periodically() {
	local seconds last wait
	while is_still_in_charge; do
		seconds="$(interval)"
		[ "$seconds" -gt 0 ] || return
		last="$(get_tmux_option "$last_save_time_option" "0")"
		wait=$((last + seconds - $(date +%s)))
		if [ "$wait" -le 0 ]; then
			"$CURRENT_DIR/save.sh" quiet
			# also after a failed save, to not try again all the time
			tmux set-option -gq "$last_save_time_option" "$(date +%s)"
		else
			# in short steps, to notice a changed interval
			[ "$wait" -gt 15 ] && wait=15
			sleep "$wait"
		fi
	done
}

main() {
	exec >/dev/null 2>&1
	RESURRECT_SOCKET="${TMUX%%,*}"
	export RESURRECT_SOCKET
	SERVER="$(server)"
	[ -n "$SERVER" ] || return
	take_over
	find_resurrect_dir
	[ "$(interval)" -gt 0 ] || [ "$(get_tmux_option "$auto_restore_option" "off")" = "on" ] || return
	claim_directory || return
	# The first save comes one interval after the start, not at once: until then
	# there is time to restore the last one.
	[ -n "$(get_tmux_option "$last_save_time_option" "")" ] || tmux set-option -gq "$last_save_time_option" "$(date +%s)"
	server_just_started && restore_on_start
	save_periodically
}
main
exit 0
