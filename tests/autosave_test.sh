# Periodic saves and the automatic restore, with the options of tmux-continuum.

saved_windows() { grep -c '^window' "$(last_save)" 2>/dev/null || echo 0; }
background_scripts() { pgrep -f "^bash $PLUGIN_DIR/scripts/background.sh" | while read -r pid; do grep -qz "TMUX=$T/" "/proc/$pid/environ" 2>/dev/null && echo "$pid"; done; }

# c#22 c#42 c#48 c#99 c#145
test_periodic_save_needs_no_client_and_no_status_line() {
	conf "set -g @continuum-save-interval 1s"
	start_server
	tm set -g status off
	tm set -g status-right "a theme"
	wait_for '[ -s "$(last_save)" ]' 200 || fail "nothing was saved"
	tm new-window -d
	wait_for '[ "$(saved_windows)" -eq 2 ]' 200 || fail "the second save is missing"
	eq "a theme" "$(tm show-options -gv status-right)"
}

test_no_periodic_save_by_default() {
	start_server
	sleep 0.5
	[ ! -e "$SAVE_DIR" ] || fail "something was saved"
	[ -r /proc/self/environ ] || return 0
	eq "" "$(background_scripts)" "background scripts"
}

test_interval_can_change() {
	conf "set -g @continuum-save-interval 1s"
	start_server
	wait_for '[ -s "$(last_save)" ]' 200 || fail "nothing was saved"
	tm set -g @continuum-save-interval 0
	sleep 1.5
	tm new-window -d
	sleep 1.5
	eq 1 "$(saved_windows)" "windows in the save after periodic saves were switched off"
}

test_configuration_can_be_loaded_again() {
	[ -r /proc/self/environ ] || skip "needs /proc"
	conf "set -g @continuum-save-interval 1s"
	start_server
	load_plugin; load_plugin; load_plugin
	wait_for '[ "$(background_scripts | wc -l)" -eq 1 ]' || fail "background scripts: $(background_scripts | paste -sd ' ' -)"
	local server; server="$(tm display-message -p '#{pid}')"
	tm kill-server
	wait_for '[ -z "$(background_scripts)" ]' 400 || fail "the background script outlives tmux"
}

# Two servers with one save directory (c#5 rule: only one of them saves)
test_second_server_does_not_save() {
	conf "set -g @continuum-save-interval 1s" "set -g @continuum-restore on"
	start_server -s first
	wait_for '[ -s "$(last_save)" ]' 200 || fail "nothing was saved"
	tm -L second new-session -d -s other
	tm -L second run-shell "'$PLUGIN_DIR/encore.tmux'"
	sleep 2.5
	local second; second="$(tm -L second list-sessions -F '#{session_name}')"
	tm -L second kill-server
	eq "other" "$second" "sessions of the second server"
	lacks "$(cat "$(last_save)")" "other"
}

# What the scripts see
why_not() {
	cat "$SAVE_DIR"/*.log
	tm list-panes -a -F '#{session_name} #{pane_pid} #{pane_current_command} history=#{history_size} started=#{start_time} now='"$(date +%s)"
	ps -A -ww -o pid= -o ppid= -o pgid= -o tpgid= -o stat= -o args= | grep -E "$(tm list-panes -a -F '#{pane_pid}' | paste -sd '|' -)" | head -20
}

# c#90 c#170
test_restore_on_start() {
	conf "set -g @continuum-restore on"
	start_server -s work -n edit
	save
	stop_server
	tm new-session -d -s 0
	tm run-shell "'$PLUGIN_DIR/encore.tmux'"
	wait_for '[ "$(sessions)" = work ]' 200 || fail "sessions: $(sessions) $(why_not)"
	sleep 0.3
	eq 0 "$(tm display-message -p -t work: '#{pane_in_mode}')" "something covers the pane"
}

test_halt_file() {
	conf "set -g @continuum-restore on"
	start_server -s work
	save
	touch "$HOME/tmux_no_auto_restore"
	reboot
	sleep 1.8
	eq "0" "$(sessions)"
}

test_no_automatic_restore_when_the_configuration_is_loaded_later() {
	start_server -s work
	save; reboot
	sleep 0.5
	tm set -g @continuum-restore on
	tm set -g @continuum-restore-max-delay 1
	sleep 2.2
	load_plugin
	sleep 1.5
	eq "0" "$(sessions)"
}

# c#159
test_save_from_before_the_restart_is_kept() {
	conf "set -g @continuum-save-interval 1s"
	start_server -s precious
	wait_for 'grep -q precious "$(last_save)" 2>/dev/null' 200 || fail "nothing was saved"
	reboot -s other
	wait_for 'grep -q other "$(last_save)"' 200 || fail "the new server does not save"
	contains "$(cat "$SAVE_DIR/previous")" "precious"
	"$PLUGIN_DIR/bin/tmux-encore" restore --previous >/dev/null || fail "restore --previous failed"
	contains "$(sessions)" "precious"
}

# A periodic save of the old server that comes late
test_late_save_after_a_restart() {
	start_server -s new; save; rm -f "$SAVE_DIR"/*
	tm run-shell "RESURRECT_SAVE_FOR=1 '$PLUGIN_DIR/scripts/save.sh' quiet"
	eq "" "$(ls "$SAVE_DIR" | grep txt)" "saves"
}

saves_since() { find "$SAVE_DIR" -name '*.txt' -newer "$T/started" -exec sh -c 'grep -c ^window "$1"' _ {} \;; }

test_no_save_during_a_restore() {
	start_server -s 0
	local i
	for i in 1 2 3 4 5 6 7 8; do tm new-window -d; done
	save
	reboot
	# Periodic saves start in the middle of a slow restore.
	tm set -g @resurrect-hook-pre-restore-all "touch '$T/started'; tmux set -g @continuum-save-interval 1s; '$PLUGIN_DIR/encore.tmux'"
	tm set -g @resurrect-hook-pre-restore-pane-processes "sleep 2.5"
	restore
	wait_for '[ -n "$(saves_since)" ]' 40
	# Whatever was saved since then has all nine windows. (One that is being written has
	# none for a moment.)
	wait_for '[ -z "$(saves_since | grep -v "^9$")" ]' || fail "windows in the saves: $(saves_since | paste -sd ' ' -)"
}

# c#28 c#154: the status line shows the interval
test_status_placeholder() {
	conf "set -g @continuum-save-interval 15"
	start_server
	tm set -g status-right 'save: #{continuum_status} $HOME #H\;'
	load_plugin
	local value; value="$(tm show-options -gv status-right)"
	contains "$value" "scripts/status.sh"
	contains "$value" "#H;"
	eq "15" "$(tm run-shell "'$PLUGIN_DIR/scripts/status.sh' > '$T/status'"; cat "$T/status")"
	tm set -g @continuum-save-interval 0
	tm set -g @continuum-status-off-wrap-style "#[fg=red]#{value}"
	eq "#[fg=red]off" "$(tm run-shell "'$PLUGIN_DIR/scripts/status.sh' > '$T/status'"; cat "$T/status")"
}

test_status_line_without_placeholder_is_not_touched() {
	conf "set -g status-right '\$HOME #(date) ;'"
	start_server; load_plugin; load_plugin
	local before; before="$(tm show-options -gv status-right)"
	load_plugin
	eq "$before" "$(tm show-options -gv status-right)"
	lacks "$before" '\\\'
}

# The configuration of a new server that loads the plugin and then takes its time
slow_configuration() { conf "$@" "run-shell \"'$PLUGIN_DIR/encore.tmux'\"" "run-shell 'sleep 1'"; }

test_restore_waits_for_the_configuration() {
	start_server -s work; save; stop_server
	slow_configuration "set -g @continuum-restore on"
	eq "" "$(tm new-session -d -s work 2>&1)" "message of tmux new -s work"
	wait_for '[ -n "$(tm show-option -qv -t work @resurrect-restored)" ]' 200 || fail "nothing was restored: $(why_not)"
	wait_for '[ "$(sessions)" = work ]' || fail "sessions: $(sessions)"
	stop_server
	tm new-session -d
	wait_for '[ "$(sessions)" = work ]' 200 || fail "sessions: $(sessions)"
}

test_periodic_save_with_a_slow_configuration() {
	slow_configuration "set -g @continuum-save-interval 1s"
	tm new-session -d -s work
	wait_for '[ -s "$(last_save)" ]' 200 || fail "nothing was saved"
}

test_server_without_sessions() {
	conf "set -g exit-empty off" "set -g @continuum-save-interval 1s"
	start_server -s first
	wait_for '[ -s "$(last_save)" ]' 200 || fail "nothing was saved"
	tm kill-session -t first; sleep 1.5
	contains "$(cat "$(last_save)")" first
	tm new-session -d -s second
	wait_for 'grep -q second "$(last_save)"' 200 || fail "saving has stopped"
}

test_nothing_is_shown_when_the_configuration_is_loaded_again() {
	conf "set -g @continuum-save-interval 1s"
	start_server; attach
	load_plugin; sleep 0.5; load_plugin; sleep 0.5
	eq 0 "$(tm display-message -p -t 0: '#{pane_in_mode}')" "something covers the pane"
}

test_tmux_can_start_again_at_once() {
	conf "set -g @continuum-save-interval 15"
	start_server; sleep 0.5
	tm kill-server; sleep 0.3
	eq "" "$(tm new-session -d 2>&1)" "message of tmux"
}
