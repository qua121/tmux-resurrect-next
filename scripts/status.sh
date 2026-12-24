#!/usr/bin/env bash
#
# Prints the save interval for "#{continuum_status}" in the status line.

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$CURRENT_DIR/variables.sh"
source "$CURRENT_DIR/helpers.sh"

value="$(get_tmux_option "$auto_save_interval_option" "0")"
if [ "$value" = "0" ]; then
	value="off"
	style="$(get_tmux_option "$status_off_style_wrap_option" "")"
else
	style="$(get_tmux_option "$status_on_style_wrap_option" "")"
fi
replace_all "${style:-"#{value}"}" "#{value}" "$value"
