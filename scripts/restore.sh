#!/usr/bin/env bash
#
# Restores sessions, windows and panes from a save.
#
# Usage: restore.sh [--session NAME] [--file FILE] [quiet|terminal]
#   --session NAME  restore only this session, from the newest save that has it
#   --file FILE     restore from this save instead of the last one
#   quiet, terminal as for save.sh
#
# What already exists is left alone: running this twice changes nothing.

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$CURRENT_DIR/variables.sh"
source "$CURRENT_DIR/helpers.sh"
source "$CURRENT_DIR/pane_commands.sh"
source "$CURRENT_DIR/process_restore_helpers.sh"
source "$CURRENT_DIR/spinner_helpers.sh"

SAVE_FILE=""
ONLY=""
OUTPUT=""
while [ "$#" -gt 0 ]; do
	case "$1" in
		--session) ONLY="$2"; shift ;;
		--file) SAVE_FILE="$2"; shift ;;
		*) OUTPUT="$1" ;;
	esac
	shift
done

# Windows are created next to this one, which keeps a new session alive until
# they are there.
PLACEHOLDER_INDEX=99999

# --- reading the save ------------------------------------------------------

is_wanted() { [ -z "$ONLY" ] || [ "$1" = "$ONLY" ]; } # SESSION

# Undoes the escaping of directories. The original escapes spaces, too.
unescape() {
	case "$1" in
		*\\*) printf '%s' "$1" | sed 's/\\\(.\)/\1/g' ;;
		*) printf '%s' "$1" ;;
	esac
}

# Reads the save into arrays: one element per pane, window and session.
read_save() {
	local type f1 f2 f3 f4 f5 f6 f7 f8 f9 f10
	PANE_SESSION=() PANE_WINDOW=() PANE_INDEX=() PANE_TITLE=() PANE_DIR=() PANE_ACTIVE=() PANE_COMMAND=() PANE_ID=()
	WINDOW_SESSION=() WINDOW_INDEX=() WINDOW_NAME=() WINDOW_FLAGS=() WINDOW_LAYOUT=() WINDOW_RENAME=() WINDOW_ID=()
	PATH_SESSION=() PATH_DIR=() INEXACT="$NL"
	COPY_NAME=() COPY_OF=() COPY_LAST=() COPY_ACTIVE=()
	STATE_SESSION="" STATE_LAST_SESSION="" IS_OURS=""
	# shellcheck disable=SC2034 # f9 is the name of the program, f10 its command line
	while IFS="$u" read -r type f1 f2 f3 f4 f5 f6 f7 f8 f9 f10; do
		case "$type" in
			pane)
				is_wanted "$f1" || continue
				if [[ "$f6" == :* ]] && [[ "$f7" == [01] ]]; then
					# The original lost its place at an empty title. The directory is
					# still there, the command is not.
					f10="" f8="$f7" f7="$f6" f6=""
				fi
				PANE_SESSION+=("$f1") PANE_WINDOW+=("$f2") PANE_INDEX+=("$f5") PANE_TITLE+=("$f6")
				PANE_DIR+=("$(unescape "${f7#:}")") PANE_ACTIVE+=("$f8") PANE_COMMAND+=("${f10#:}") PANE_ID+=("")
				;;
			window)
				is_wanted "$f1" || continue
				WINDOW_SESSION+=("$f1") WINDOW_INDEX+=("$f2") WINDOW_NAME+=("${f3#:}") WINDOW_FLAGS+=("${f5#:}")
				WINDOW_LAYOUT+=("$f6") WINDOW_RENAME+=("${f7:-:}") WINDOW_ID+=("")
				;;
			session)
				IS_OURS=1
				PATH_SESSION+=("$f1") PATH_DIR+=("$(unescape "${f2#:}")")
				;;
			inexact)
				INEXACT="$INEXACT$f1$u$f2$u$f3$u${f4#:}$NL"
				;;
			grouped_session)
				is_wanted "$f1" || continue
				COPY_NAME+=("$f1") COPY_OF+=("$f2") COPY_LAST+=("${f3#:}") COPY_ACTIVE+=("${f4#:}")
				;;
			state)
				STATE_SESSION="$f1" STATE_LAST_SESSION="$f2"
				;;
		esac
	done < <(tr "$d" "$u" < "$1")
}

# --- what is there already -------------------------------------------------

take_inventory() {
	EXISTING_PANES="$NL$(query list-panes -a -F "#{session_name}$d#{window_index}$d#{pane_index}")$NL"
	EXISTING_WINDOWS="$NL$(query list-windows -a -F "#{session_name}$d#{window_index}$d#{window_id}")$NL"
	SESSIONS="$NL$(query list-sessions -F "#{session_name}$d#{session_id}")$NL"
	NEW_SESSIONS="$NL"
}

pane_existed() { [[ "$EXISTING_PANES" == *"$NL$1$u$2$u$3$NL"* ]]; }

# Prints the id of a window that was there before the restore.
existing_window() { # SESSION, WINDOW INDEX
	local rest="${EXISTING_WINDOWS#*"$NL$1$u$2$u"}"
	[ "$rest" != "$EXISTING_WINDOWS" ] && printf '%s' "${rest%%"$NL"*}"
}

session_id() { # NAME
	local rest="${SESSIONS#*"$NL$1$u"}"
	[ "$rest" != "$SESSIONS" ] && printf '%s' "${rest%%"$NL"*}"
}

is_new_session() { [[ "$NEW_SESSIONS" == *"$NL$1$NL"* ]]; }

# A server that was just started has a single pane with nothing but a shell in
# it. Its session makes room for the saved ones.
find_bootstrap_session() {
	local history started age patience=0
	BOOTSTRAP_ID="" BOOTSTRAP_NAME="" BOOTSTRAP_PANE="" BOOTSTRAP_IS_RENAMED=""
	[ -z "$(get_tmux_option "$overwrite_option" "")" ] && [ -z "$ONLY" ] || return
	[ "$(tmux list-panes -a | wc -l)" -eq 1 ] || return
	IFS="$u" read -r BOOTSTRAP_ID BOOTSTRAP_NAME BOOTSTRAP_PANE history started < <(
		query list-panes -a -F "#{session_id}$d#{session_name}$d#{pane_id}$d#{history_size}$d#{start_time}")
	age=$(($(date +%s) - ${started:-0}))
	[ "$age" -le 10 ] && patience=5
	# It is not that session if it came from a save, or holds output that would be missed.
	if [ -n "$(tmux show-option -qv -t "$BOOTSTRAP_ID" "$restored_option")" ] ||
		{ [ "$history" -gt 0 ] && [ "$age" -gt 60 ]; } ||
		! bootstrap_is_unused "$patience"; then
		BOOTSTRAP_ID=""
	fi
}

# Is there nothing but an idle shell in it?
bootstrap_is_unused() { # SECONDS TO WAIT FOR A SHELL THAT IS JUST STARTING
	local pane pid more
	{ IFS="$u" read -r pane pid; read -r more; } < <(query list-panes -s -t "$BOOTSTRAP_ID" -F "#{pane_id}$d#{pane_pid}")
	[ "$pane" = "$BOOTSTRAP_PANE" ] && [ -z "$more" ] || return 1
	# This script may be what runs there.
	[ "$TMUX_PANE" = "$pane" ] && { [ -t 0 ] || [ -t 1 ]; } && return 0
	becomes_idle "$pid" "$1"
}

is_saved_session() {
	local name
	for name in "${PANE_SESSION[@]}"; do [ "$name" = "$1" ] && return 0; done
	return 1
}

# --- names ---

# Some versions of tmux store "\" as "\\" and "$" as "\$" in names. A saved name
# is already in that form and would get longer with every restore.
fix_name() { # session|window, ID, SAVED NAME
	[[ "$3" == *\\* ]] || return
	[ "$(query display-message -p -t "$2" "#{$1_name}")" = "$3" ] ||
		tmux "rename-$1" -t "$2" -- "$(literal "$(printf '%s' "$3" | sed 's/\\\([\\$]\)/\1/g')")"
}

# --- layouts ---

# tmux 3.3 and 3.3a crash, with all sessions, when the checksum of a layout is wrong.
# That happens when a save is damaged, or comes from tmux 3.8, which writes JSON.
# Other versions report an error.
is_safe_layout() {
	local text="${1#*,}" sum=0 code i regex='^[0-9a-f]{4},[0-9]+x[0-9]+,'
	[ "$TMUX_VERSION" = "3.3" ] || return 0
	[[ "$1" =~ $regex ]] || return 1
	for ((i = 0; i < ${#text}; i++)); do
		printf -v code '%d' "'${text:$i:1}"
		sum=$(((((sum >> 1) + ((sum & 1) << 15)) + code) & 65535))
	done
	[ "$((16#${1%%,*}))" -eq "$sum" ]
}

apply_layout() { # WINDOW ID, LAYOUT
	is_safe_layout "$2" && tmux select-layout -t "$1" "$2" >/dev/null
}

# --- creating sessions, windows and panes ----------------------------------

# Sets PANE_START to the command that shows the saved contents of a pane and then
# becomes its shell, or to nothing when there are no contents.
find_pane_start() { # SESSION, WINDOW INDEX, PANE INDEX
	local file
	PANE_START=""
	[ -n "$CONTENTS_DIR" ] || return
	file="$CONTENTS_DIR/$(pane_contents_name "$1" "$2" "$3")"
	[ -f "$file" ] || return
	quote_argument "$file"
	PANE_START="cat $QUOTED; rm -f $QUOTED; exec $SHELL_COMMAND"
}

# What tmux starts in a new pane: default-command, or a login shell.
find_shell_command() {
	local shell command
	shell="$(get_tmux_option "default-shell" "/bin/sh")"
	command="$(get_tmux_option "default-command" "")"
	if [ -n "$command" ]; then
		quote_argument "$command"
		SHELL_COMMAND="$shell -c $QUOTED"
	else
		case "${shell##*/}" in
			bash | zsh) SHELL_COMMAND="-l $shell" ;; # "exec -l" of these two shells
			*) SHELL_COMMAND="$shell -l" ;;
		esac
	fi
}

saved_path_of() { # SESSION
	local i
	for ((i = 0; i < ${#PATH_SESSION[@]}; i++)); do
		[ "${PATH_SESSION[$i]}" = "$1" ] && { printf '%s' "${PATH_DIR[$i]}"; return; }
	done
}

new_session() { # NAME, DIRECTORY, SIZE
	tmux new-session -d -P -F "#{session_id} #{window_id}" -s "$(literal "$1")" \
		-c "$(literal "$2")" -x "${3%x*}" -y "${3#*x}" cat
}

create_session() { # NAME, LAYOUT OF ITS FIRST WINDOW, DIRECTORY OF ITS FIRST PANE
	local path size="80x24" ids regex='^[0-9a-f]+,([0-9]+x[0-9]+),' regex_json='"w":([0-9]+),"h":([0-9]+)'
	path="$(saved_path_of "$1")"
	path="${path:-$3}"
	if [[ "$2" =~ $regex ]]; then # b25d,200x50,0,0...
		size="${BASH_REMATCH[1]}"
	elif [[ "$2" =~ $regex_json ]]; then # {"V":2,"L":{"t":"p","w":200,"h":50...
		size="${BASH_REMATCH[1]}x${BASH_REMATCH[2]}"
	fi
	# Before tmux 3.7 a session name could not contain "." or ":".
	ids="$(new_session "$1" "${path:-$HOME}" "$size" || new_session "${1//[.:]/_}" "${path:-$HOME}" "$size")"
	[ -n "$ids" ] || return
	fix_name session "${ids%% *}" "$1"
	tmux set-option -t "${ids%% *}" "$restored_option" 1 \; \
		move-window -s "${ids#* }" -t "${ids%% *}:$PLACEHOLDER_INDEX"
	SESSIONS="$SESSIONS$1$u${ids%% *}$NL"
	NEW_SESSIONS="$NEW_SESSIONS$1$NL"
	PLACEHOLDERS="$PLACEHOLDERS $ids"
}

# Sets NEW_IDS to "PANE_ID WINDOW_ID".
create_window() { # SESSION ID, WINDOW INDEX, DIRECTORY, START COMMAND
	NEW_IDS="$(tmux new-window -d -P -F "#{pane_id} #{window_id}" -t "$1:$2" -c "$(literal "$3")" ${4:+"$4"})"
}

create_pane() { # PANE ID TO SPLIT, DIRECTORY, START COMMAND
	NEW_IDS="$(tmux split-window -d -P -F "#{pane_id} #{window_id}" -t "$1" -c "$(literal "$2")" ${3:+"$3"})" || return
	# so that there is space for the next one
	tmux select-layout -t "${NEW_IDS#* }" tiled >/dev/null
}

layout_of() { # SESSION, WINDOW INDEX
	local i
	for ((i = 0; i < ${#WINDOW_ID[@]}; i++)); do
		[ "${WINDOW_SESSION[$i]}" = "$1" ] && [ "${WINDOW_INDEX[$i]}" = "$2" ] && { printf '%s' "${WINDOW_LAYOUT[$i]}"; return; }
	done
}

restore_panes() {
	local i session window dir command window_id="" pane_id="" previous=""
	PANE_START_LATER=()
	for ((i = 0; i < ${#PANE_ID[@]}; i++)); do
		session="${PANE_SESSION[$i]}" window="${PANE_WINDOW[$i]}" dir="${PANE_DIR[$i]}"
		dir="${dir/#\~/$HOME}"
		if [ "$session$u$window" != "$previous" ]; then
			previous="$session$u$window"
			window_id="$(existing_window "$session" "$window")"
			pane_id=""
			if [ -n "$window_id" ]; then
				pane_id="$(tmux list-panes -t "$window_id" -F "#{pane_id}" | tail -n 1)"
				ACTIVE_BEFORE="$ACTIVE_BEFORE $(tmux display-message -p -t "$window_id" "#{pane_id}")"
			fi
		fi
		pane_existed "$session" "$window" "${PANE_INDEX[$i]}" && continue
		# Contents wait until the pane has its final size. In a smaller one, the first
		# lines would end up in the history.
		find_pane_start "$session" "$window" "${PANE_INDEX[$i]}"
		PANE_START_LATER[$i]="$PANE_START"
		command="${PANE_START:+cat}"
		if [ -n "$pane_id" ]; then
			create_pane "$pane_id" "$dir" "$command" || continue
			[ -n "$window_id" ] && extend_window "$window_id" "$(layout_of "$session" "$window")"
		else
			[ -n "$(session_id "$session")" ] || create_session "$session" "$(layout_of "$session" "$window")" "$dir" || continue
			create_window "$(session_id "$session")" "$window" "$dir" "$command" || continue
			remember_new_window "$session" "$window" "${NEW_IDS#* }"
		fi
		pane_id="${NEW_IDS%% *}"
		PANE_ID[$i]="$pane_id"
	done
}

# Panes that were missing in a window that is still there.
extend_window() { # WINDOW ID, LAYOUT
	# If the window has the saved number of panes again, it fits the saved layout.
	apply_layout "$1" "$2" 2>/dev/null
}

remember_new_window() { # SESSION, WINDOW INDEX, WINDOW ID
	local i
	for ((i = 0; i < ${#WINDOW_ID[@]}; i++)); do
		[ "${WINDOW_SESSION[$i]}" = "$1" ] && [ "${WINDOW_INDEX[$i]}" = "$2" ] && WINDOW_ID[$i]="$3"
	done
}

remove_placeholders() {
	local session_id window_id
	# shellcheck disable=SC2086 # pairs of ids
	set -- $PLACEHOLDERS
	while [ "$#" -gt 0 ]; do
		session_id="$1" window_id="$2"
		shift 2
		# Closing it must not renumber the windows.
		tmux set-option -t "$session_id" renumber-windows off \; \
			kill-window -t "$window_id" \; \
			set-option -u -t "$session_id" renumber-windows
	done
}

# --- their properties ------------------------------------------------------

# Only what was created here is changed. Windows that were there before keep
# their name, layout and focus.
restore_windows() {
	local i id
	for ((i = 0; i < ${#WINDOW_ID[@]}; i++)); do
		id="${WINDOW_ID[$i]}"
		[ -n "$id" ] || continue
		apply_layout "$id" "${WINDOW_LAYOUT[$i]}"
		tmux rename-window -t "$id" -- "$(literal "${WINDOW_NAME[$i]}")"
		fix_name window "$id" "${WINDOW_NAME[$i]}"
		if [ "${WINDOW_RENAME[$i]}" = ":" ]; then
			tmux set-window-option -u -t "$id" automatic-rename
		else
			tmux set-window-option -t "$id" automatic-rename "${WINDOW_RENAME[$i]}"
		fi >/dev/null
	done
}

restore_contents() {
	local i
	for ((i = 0; i < ${#PANE_ID[@]}; i++)); do
		[ -n "${PANE_ID[$i]}" ] && [ -n "${PANE_START_LATER[$i]}" ] &&
			tmux respawn-pane -k -t "${PANE_ID[$i]}" -c "$(literal "${PANE_DIR[$i]/#\~/$HOME}")" "${PANE_START_LATER[$i]}"
	done
}

restore_titles() {
	local i id
	for ((i = 0; i < ${#PANE_ID[@]}; i++)); do
		[ -n "${PANE_ID[$i]}" ] && tmux select-pane -t "${PANE_ID[$i]}" -T "$(literal "${PANE_TITLE[$i]}")"
	done
	# Before tmux 2.8 that also made the pane the active one.
	for id in $ACTIVE_BEFORE; do tmux select-pane -t "$id"; done
}

# A hook may have replaced a command after it was marked as inexact. Then it counts.
is_marked_inexact() { # NUMBER OF THE PANE
	[[ "$INEXACT" == *"$NL${PANE_SESSION[$1]}$u${PANE_WINDOW[$1]}$u${PANE_INDEX[$1]}$u${PANE_COMMAND[$1]}$NL"* ]]
}

restore_processes() {
	local i inexact
	load_restore_list || return
	for ((i = 0; i < ${#PANE_ID[@]}; i++)); do
		[ -n "${PANE_ID[$i]}" ] || continue
		inexact=""
		# The original saves without quotes and without a mark.
		if is_marked_inexact "$i" || { [ -z "$IS_OURS" ] && ! is_exact "${PANE_COMMAND[$i]}"; }; then
			inexact=1
		fi
		restore_pane_process "${PANE_ID[$i]}" "${PANE_COMMAND[$i]}" "${PANE_DIR[$i]}" "$inexact"
	done
}

restore_active_panes() {
	local i
	for ((i = 0; i < ${#PANE_ID[@]}; i++)); do
		[ -n "${PANE_ID[$i]}" ] && [ "${PANE_ACTIVE[$i]}" = "1" ] && tmux select-pane -t "${PANE_ID[$i]}"
	done
	for ((i = 0; i < ${#WINDOW_ID[@]}; i++)); do
		[ -n "${WINDOW_ID[$i]}" ] && [[ "${WINDOW_FLAGS[$i]}" == *Z* ]] && tmux resize-pane -Z -t "${WINDOW_ID[$i]}"
	done
}

# Selects the last window first and then the active one, so that tmux knows both.
restore_active_windows() {
	local i flag
	for flag in - '\*'; do
		for ((i = 0; i < ${#WINDOW_ID[@]}; i++)); do
			# shellcheck disable=SC2053 # the flag is a pattern
			if [ -n "${WINDOW_ID[$i]}" ] && is_new_session "${WINDOW_SESSION[$i]}" && [[ "${WINDOW_FLAGS[$i]}" == *$flag* ]]; then
				tmux select-window -t "$(session_id "${WINDOW_SESSION[$i]}"):${WINDOW_INDEX[$i]}"
			fi
		done
	done
}

# Sessions of a group show the same windows, each with its own active window.
restore_grouped_sessions() {
	local i id index
	for ((i = 0; i < ${#COPY_NAME[@]}; i++)); do
		[ -z "$(session_id "${COPY_NAME[$i]}")" ] && id="$(session_id "${COPY_OF[$i]}")" && [ -n "$id" ] || continue
		id="$(tmux new-session -d -P -F "#{session_id}" -s "$(literal "${COPY_NAME[$i]}")" -t "$id")" || continue
		SESSIONS="$SESSIONS${COPY_NAME[$i]}$u$id$NL"
		for index in "${COPY_LAST[$i]}" "${COPY_ACTIVE[$i]}"; do
			[ -n "$index" ] && tmux select-window -t "$id:$index"
		done
	done
}

# --- clients ---------------------------------------------------------------

show_session() { # CLIENT, SESSION NAME
	local id
	id="$(session_id "$2")"
	[ -n "$id" ] && tmux switch-client -c "$1" -t "$id"
}

# Moves the clients of a new server to the restored sessions, and removes the
# session they were in unless the user gave it a name.
replace_bootstrap_session() {
	local client target="$BOOTSTRAP_NAME" last="" name="$BOOTSTRAP_NAME" n=1 shell_pid
	[ -n "$BOOTSTRAP_ID" ] || return
	if [[ "$BOOTSTRAP_NAME" != *[!0-9]* ]]; then
		target="$STATE_SESSION" last="$STATE_LAST_SESSION"
		[ -n "$(session_id "$target")" ] || target="${PANE_SESSION[0]}"
	elif ! is_saved_session "$BOOTSTRAP_NAME"; then
		return
	fi
	if [ -z "$(session_id "$target")" ] || ! bootstrap_is_unused 1; then
		# Nothing was restored that could replace it, or somebody works in it by now.
		[ -n "$BOOTSTRAP_IS_RENAMED" ] || return
		while [ -n "$(session_id "$name")" ]; do n=$((n + 1)) name="$BOOTSTRAP_NAME-$n"; done
		tmux rename-session -t "$BOOTSTRAP_ID" "$(literal "$name")"
		return
	fi
	while IFS= read -r client; do
		[ -n "$last" ] && show_session "$client" "$last"
		show_session "$client" "$target"
	done < <(tmux list-clients -t "$BOOTSTRAP_ID" -F "#{client_name}")
	if [ "$TMUX_PANE" != "$BOOTSTRAP_PANE" ]; then
		tmux kill-session -t "$BOOTSTRAP_ID"
		return
	fi
	# This script runs there. It loses its terminal, but it is not done yet.
	trap '' HUP
	exec >/dev/null
	shell_pid="$(tmux display-message -p -t "$BOOTSTRAP_PANE" "#{pane_pid}")"
	tmux kill-session -t "$BOOTSTRAP_ID"
	# The signals for that come a bit later, and end any tmux command that runs then.
	# There are no more of them when the shell is gone.
	while [ -n "$shell_pid" ] && kill -0 "$shell_pid" 2>/dev/null && [ "$n" -le 20 ]; do
		n=$((n + 1))
		sleep 0.05
	done
}

# A single session is restored because somebody wants to work in it.
show_requested_session() {
	local client
	[ -n "$ONLY" ] && [ -n "$TMUX" ] && [ -z "$OTHER_SERVER" ] || return
	client="$(tmux display-message -p "#{client_name}")"
	[ -n "$client" ] && show_session "$client" "$ONLY"
}

# --- main ------------------------------------------------------------------

restore_all() {
	find_bootstrap_session
	if [ -n "$BOOTSTRAP_ID" ] && is_saved_session "$BOOTSTRAP_NAME"; then
		# tmux 2.7 does this, but reports an error.
		tmux rename-session -t "$BOOTSTRAP_ID" "__resurrect_$$"
		BOOTSTRAP_IS_RENAMED=1
	fi
	take_inventory
	PLACEHOLDERS="" ACTIVE_BEFORE="" CONTENTS_DIR=""
	# There is one archive, which belongs to the last save.
	if capture_pane_contents_option_on && [ -f "$(pane_contents_archive_file)" ] && cmp -s "$SAVE_FILE" "$(last_resurrect_file)"; then
		rm -rf "$RESURRECT_DIR/restore/pane_contents"
		mkdir -p "$RESURRECT_DIR/restore"
		gzip -dc "$(pane_contents_archive_file)" | tar xf - -C "$RESURRECT_DIR/restore"
		CONTENTS_DIR="$RESURRECT_DIR/restore/pane_contents"
		find_shell_command
	fi
	restore_panes
	restore_windows
	restore_contents
	restore_titles
	remove_placeholders
	execute_hook "pre-restore-pane-processes"
	restore_processes
	restore_active_panes
	restore_active_windows
	restore_grouped_sessions
	replace_bootstrap_session
	show_requested_session
}

main() {
	supported_tmux_version_ok || return 1
	find_resurrect_dir
	keep_errors_in "restore"
	if [ -z "$SAVE_FILE" ] && [ -n "$ONLY" ]; then
		SAVE_FILE="$(saved_sessions | NAME="$ONLY" awk -v u="$u" 'BEGIN { FS = u } $1 "" == ENVIRON["NAME"] "" { print $2; exit }')"
		if [ -z "$SAVE_FILE" ]; then
			say "Nothing to restore: no save has a session called $ONLY."
			return 1
		fi
	fi
	SAVE_FILE="${SAVE_FILE:-$(last_resurrect_file)}"
	if [ ! -f "$SAVE_FILE" ]; then
		say "Nothing to restore: $SAVE_FILE does not exist."
		return 1
	fi
	if ! lock 30; then
		say "Not restored: another save or restore is still running."
		return 1
	fi
	trap 'stop_spinner; unlock' EXIT
	execute_hook "pre-restore-all"
	read_save "$SAVE_FILE"
	if [ "${#PANE_ID[@]}" -eq 0 ]; then
		say "Nothing to restore: there is no pane in $SAVE_FILE."
		return 1
	fi
	start_spinner "Restoring..."
	restore_all
	execute_hook "post-restore-all"
	stop_spinner
	say "Tmux restore complete!"
}
main
finish "$?"
