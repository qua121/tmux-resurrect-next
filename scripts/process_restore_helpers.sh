# shellcheck shell=bash disable=SC2154
# Decides which programs are started again, and with which command.

# Reads the lists once. Both are lists of shell words, so that an entry can be
# quoted: 'ssh "~rails server->rails server *"'.
load_restore_list() {
	local list
	RESTORE_PROCESSES="$(get_tmux_option "$restore_processes_option" "$restore_processes")"
	RESTORE_LIST=()
	[ "$RESTORE_PROCESSES" = "false" ] && return 1
	list="$(get_tmux_option "$default_proc_list_option" "$default_proc_list") $RESTORE_PROCESSES"
	set -f # an unquoted "*" is not a file name pattern
	# Words without quotes around "->" are not valid for the shell.
	eval "RESTORE_LIST=($list)" 2>/dev/null || read -r -a RESTORE_LIST <<< "$list"
	set +f
}

# The program's name, without the directory it is in: "vim" for "/usr/bin/vim -p".
_command_name() {
	local name="${1%% *}"
	printf '%s' "${name##*/}"
}

# matches COMMAND ENTRY: an entry is a regular expression for the start of the
# command, or for any part of it when it begins with "~".
_matches() {
	local pattern="${2%%"$inline_strategy_token"*}" regex name
	if [[ "$pattern" == "~"* ]]; then
		regex="${pattern#\~}"
		[[ "$1" =~ $regex ]]
	else
		# also when it was started with its full path, as with nix or homebrew
		regex="^($pattern)( |\$)"
		name="$(_command_name "$1")${1#"${1%% *}"}"
		[[ "$1" =~ $regex ]] || [[ "$name" =~ $regex ]]
	fi
}

# The text after "->" of the first entry that matches, with "*" replaced by the
# arguments of the running command.
_inline_strategy() { # COMMAND
	local entry strategy regex arguments=""
	for entry in "${RESTORE_LIST[@]}"; do
		if [[ "$entry" == *"$inline_strategy_token"* ]] && _matches "$1" "$entry"; then
			strategy="${entry#*"$inline_strategy_token"}"
			if [[ "$strategy" == *" $inline_strategy_arguments_token"* ]]; then
				regex="${entry%%"$inline_strategy_token"*}"
				regex="${regex#\~}[^[:space:]]*[[:space:]]*"
				[[ "$1" =~ $regex ]] && arguments="${1#*"${BASH_REMATCH[0]}"}"
				is_exact "$arguments" || return 2
				strategy="${strategy%%"$inline_strategy_arguments_token"*}$arguments${strategy#*"$inline_strategy_arguments_token"}"
			fi
			printf '%s' "$strategy"
			return 0
		fi
	done
	return 1
}

# The script that the option @resurrect-strategy-PROGRAM selects.
_strategy_file() { # COMMAND
	local name strategy file
	name="$(_command_name "$1")"
	strategy="$(get_tmux_option "$restore_process_strategy_option$name" "")"
	file="$CURRENT_DIR/../strategies/${name}_$strategy.sh"
	[ -n "$strategy" ] && [ -e "$file" ] && printf '%s' "$file"
}

should_be_restored() { # COMMAND
	local entry
	[ -n "$1" ] || return 1
	[ "$RESTORE_PROCESSES" = ":all:" ] && return 0
	for entry in "${RESTORE_LIST[@]}"; do
		_matches "$1" "$entry" && return 0
	done
	return 1
}

# Is this command line what was really running? Without /proc (macOS, BSD) the
# arguments are saved without quotes: `less "a;b"` becomes `less a;b`, which would
# run "b". So nothing outside quotes may have a meaning for the shell.
is_exact() {
	local text
	text="$(printf '%s' "$1" | sed "s/'[^']*'//g; s/\\\\.//g")"
	[[ "$text" != *[\;\&\|\<\>\$\`\(\)\{\}\*\?\[\]\!\#\"\'\\]* ]]
}

# Starts COMMAND again in the pane, or only types it when it is not certain that
# it is the original command.
restore_pane_process() { # PANE ID, COMMAND, DIRECTORY
	local command="$2" file changed="" status enter=yes
	should_be_restored "$command" || return 0
	changed="$(_inline_strategy "$command")"
	status=$?
	if [ "$status" -eq 0 ]; then
		command="$changed"
		if file="$(_strategy_file "$command")"; then command="$("$file" "$command" "$3")"; fi
	elif [ "$status" -eq 2 ]; then
		enter=no
	elif file="$(_strategy_file "$command")"; then
		changed="$("$file" "$command" "$3")"
		[ "$changed" != "$command" ] || is_exact "$command" || enter=no
		command="$changed"
	else
		is_exact "$command" || enter=no
	fi
	if [ "$enter" = "yes" ]; then
		tmux send-keys -t "$1" -l -- "$(argument "$command")" \; send-keys -t "$1" C-m
	else
		tmux send-keys -t "$1" -l -- "$(argument "$command")"
	fi
}
