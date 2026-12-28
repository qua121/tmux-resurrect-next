#!/usr/bin/env bash
#
# Restores the last save when the tmux server starts, and then saves periodically.
# encore.tmux starts it. It ends when both are switched off, or with the server.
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
	[ -n "$old" ] && [ "$old" != "$$" ] && is_background_script "$old" && kill "$old"
}

is_background_script() { ps -o args= -p "$1" 2>/dev/null | grep -q "background.sh"; } # PID

# Another server does not have this option, and neither has one that is gone.
is_still_in_charge() { [ "$(tmux show-option -gqv "$background_pid_option" 2>/dev/null)" = "$$" ]; }

# tmux reads its configuration before it creates the first session. A session that is
# restored in that time would get in the way of `tmux new -s NAME`.
wait_for_a_session() {
	local tries=0
	until [ -n "$(tmux list-sessions 2>/dev/null)" ]; do
		is_still_in_charge || return 1
		if [ "$tries" -lt 50 ]; then
			sleep 0.1
		else
			# With exit-empty off, there can be a server without a session. Its
			# configuration has been read by now.
			[ -n "$(server)" ] && return
			sleep 2
		fi
		tries=$((tries + 1))
	done
}

# Servers with the same save directory would overwrite each other's saves, so
# only one of them saves periodically: the first one that is still running.
owner_file() { printf '%s' "$RESURRECT_DIR/.server"; }

another_server_is_in_charge() {
	local owner socket pid
	{ IFS= read -r owner; IFS= read -r socket; } 2>/dev/null < "$(owner_file)" || return 1
	[ "$owner" != "$SERVER" ] && [ "$socket" != "$RESURRECT_SOCKET" ] || return 1
	pid="$(command tmux -S "$socket" show-option -gqv "$background_pid_option" 2>/dev/null)"
	[ -n "$pid" ] && is_background_script "$pid"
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
	[ "$((STARTED - ${SERVER#* }))" -le "$delay" ]
}

restore_on_start() {
	[ "$(get_tmux_option "$auto_restore_option" "off")" = "on" ] && [ ! -f "$auto_restore_halt_file" ] || return
	[ -z "$(get_tmux_option "$auto_restore_done_option" "")" ] && [ -f "$(last_resurrect_file)" ] || return
	tmux set-option -g "$auto_restore_done_option" 1
	run_script restore.sh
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
			RESURRECT_SAVE_FOR="$$" run_script save.sh quiet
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
	STARTED="$(date +%s)"
	RESURRECT_SOCKET="${TMUX%%,*}"
	take_over
	wait_for_a_session || return
	SERVER="$(server)"
	[ -n "$SERVER" ] || return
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
