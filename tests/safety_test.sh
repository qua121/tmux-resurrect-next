# Nothing runs, ends or gets lost that should not.

# Restores the last save and gives a command that should not run the time to do so.
restore_and_look() { reboot; restore; sleep 1; [ ! -e "$T/work/pwned" ] || fail "a part of the command line was run as a command"; }

test_quoting_works_in_every_shell() {
	local CURRENT_DIR="$PLUGIN_DIR/scripts" shell text QUOTED tested=0
	source "$CURRENT_DIR/variables.sh"; source "$CURRENT_DIR/helpers.sh"; source "$CURRENT_DIR/pane_commands.sh"
	text="a !\"#\$%&()*+,-./:;<=>?@[\\]^_\`{|}~'é 日本b"
	for text in "$text" "it's" 'a\' '\' '' "=x" "%1" "~" "$(printf "x y'\\%.0s" $(seq 400))"; do
		quote_argument "$text"
		is_exact "less $QUOTED -N" || fail "not exact: $QUOTED"
		for shell in bash zsh fish dash ksh mksh tcsh; do
			command -v "$shell" >/dev/null || continue
			tested=$((tested + 1))
			eq "[$text][x]" "$("$shell" -c "printf '[%s]' $QUOTED x")" "$shell"
		done
	done
	[ "$tested" -gt 0 ] || fail "no shell was tested"
	for text in 'less a;b' "less it's" 'a\\;b' 'a\b' "'a;b'" "a\$'\\n'b" 'x `y`' 'x $(y)' 'a # b' "a''b" 'a|b' 'x &'; do
		is_exact "$text" && fail "counts as exact: $text"
	done
	return 0
}

test_control_characters_are_not_typed() {
	start_server
	echo hi > "$T/work/$(printf 'x\025touch pwned\r')"
	run_in 0: 'less x*'; expect_command 0: less
	save
	if [ -r /proc/self/cmdline ]; then eq "less x\$'\\025'touch\\ pwned\$'\\015'" "$(saved_command 0 0 0)"; fi
	restore_and_look
	# also when they come from somewhere else
	sed "/^pane/s/:less.*/:less a$(printf '\025')touch pwned$(printf '\r')/; /^inexact/d" "$(last_save)" > "$T/new"
	cat "$T/new" > "$(last_save)"
	restore_and_look
	eq '$' "$(screen 0: | grep .)" "the pane"
}

test_file_names_in_fish() {
	command -v fish >/dev/null || skip "fish is not installed"
	[ -r /proc/self/cmdline ] || skip "needs /proc"
	conf "set -g default-shell $(command -v fish)"
	start_server
	echo hi > "$T/work/a\\"; echo hi > "$T/work/b; touch pwned #"
	tm send-keys -t 0: "less *" Enter; expect_command 0: less
	save; restore_and_look
	expect_command 0: less
}

# In these shells, a backslash does not protect the next character.
test_other_shells_get_no_quoted_commands() {
	[ -r /proc/self/cmdline ] || skip "needs /proc"
	ln -s "$(command -v bash)" "$T/bin/nu"
	start_server
	echo hi > "$T/work/a b"
	run_in 0: 'less a\ b'; expect_command 0: less
	tm new-window -t 0: ; run_in 0: 'less /etc/hosts'; expect_command 0: less
	save
	conf "set -g default-shell $T/bin/nu"
	reboot; restore
	expect_command 0:1 less
	contains "$(screen 0:0)" 'less a\ b'
	pane_runs 0:0 less && fail "the command with a backslash was run"
	return 0
}

# The command line of these programs says too little, and ours take it apart.
test_strategies_do_not_run_uncertain_commands() {
	fake_program mosh-client
	printf '#!/bin/sh\necho "$@" >> "%s/started"\n' "$T" > "$T/bin/mosh"; chmod +x "$T/bin/mosh"
	conf "set -g @resurrect-processes 'mosh-client'"
	start_server
	run_in 0: "mosh-client '-# server -- sh -c cd /tmp; touch pwned |' 192.0.2.1 60001"; expect_command 0: mosh-client
	tm new-window -t 0: ; run_in 0: "mosh-client '-# server |' 192.0.2.1 60001"; expect_command 0: mosh-client
	save; restore_and_look
	eq "server" "$(cat "$T/started")" "mosh was started with"
	contains "$(screen 0:0)" "mosh  server -- sh -c cd /tmp; touch pwned"
}

write_save() { # COMMAND, LINES
	mkdir -p "$SAVE_DIR"
	printf 'pane\tp\t0\t1\t:*\t0\tt\t:%s\t1\tless\t:%s\nwindow\tp\t0\t:w\t1\t:*\tb25d,200x50,0,0,0\t:\n%s' "$T/work" "$1" "$2" > "$SAVE_DIR/tmux_resurrect_20260101T000000.txt"
	ln -s tmux_resurrect_20260101T000000.txt "$(last_save)"
}

test_uncertain_command_with_a_strategy() {
	local command='irb RBENV_VERSION=1 a;touch pwned'
	conf "set -g @resurrect-processes irb"
	write_save "$command" "$(printf 'session\tp\t:/\ninexact\tp\t0\t0\t:%s\n' "$command")"
	restore_and_look
	contains "$(screen p:)" "irb  a;touch pwned"
}

# The original saves `less "a;touch pwned"` without the quotes.
test_saves_of_the_original_are_checked() {
	write_save 'less a;touch pwned' ""
	restore_and_look
	contains "$(screen p:)" "less a;touch pwned"
}

test_script_in_the_first_pane_is_not_ended() {
	start_server -s saved; save; reboot
	printf '#!/bin/bash\nuntil [ -e "%s/go" ]; do sleep 0.1; done\necho finished > "%s/done"\n' "$T" "$T" > "$T/work/deploy.sh"; chmod +x "$T/work/deploy.sh"
	run_in 0: ./deploy.sh; wait_for 'ps -A -o args= | grep -q "[/]deploy.sh"' || fail "the script did not start"
	restore # which waits some seconds for a shell that may still be starting
	touch "$T/go"
	wait_for '[ -e "$T/done" ]' 200 || fail "the script was ended"
	eq "0 saved" "$(sessions | paste -sd ' ' -)"
}

test_work_that_starts_during_a_restore_is_kept() {
	start_server -s saved; tm new-session -d -s 0; save; reboot
	tm set -g @resurrect-hook-pre-restore-pane-processes "until [ -e '$T/go' ]; do sleep 0.1; done"
	local first; first="$(tm display-message -p '#{session_id}')"
	tm run-shell -b "'$PLUGIN_DIR/scripts/restore.sh'"
	wait_for '[ "$(sessions | wc -l)" -gt 1 ]'
	run_in "$first:" 'less /etc/hosts'; expect_command "$first:" less
	touch "$T/go"
	wait_for '[ "$(sessions | paste -sd " " -)" = "0 0-2 saved" ]' 300 || fail "sessions: $(sessions | paste -sd ' ' -)"
	expect_command 0-2: less
}

test_second_restore_changes_nothing() {
	start_server -s main; run_in main: 'echo precious'; wait_for 'screen main: | grep -q ^precious'
	save; reboot; restore
	local pane; pane="$(tm list-panes -a -F '#{pane_pid} #{session_id}')"
	restore
	eq "$pane" "$(tm list-panes -a -F '#{pane_pid} #{session_id}')" "process and session of the pane"
}

# Its pane has the same number as the one in which the command runs.
test_other_server_is_checked_too() {
	start_server -s saved; save; reboot
	tm -L other new-session -d -s 0 -c "$T/work"; tm -L other send-keys -t 0: 'less /etc/hosts' Enter
	wait_for '[ "$(tm -L other display-message -p -t 0: "#{pane_current_command}")" = less ]'
	run_in 0: "'$PLUGIN_DIR/bin/tmux-resurrect' -L other restore; touch '$T/done'"
	wait_for '[ -e "$T/done" ]' 200
	local commands; commands="$(tm -L other list-panes -a -F '#{pane_current_command}')"
	tm -L other kill-server
	contains "$commands" less
}

test_server_that_ends_during_a_save() {
	conf "set -g @resurrect-capture-pane-contents on"
	start_server
	run_in 0: 'echo precious'; wait_for 'screen 0: | grep -q ^precious'; save
	rm "$T/bin/tmux"
	printf '#!/bin/sh\ncase "$*" in *capture-pane*) "%s" kill-server; sleep 0.2 ;; esac\nexec "%s" "$@"\n' "$TMUX_BIN" "$TMUX_BIN" > "$T/bin/tmux"
	chmod +x "$T/bin/tmux"
	"$PLUGIN_DIR/bin/tmux-resurrect" save >/dev/null 2>&1
	contains "$(gzip -dc "$SAVE_DIR/pane_contents.tar.gz" | tar xOf -)" precious
}

test_new_files_have_the_permissions_of_the_user() {
	start_server -s work; save; stop_server
	(umask 022; "$PLUGIN_DIR/bin/tmux-resurrect" restore >/dev/null)
	tm set -g @resurrect-hook-post-save-all "umask > '$T/hook'"
	run_in work: "umask > '$T/pane'"
	wait_for '[ -s "$T/pane" ]'
	(umask 022; "$PLUGIN_DIR/bin/tmux-resurrect" save >/dev/null)
	eq "0022 0022" "$(cat "$T/pane") $(cat "$T/hook")" "umask in a pane and in a hook"
	eq "-rw-------" "$(ls -lL "$(last_save)" | cut -c1-10)" "permissions of the save"
}

test_other_files_in_the_save_directory_are_kept() {
	conf "set -g @resurrect-dir '$HOME'"
	start_server
	local name
	for name in save.log restore.log save restore pane_contents; do echo mine > "$HOME/$name"; done
	save; restore
	for name in save.log restore.log save restore pane_contents; do eq mine "$(cat "$HOME/$name")" "$name"; done
}
