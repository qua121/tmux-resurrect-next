#!/usr/bin/env bash
#
# Shows a menu of the sessions that are in a save but not running, newest first.
# The option @resurrect-restore-session binds it to a key.

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$CURRENT_DIR/variables.sh"
source "$CURRENT_DIR/helpers.sh"

KEYS=123456789abcdefghijklmnoprstuvwxyz

menu_command() { # ARGUMENTS OF restore.sh
	printf '%s' "run-shell \"'$CURRENT_DIR/session_menu.sh' $1\""
}

# A name can contain quotes and more, so the menu passes the number of the entry.
restore_entry() { # SAVE, NUMBER OF THE SESSION IN IT
	local session
	session="$(awk 'BEGIN { FS = "\t" } $1 == "window" && !($2 in seen) { seen[$2]; if (++n == number) { print $2; exit } }' number="$2" "$RESURRECT_DIR/$1")"
	[ -n "$session" ] && exec "$CURRENT_DIR/restore.sh" --session "$session" --file "$RESURRECT_DIR/$1"
}

number_in_save() { # SAVE, SESSION
	awk -v name="$(printf '%s' "$2" | sed 's/\\/\\\\/g')" \
		'BEGIN { FS = "\t" } $1 == "window" && !($2 in seen) { seen[$2]; n++; if ($2 == name) { print n; exit } }' "$1"
}

show_menu() {
	local session file windows running items=() count=0
	running="$NL$(tmux list-sessions -F "#{session_name}")$NL"
	while IFS="$u" read -r session file windows; do
		[[ "$running" == *"$NL$session$NL"* ]] && continue
		[ "$count" -lt "${#KEYS}" ] || break
		[ "$windows" -eq 1 ] && windows="1 window" || windows="$windows windows"
		items+=("$(literal " $session  #[dim]$windows, $(time_of "$file")" | sed 's/##\[dim\]/#[dim]/')" "${KEYS:$count:1}" "$(menu_command "${file##*/} $(number_in_save "$file" "$session")")")
		count=$((count + 1))
	done < <(saved_sessions)
	if [ "$count" -eq 0 ]; then
		say "All saved sessions are running."
	else
		tmux display-menu -T " Restore a session " -x C -y C "${items[@]}"
	fi
}

find_resurrect_dir
if [ "$#" -eq 2 ]; then
	restore_entry "$@"
elif tmux_at_least 3.0; then
	show_menu
else
	tmux command-prompt -p "restore session:" "run-shell \"'$CURRENT_DIR/restore.sh' --session '%%'\""
fi
finish 0
