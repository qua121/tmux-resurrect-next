# The command line tool, scripts started from a terminal, and the session menu.

cli() { "$PLUGIN_DIR/bin/tmux-encore" "$@"; }

# tmux reads this file instead of the user's configuration.
plugin_in_config() {
	conf "run-shell \"'$PLUGIN_DIR/encore.tmux'\""
	cp "$CONF" "$HOME/.tmux.conf"
}

# #139 #213 #270 #491 #509 #524
test_restore_starts_tmux() {
	start_server -s work
	tm new-session -d -s other -c /usr
	save
	plugin_in_config
	stop_server
	(cd / && cli restore) > "$T/out" || fail "failed: $(cat "$T/out")"
	contains "$(cat "$T/out")" "restore complete"
	eq "other work" "$(sessions | paste -sd ' ' -)"
	eq "/usr" "$(tm display-message -p -t other: '#{pane_current_path}')"
}

test_restore_from_a_terminal_while_tmux_runs() {
	start_server -s work
	save; reboot
	cli restore >/dev/null || fail "failed"
	eq "work" "$(sessions)"
}

# The session it is started in goes away, but not before the work is done.
test_restore_from_within_the_first_pane() {
	start_server -s work; tm new-window -d -t work:3
	save; reboot
	run_in 0: "'$PLUGIN_DIR/bin/tmux-encore' restore"
	wait_for '[ "$(sessions)" = work ]' || fail "sessions: $(sessions)"
	eq 2 "$(tm list-windows -t work | wc -l | tr -d ' ')" "windows"
}

test_save_from_a_terminal() {
	start_server -s work
	eq "Tmux environment saved!" "$(cli save)"
	[ -s "$(last_save)" ] || fail "no file"
	stop_server
	cli save 2>/dev/null && fail "no error without a server"
	return 0
}

test_restore_without_a_save() {
	start_server
	local out; out="$(cli restore)" && fail "no error status"
	contains "$out" "does not exist"
	eq 0 "$(sessions)"
}

# #181 #243 #261 #447: one session, also when the last save does not have it
test_restore_one_session() {
	start_server -s main
	tm new-session -d -s project -n code; tm new-window -d -t project:2 -c /usr
	tm new-session -d -s "it's a \"name\""
	save
	tm kill-session -t project; tm kill-session -t "it's a \"name\""
	sleep 1; tm new-window -d -t main:5
	save
	lacks "$(cat "$(last_save)")" "project"
	cli restore project "it's a \"name\"" >/dev/null || fail "failed"
	eq "it's a \"name\" main project" "$(sessions | paste -sd ' ' -)"
	eq "0:code 2" "$(tm list-windows -t project -F '#{window_index}:#{window_name}' | head -1) $(tm list-windows -t project | wc -l | tr -d ' ')"
	cli restore nothing >/dev/null && fail "no error for an unknown session"
	return 0
}

test_restore_an_older_save() {
	start_server -s one; save; local old; old="$SAVE_DIR/$(readlink "$(last_save)")"
	sleep 1; tm new-session -d -s two; save
	reboot
	cli restore --file "$old" >/dev/null || fail "failed"
	eq "one" "$(sessions)"
}

test_lists() {
	start_server -s one; save
	sleep 1; tm new-session -d -s two; save
	tm kill-session -t two
	contains "$(cli list | head -1)" "2 sessions"
	contains "$(cli list | head -1)" "last"
	eq 2 "$(cli list | wc -l | tr -d ' ')"
	contains "$(cli sessions | grep one)" "running"
	lacks "$(cli sessions | grep two)" "running"
}

test_other_socket() {
	start_server -s default
	tm -L other new-session -d -s elsewhere
	cli -L other save >/dev/null
	contains "$(cat "$(last_save)")" "elsewhere"
	tm -L other kill-server
}

test_link_to_the_tool() {
	start_server
	ln -s "$PLUGIN_DIR/bin/tmux-encore" "$T/bin/tmux-encore"
	eq "Tmux environment saved!" "$(tmux-encore save)"
}

test_session_menu() {
	tmux_at_least 3 0 || skip "needs tmux 3.0"
	conf "set -g @resurrect-restore-session e"
	start_server -s main
	tm new-session -d -s "it's; ##(touch pwned) \"x\"" -n code
	tm new-session -d -s plain
	save
	tm kill-session -t plain; tm kill-session -t "=it's; #(touch pwned) \"x\"" 2>/dev/null || tm kill-session -t "it's"
	eq "main" "$(sessions)"
	contains "$(tm list-keys)" "session_menu.sh"
	attach main
	# the first entry
	tm run-shell -b "'$PLUGIN_DIR/scripts/session_menu.sh'"
	sleep 0.7
	"$PLUGIN_DIR/scripts/session_menu.sh" "$(readlink "$(last_save)")" 2
	contains "$(sessions)" "it's"
	eq "" "$(find "$T" -name pwned)"
}

test_nothing_of_ours_in_the_environment_of_tmux() {
	start_server -s work; save; stop_server
	tm -L one new-session -d -s work; "$PLUGIN_DIR/bin/tmux-encore" -L one save >/dev/null || fail "save failed"; tm -L one kill-server; sleep 0.3
	"$PLUGIN_DIR/bin/tmux-encore" -L one restore >/dev/null || fail "restore failed"
	local environment; environment="$(tm -L one show-environment -g)"
	tm -L one kill-server
	lacks "$environment" RESURRECT
}

test_restore_of_a_file_is_not_mixed_with_the_automatic_one() {
	start_server -s old; save
	local old; old="$SAVE_DIR/$(readlink "$(last_save)")"
	tm new-session -d -s newer; tm kill-session -t old; save; stop_server
	conf "set -g @continuum-restore on" "run-shell \"'$PLUGIN_DIR/encore.tmux'\""
	cp "$CONF" "$HOME/.tmux.conf"
	"$PLUGIN_DIR/bin/tmux-encore" restore --file "$old" >/dev/null || fail "restore failed"
	sleep 1
	eq old "$(sessions)"
}

test_restore_from_the_first_pane() {
	start_server -s work; save; reboot
	tm set -g @resurrect-hook-post-restore-all "touch '$T/hook'"
	run_in 0: "'$PLUGIN_DIR/bin/tmux-encore' restore"
	wait_for '[ "$(sessions)" = work ]' || fail "sessions: $(sessions)"
	wait_for '[ -e "$T/hook" ]' || fail "the last hook did not run"
}

test_restore_several_sessions_from_the_first_pane() {
	start_server -s 0; tm new-window -d -n more; tm new-session -d -s one; save; reboot
	run_in 0: "'$PLUGIN_DIR/bin/tmux-encore' restore 0 one"
	wait_for '[ "$(sessions | tr "\n" " ")" = "0 one " ]' || fail "sessions: $(sessions | tr '\n' ' ')"
	eq 2 "$(tm list-windows -t =0: | wc -l | tr -d ' ')" "windows"
}

test_hooks_talk_to_the_other_server() {
	tm -L other new-session -d -s there
	tm -L other set -g @resurrect-hook-post-save-all "sh -c 'tmux list-sessions -F \"#{session_name}\"' > '$T/hook'"
	"$PLUGIN_DIR/bin/tmux-encore" -L other save >/dev/null
	tm -L other kill-server
	eq there "$(cat "$T/hook")"
}

test_list_without_a_save() {
	local out; out="$("$PLUGIN_DIR/bin/tmux-encore" list 2>&1)" && fail "no error"
	contains "$out" "no save in $SAVE_DIR"
	contains "$out" "start tmux first"
}

test_menu_fits_the_terminal() {
	command -v python3 >/dev/null && "$TMUX_BIN" -V | grep -qE ' 3\.[2-9]' || skip "needs tmux 3.2"
	start_server -s main
	local i; for i in $(seq 60); do tm new-session -d -s "p$i"; done
	save; for i in $(seq 60); do tm kill-session -t "=p$i"; done
	attach; tm run-shell -b "'$PLUGIN_DIR/scripts/session_menu.sh' 2> '$T/errors'"
	sleep 1
	eq "" "$(cat "$T/errors")"
}
