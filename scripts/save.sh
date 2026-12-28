#!/usr/bin/env bash
#
# Saves the sessions, windows and panes of the tmux server.
#
# Usage: save.sh [quiet|terminal]
#   quiet     print nothing
#   terminal  print messages to the terminal instead of the status line

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$CURRENT_DIR/variables.sh"
source "$CURRENT_DIR/helpers.sh"
source "$CURRENT_DIR/pane_commands.sh"
source "$CURRENT_DIR/spinner_helpers.sh"

OUTPUT="$1"

# Everything there is to know about the panes, in one call, so that all lines of
# a save belong together. The fields that anything can get into come last. A
# directory can have a line break in its name: what is behind that is left out.
list_panes() {
	local field format="pane.$$.$RANDOM"
	for field in session_id session_name session_group \
		window_id window_index window_name window_active window_flags window_layout automatic-rename \
		pane_index pane_active pane_pid pane_id history_size cursor_y pane_height pane_current_command \
		pane_current_path session_path pane_title; do
		format="$format$d#{$field}"
	done
	query list-panes -a -F "$format" |
		awk -v start="${format%%"$d"*}$u" 'index($0, start) == 1 { print substr($0, length(start) + 1) }'
}

# Turns the output of list_panes into the lines of a save file. The format is the
# one of the original tmux-resurrect, which can read these files as well:
#
#   grouped_session  name  original  :alternate window  :active window
#   pane     session  window  active  :flags  index  title  :directory  active  command  :command line
#   window   session  window  :name  active  :flags  layout  automatic-rename or ":"
#
# and two kinds of lines that the original skips:
#
#   session  name  :directory for new windows
#   inexact  session  window  pane  :command line that must not be run as it is
write_layout() {
	awk -v u="$u" -v d="$d" -v global_rename="$1" '
		BEGIN { FS = u }
		part == "commands" { command[$1] = $2; next }
		part == "inexact" { inexact[$1] = $2; next }
		{
			gsub(/\t/, " ")
			line[++lines] = $0
			id = substr($1, 2) + 0
			if (!(id in name)) {
				name[id] = $2; group[id] = $3; path[id] = $20
				# sessions in the order they were created, which tmux shows them in
				for (i = sessions++; i > 0 && order[i] > id; i--) order[i + 1] = order[i]
				order[i + 1] = id
				if ($3 != "" && (!($3 in original) || id < original[$3])) original[$3] = id
			}
			if ($8 ~ /\*/) active_window[id] = $5
			if ($8 ~ /-/) alternate_window[id] = $5
		}
		function escaped(text,   out, i) {
			while ((i = index(text, "\\")) > 0) { out = out substr(text, 1, i) "\\"; text = substr(text, i + 1) }
			return out text
		}
		END {
			for (s = 1; s <= sessions; s++) {
				id = order[s]
				if (group[id] != "" && original[group[id]] != id) {
					copy[id] = 1
					print "grouped_session" d name[id] d name[original[group[id]]] d ":" alternate_window[id] d ":" active_window[id]
				}
			}
			for (s = 1; s <= sessions; s++) {
				id = order[s]
				if (id in copy) continue
				windows = windows "session" d name[id] d ":" escaped(path[id]) "\n"
				last_window = ""
				for (i = 1; i <= lines; i++) {
					n = split(line[i], f, FS)
					if (substr(f[1], 2) + 0 != id) continue
					title = f[21]
					for (j = 22; j <= n; j++) title = title " " f[j]
					# the original loses its place in the line when a field is empty
					if (title == "") title = " "
					if (f[13] in inexact) windows = windows "inexact" d f[2] d f[5] d f[11] d ":" inexact[f[13]] "\n"
					print "pane" d f[2] d f[5] d f[7] d ":" f[8] d f[11] d title d ":" escaped(f[19]) d f[12] d f[18] d ":" command[f[13]]
					if (f[4] != last_window) {
						last_window = f[4]
						rename = (f[10] == global_rename) ? ":" : (f[10] == "1" || f[10] == "on") ? "on" : "off"
						windows = windows "window" d f[2] d f[5] d ":" f[6] d f[7] d ":" f[8] d f[9] d rename "\n"
					}
				}
			}
			printf "%s", windows
		}
	' part=commands <(printf '%s\n' "$COMMANDS") part=inexact <(printf '%s\n' "$COMMANDS" | inexact_commands) \
		part=panes <(printf '%s\n' "$PANES")
}

write_state() { query display-message -p "state${d}#{client_session}${d}#{client_last_session}" | tr "$u" "$d"; }

# The effective value of automatic-rename as list_panes prints it, for a window
# that has no value of its own.
global_automatic_rename() {
	case "$(tmux show-window-options -gv automatic-rename 2>/dev/null)" in
		on) echo 1 ;;
		*) echo 0 ;;
	esac
}

# A new file name. Two saves within a second get different names.
new_resurrect_file() {
	local base file n=2
	base="$RESURRECT_DIR/${RESURRECT_FILE_PREFIX}_$(date +"%Y%m%dT%H%M%S")"
	file="$base.$RESURRECT_FILE_EXTENSION"
	while [ -e "$file" ]; do
		file="${base}_$n.$RESURRECT_FILE_EXTENSION"
		n=$((n + 1))
	done
	printf '%s' "$file"
}

# --- pane contents ---

pane_has_any_content() { # PANE ID, HISTORY SIZE, CURSOR ROW
	[ "$2" -gt 0 ] || [ "$3" -gt 0 ] ||
		[ "$(tmux capture-pane -pJ -t "$1" | grep -c .)" -gt 1 ]
}

# Is the cursor on the last line that has text, as it is at a prompt?
cursor_is_on_last_line() { # PANE ID, CURSOR ROW, HEIGHT
	[ "$(($2 + 1))" -ge "$3" ] || ! tmux capture-pane -p -S "$(($2 + 1))" -t "$1" | grep -q '[^ ]'
}

capture_pane() { # PANE ID, START LINE, LINES TO LEAVE OUT AT THE END
	tmux capture-pane -epJ -S "$2" -t "$1" |
		awk -v leave_out="$3" '
			{ line[NR] = $0 }
			END {
				last = NR
				while (last > 0 && line[last] == "") last--
				if (leave_out) for (last--; last > 0 && line[last] == "";) last--
				for (i = 1; i <= last; i++) print line[i]
			}
		'
}

save_pane_contents() {
	local session window_index pane_index pid pane_id history_size cursor_y height
	local start="-" prompt dir="$RESURRECT_DIR/save" archive
	# Only the directory pane_contents is ours. "save" is a name that a user can
	# have in the directory, too.
	[ "$(get_tmux_option "$pane_contents_area_option" "$default_pane_contents_area")" = "visible" ] && start="0"
	rm -rf "$dir/pane_contents"
	mkdir -p "$dir/pane_contents"
	while IFS="$u" read -r session window_index pane_index pid pane_id history_size cursor_y height; do
		pane_has_any_content "$pane_id" "$history_size" "$cursor_y" || continue
		# A shell that waits for a command prints a new prompt when it is restored.
		prompt=""
		if [[ "$NL$COMMANDS" != *"$NL$pid$u"* ]] && cursor_is_on_last_line "$pane_id" "$cursor_y" "$height"; then
			prompt=1
		fi
		capture_pane "$pane_id" "$start" "$prompt" > "$dir/pane_contents/$(pane_contents_name "$session" "$window_index" "$pane_index")"
	done < <(printf '%s\n' "$PANES" | awk -v u="$u" 'BEGIN { FS = OFS = u } { print $2, $5, $11, $13, $14, $15, $16, $17 }')
	archive="$(pane_contents_archive_file)"
	# If the server has gone away meanwhile, there is nothing in these files.
	if [ "$(tmux show-option -gqv "$lock_option" 2>/dev/null)" = "$$" ]; then
		tar cf - -C "$dir" ./pane_contents/ | gzip > "$archive.new" && mv -f "$archive.new" "$archive"
	fi
	rm -rf "$dir/pane_contents"
	rmdir "$dir" 2>/dev/null
}

# --- finishing ---

# Deletes old saves, but never the five newest ones or those that have a name.
remove_old_backups() {
	local days keep file
	days="$(get_tmux_option "$delete_backup_after_option" "$default_delete_backup_after")"
	keep="$NL$(all_resurrect_files | head -n 5)$NL$(target_of "$(last_resurrect_file)")$NL$(target_of "$(previous_resurrect_file)")$NL"
	find "$RESURRECT_DIR/" -maxdepth 1 -type f -name "${RESURRECT_FILE_PREFIX}_*.$RESURRECT_FILE_EXTENSION" -mtime "+$days" |
		while IFS= read -r file; do
			[[ "$keep" == *"$NL$RESURRECT_DIR/${file##*/}$NL"* ]] || rm -f "$file"
		done
}

save_all() {
	local file last
	last="$(last_resurrect_file)"
	execute_hook "pre-save-all"
	PANES="$(list_panes)"
	[ -n "$PANES" ] || { say "Nothing saved: tmux did not answer."; return 1; }
	# Has tmux been restarted since background.sh called this? Then these are the panes of
	# the new server, which still has to note which save is from before the restart.
	if [ -n "$RESURRECT_SAVE_FOR" ] && [ "$(tmux show-option -gqv "$background_pid_option")" != "$RESURRECT_SAVE_FOR" ]; then
		return 1
	fi
	COMMANDS="$(printf '%s\n' "$PANES" | awk -F "$u" '{ print $13 }' | pane_commands)"
	file="$(new_resurrect_file)"
	if ! { write_layout "$(global_automatic_rename)" && write_state; } > "$file" || ! has_panes "$file"; then
		# The disk is full, for example. The last save stays as it is.
		rm -f "$file"
		say "Nothing saved: could not write to $RESURRECT_DIR."
		return 1
	fi
	execute_hook "post-save-layout" "$file"
	if ! has_panes "$file"; then
		rm -f "$file"
		say "Nothing saved: the post-save-layout hook left no pane in the save."
		return 1
	fi
	capture_pane_contents_option_on && save_pane_contents
	if cmp -s "$file" "$last"; then
		rm -f "$file"
	else
		point_to "$last" "$file"
	fi
	remove_old_backups
	tmux set-option -gq "$last_save_time_option" "$(date +%s)"
	execute_hook "post-save-all"
}

main() {
	supported_tmux_version_ok || return 1
	find_resurrect_dir
	if ! mkdir -p "$RESURRECT_DIR" || [ ! -w "$RESURRECT_DIR" ]; then
		say "Not saved: cannot write to $RESURRECT_DIR."
		return 1
	fi
	keep_errors_in "save"
	if ! lock 10; then
		say "Not saved: another save or restore is still running."
		return 1
	fi
	trap 'stop_spinner; unlock' EXIT
	start_spinner "Saving..."
	save_all || return 1
	stop_spinner
	say "Tmux environment saved!"
}
main
finish "$?"
