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

# Looks for an entry with "->" that matches. When there are several, the one that
# matches most of the command counts: "~yarn test-it" before "~yarn test".
# Sets INLINE_STRATEGY to the text after "->", with "*" replaced by the arguments
# of the command, and INLINE_ARGUMENTS to these.
_find_inline_strategy() { # COMMAND
	local entry best="" longest=0 regex
	for entry in "${RESTORE_LIST[@]}"; do
		if [[ "$entry" == *"$inline_strategy_token"* ]] && _matches "$1" "$entry" && [ "${#BASH_REMATCH[0]}" -gt "$longest" ]; then
			best="$entry" longest="${#BASH_REMATCH[0]}"
		fi
	done
	[ -n "$best" ] || return 1
	INLINE_ARGUMENTS=""
	INLINE_STRATEGY="${best#*"$inline_strategy_token"}"
	if [[ "$INLINE_STRATEGY" == *" $inline_strategy_arguments_token"* ]]; then
		regex="${best%%"$inline_strategy_token"*}"
		regex="${regex#\~}[^[:space:]]*[[:space:]]*"
		[[ "$1" =~ $regex ]] && INLINE_ARGUMENTS="${1#*"${BASH_REMATCH[0]}"}"
		INLINE_STRATEGY="${INLINE_STRATEGY%%"$inline_strategy_arguments_token"*}$INLINE_ARGUMENTS${INLINE_STRATEGY#*"$inline_strategy_arguments_token"}"
	fi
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

# Starts COMMAND again in the pane. A command line that was not certain when it
# was saved is only typed: the user decides whether to run it.
restore_pane_process() { # PANE ID, COMMAND, DIRECTORY, 1 IF THE COMMAND IS NOT CERTAIN
	local command="$2" from_save="$2" file
	should_be_restored "$command" || return 0
	if _find_inline_strategy "$command"; then
		command="$INLINE_STRATEGY" from_save="$INLINE_ARGUMENTS"
	fi
	if file="$(_strategy_file "$command")"; then
		command="$("$file" "$command" "$3")"
	fi
	if [ -n "$4" ] && [[ "$command" == *"$from_save"* ]] && ! is_exact "$from_save"; then
		tmux send-keys -t "$1" -l -- "$(argument "$command")"
	else
		tmux send-keys -t "$1" -l -- "$(argument "$command")" \; send-keys -t "$1" C-m
	fi
}
