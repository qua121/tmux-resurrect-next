#!/usr/bin/env bash
#
# tmux runs this file when it reads its configuration.

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$CURRENT_DIR/scripts/variables.sh"
source "$CURRENT_DIR/scripts/helpers.sh"

bind_keys() { # OPTION, DEFAULT KEYS, COMMAND
	local key
	for key in $(get_tmux_option "$1" "$2"); do
		tmux bind-key "$key" run-shell "$3"
	done
}

set_default_strategies() {
	tmux set-option -gq "${restore_process_strategy_option}irb" "default_strategy"
	tmux set-option -gq "${restore_process_strategy_option}mosh-client" "default_strategy"
}

# Other plugins find the scripts through these options.
set_script_path_options() {
	tmux set-option -gq "$save_path_option" "$CURRENT_DIR/scripts/save.sh"
	tmux set-option -gq "$restore_path_option" "$CURRENT_DIR/scripts/restore.sh"
}

# "#{continuum_status}" in the status line shows the save interval.
set_status_placeholder() {
	local option value
	for option in status-left status-right; do
		value="$(get_tmux_option "$option" "")"
		[[ "$value" == *"#{continuum_status}"* ]] || continue
		tmux set-option -gq "$option" "$(argument "$(replace_all "$value" "#{continuum_status}" "#('$CURRENT_DIR/scripts/status.sh')")")"
	done
}

main() {
	supported_tmux_version_ok || return
	bind_keys "$save_option" "$default_save_key" "'$CURRENT_DIR/scripts/save.sh'"
	bind_keys "$restore_option" "$default_restore_key" "'$CURRENT_DIR/scripts/restore.sh'"
	bind_keys "$restore_session_option" "" "'$CURRENT_DIR/scripts/session_menu.sh'"
	set_default_strategies
	set_script_path_options
	set_status_placeholder
	# Not with run-shell: tmux would report over a pane how it ends, and wait for it
	# before it exits.
	RESURRECT_UMASK="$USER_UMASK" "$CURRENT_DIR/scripts/background.sh" </dev/null >/dev/null 2>&1 &
}
main
exit 0
