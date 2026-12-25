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

# An entry is compared with the command line as it was saved, and as `ps` shows it,
# without quotes. Both also without the directory of the program, for nix and homebrew.
# Sets TEXTS.
_set_texts() { # COMMAND
	local text program
	TEXTS=()
	for text in "$1" "$(without_quotes "$1")"; do
		program="${text%% *}"
		TEXTS+=("$text" "${program##*/}${text#"$program"}")
	done
}

# An entry is a regular expression for the start of the command, or for any part of it
# when it begins with "~". Sets TEXT to the one of TEXTS that matches.
_matches() { # ENTRY
	local pattern="${1%%"$inline_strategy_token"*}" regex="^(${1%%"$inline_strategy_token"*})( |\$)"
	[[ "$pattern" == "~"* ]] && regex="${pattern#\~}"
	for TEXT in "${TEXTS[@]}"; do
		[[ "$TEXT" =~ $regex ]] && return 0
	done
	return 1
}

# Looks for an entry with "->" that matches. When there are several, the one that
# matches most of the command counts: "~yarn test-it" before "~yarn test".
# Sets INLINE_STRATEGY to the text after "->", with "*" replaced by the arguments
# of the command, and INLINE_ARGUMENTS to these.
_find_inline_strategy() {
	local entry best="" text="" longest=0 regex
	for entry in "${RESTORE_LIST[@]}"; do
		if [[ "$entry" == *"$inline_strategy_token"* ]] && _matches "$entry" && [ "${#BASH_REMATCH[0]}" -gt "$longest" ]; then
			best="$entry" text="$TEXT" longest="${#BASH_REMATCH[0]}"
		fi
	done
	[ -n "$best" ] || return 1
	INLINE_ARGUMENTS=""
	INLINE_STRATEGY="${best#*"$inline_strategy_token"}"
	if [[ "$INLINE_STRATEGY" == *" $inline_strategy_arguments_token"* ]]; then
		regex="${best%%"$inline_strategy_token"*}"
		# also the rest of the argument in which the entry ends
		regex="${regex#\~}"'(\\.|[^[:space:]\])*[[:space:]]*'
		[[ "$text" =~ $regex ]] && INLINE_ARGUMENTS="${text#*"${BASH_REMATCH[0]}"}"
		INLINE_STRATEGY="${INLINE_STRATEGY%%"$inline_strategy_arguments_token"*}$INLINE_ARGUMENTS${INLINE_STRATEGY#*"$inline_strategy_arguments_token"}"
	fi
}

# The script that the option @resurrect-strategy-PROGRAM selects.
_strategy_file() { # COMMAND
	local name="${1%% *}" strategy file
	name="${name##*/}"
	strategy="$(get_tmux_option "$restore_process_strategy_option$name" "")"
	file="$CURRENT_DIR/../strategies/${name}_$strategy.sh"
	[ -n "$strategy" ] && [ -e "$file" ] && printf '%s' "$file"
}

should_be_restored() {
	local entry
	[ "$RESTORE_PROCESSES" = ":all:" ] && return 0
	for entry in "${RESTORE_LIST[@]}"; do
		_matches "$entry" && return 0
	done
	return 1
}

# Do the new panes run a shell in which "\;" is a ";"? The last word of a
# default-command tells: "reattach-to-user-namespace -l zsh".
shell_knows_backslash() {
	local shell regex="^($SHELLS_WITH_BACKSLASH)\$"
	shell="$(get_tmux_option "default-command" "")"
	case "$shell" in "" | *'$SHELL' | *'${SHELL}') shell="$(get_tmux_option "default-shell" "/bin/sh")" ;; esac
	shell="${shell##* }"
	[[ "${shell##*/}" =~ $regex ]]
}

# Starts COMMAND again in the pane. A command line that is not certain is only typed:
# the user decides whether to run it.
restore_pane_process() { # PANE ID, COMMAND, DIRECTORY, 1 IF THE COMMAND IS NOT CERTAIN
	local command="$2" from_save="$2" uncertain="$4" file
	[ -n "$command" ] || return 0
	_set_texts "$command"
	should_be_restored || return 0
	if _find_inline_strategy; then
		# The user wrote this one, except for the arguments.
		command="$INLINE_STRATEGY" from_save="$INLINE_ARGUMENTS" uncertain=""
		is_exact "$INLINE_ARGUMENTS" || uncertain=1
	fi
	if file="$(_strategy_file "$command")"; then
		command="$("$file" "$command" "$3")"
		# Ours take the command line apart.
		case "${file##*/}" in
			irb_default_* | mosh-client_default_* | vim_session.sh | nvim_session.sh)
				from_save="$command" uncertain=""
				is_exact "$command" || uncertain=1
				;;
		esac
	fi
	[[ "$from_save" == *\\* ]] && ! shell_knows_backslash && uncertain=1
	# A control character would press a key.
	[[ "$command" == *[[:cntrl:]]* ]] && return 0
	if [ -n "$uncertain" ]; then
		tmux send-keys -t "$1" -l -- "$(argument "$command")"
	else
		tmux send-keys -t "$1" -l -- "$(argument "$command")" \; send-keys -t "$1" C-m
	fi
}
