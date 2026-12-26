# Saving. The numbers are issues and pull requests of tmux-plugins/tmux-resurrect
# ("c#" for tmux-plugins/tmux-continuum).

test_save_file_has_the_original_format() {
	start_server -s one -n first
	tm new-window -d -t one:4 -n second -c /usr
	save
	eq "" "$SAVE_OUT" "a save prints nothing"
	contains "$(cat "$(last_save)")" "$(printf 'pane\tone\t0\t1\t:*\t0\t')"
	contains "$(cat "$(last_save)")" "$(printf 'window\tone\t4\t:second\t0\t:\t')"
	eq "$(printf 'state\t\t')" "$(grep '^state' "$(last_save)")"
}

# #287 #339 #346 #483 #576
test_save_without_answer_from_tmux_keeps_the_last_save() {
	start_server
	save
	local before; before="$(cat "$(last_save)")"
	# a tmux that does not answer, as while the server is stopping
	rm "$T/bin/tmux"
	printf '#!/bin/sh\ncase "$*" in *list-*) exit 1 ;; esac\nexec "%s" "$@"\n' "$TMUX_BIN" > "$T/bin/tmux"
	chmod +x "$T/bin/tmux"
	save
	eq "$before" "$(cat "$(last_save)")" "last save after a failed one"
	eq 1 "$(backups)" "number of files"
}

# #598 #599
test_two_saves_in_one_second() {
	start_server
	local i
	for i in 1 2 3 4; do
		tm new-window -d
		save
		[ -s "$(last_save)" ] || fail "the last save is gone after save $i"
	done
	eq 5 "$(grep -c '^window' "$(last_save)")" "windows in the last save"
}

# #379 #383 c#169
test_saves_at_the_same_time() {
	start_server
	local i
	for i in 1 2 3 4 5 6 7 8 9 10; do tm new-window -d; done
	for i in 1 2 3 4 5; do tm run-shell -b "'$PLUGIN_DIR/scripts/save.sh' quiet"; done
	wait_for '[ -s "$(last_save)" ]' || fail "nothing saved"
	save
	sleep 0.5
	eq 11 "$(grep -c '^pane' "$(last_save)")" "panes in the last save"
	lacks "$(ls -A "$SAVE_DIR")" "last."
}

test_unchanged_environment_is_saved_once() {
	start_server; wait_for_names
	save; sleep 1.1; save
	eq 1 "$(backups)" "number of files"
}

# #392 #603
test_process_ids_are_compared_completely() {
	start_server
	local pid; pid="$(tm display-message -p '#{pane_pid}')"
	# a process whose parent has the pane's process id and one more digit
	cat > "$T/bin/ps" <<-SH
		#!/bin/sh
		case "\$*" in
			*pgid*) echo "999999 ${pid}5 1 1 S+ less wrong" ;;
			*) echo "${pid}5 less wrong" ;;
		esac
		exec /bin/ps "\$@"
	SH
	chmod +x "$T/bin/ps"
	save
	eq "" "$(saved_command 0 0 0)" "command of an idle pane"
}

# #467 #590
test_background_jobs_are_not_the_command_of_a_pane() {
	start_server
	run_in 0: "sleep 300 & sleep 301 &"
	run_in 0: "less /etc/hosts"
	expect_command 0: less
	save
	eq "less /etc/hosts" "$(saved_command 0 0 0)"
	eq "" "$(grep -vE '^(pane|window|session|state)' "$(last_save)")" "stray lines in the save"
}

test_background_job_of_an_idle_pane_is_not_saved() {
	start_server
	run_in 0: "sleep 300 & echo started"
	wait_for 'screen 0: | grep -q "^started"' || fail "job did not start"
	save
	eq "" "$(saved_command 0 0 0)"
}

test_suspended_program_is_saved() {
	start_server
	run_in 0: "less /etc/hosts"
	expect_command 0: less
	tm send-keys -t 0: C-z
	expect_command 0: bash
	save
	eq "less /etc/hosts" "$(saved_command 0 0 0)"
}

# #517 #338
test_program_that_tmux_started_itself() {
	start_server
	tm new-window -d -t 0:1 "less /etc/hosts"
	expect_command 0:1 less
	save
	eq "less /etc/hosts" "$(saved_command 0 1 0)"
}

# #253 #433 #591
test_line_breaks_in_arguments() {
	start_server
	run_in 0: "python3 -c \$'import time\\ntime.sleep(300)'"
	wait_for '[ "$(tm display-message -p -t 0: "#{pane_current_command}")" != bash ]' || fail "python did not start"
	save
	if [ -r /proc/self/cmdline ]; then eq "python3 -c import\\ time\$'\n'time.sleep\\(300\\)" "$(saved_command 0 0 0)"; fi
	contains "$(grep "^inexact" "$(last_save)")" ' -c import' # its first word is different on macOS
	eq 1 "$(grep -c '^pane' "$(last_save)")" "pane lines"
	eq "" "$(grep -vE '^(pane|window|session|state|inexact)' "$(last_save)")" "stray lines in the save"
}

# #60 #292 #499 #540
test_arguments_with_spaces() {
	[ -r /proc/self/cmdline ] || skip "needs /proc"
	start_server
	echo hello > "$T/work/my file's; name.txt"
	run_in 0: "less \"my file's; name.txt\""
	expect_command 0: less
	save
	eq "less my\\ file\\'s\\;\\ name.txt" "$(saved_command 0 0 0)"
}

# npm and others replace their name, which leaves empty arguments
test_program_that_renamed_itself() {
	command -v node >/dev/null || skip "node is not installed"
	start_server
	run_in 0: "node -e 'process.title=\"npm run dev\"; setTimeout(()=>{}, 60000)' a 'b c'"
	wait_for 'ps -A -o args= | grep -q "^npm run dev"' || skip "this system does not show the new name"
	save
	eq "npm run dev" "$(saved_command 0 0 0)"
}

# #544 #595
test_one_process_scan_per_save() {
	start_server
	local i
	for i in 1 2 3 4 5 6 7 8 9; do tm new-window -d; done
	printf '#!/bin/sh\necho x >> "%s/scans"\nexec /bin/ps "$@"\n' "$T" > "$T/bin/ps"
	chmod +x "$T/bin/ps"
	save
	eq 1 "$(wc -l < "$T/scans" | tr -d ' ')" "calls of ps for 10 panes"
}

# #568
test_names_without_a_locale() {
	export LC_ALL=C; unset LANG
	mkdir -p "$T/work/日本語 ü"
	start_server -s "セッション" -n "naïve" -c "$T/work/日本語 ü"
	save
	contains "$(cat "$(last_save)")" "$(printf 'pane\tセッション\t0')"
	contains "$(cat "$(last_save)")" "$T/work/日本語 ü"
}

# #561 #562
test_saves_are_private() {
	start_server
	conf "set -g @resurrect-capture-pane-contents on"
	tm set -g @resurrect-capture-pane-contents on
	run_in 0: "echo secret"
	save
	local file
	for file in "$SAVE_DIR"/tmux_resurrect_*.txt "$SAVE_DIR/pane_contents.tar.gz"; do
		eq "-rw-------" "$(ls -l "$file" | cut -c1-10)" "$file"
	done
}

# #548
test_save_directory_with_spaces_and_variables() {
	start_server
	tm set -g @resurrect-dir '$HOME/my saves/$HOSTNAME'
	SAVE_DIR="$HOME/my saves/$(uname -n)"
	save; tm new-window -d; save
	[ -s "$(last_save)" ] || fail "no save in $SAVE_DIR: $(find "$HOME" | head)"
	eq "" "$SAVE_OUT" "output"
	reboot
	tm set -g @resurrect-dir "~/my saves/$(uname -n)"
	restore
	eq 2 "$(tm list-windows -t 0 | wc -l | tr -d ' ')" "windows"
}

test_old_saves_are_deleted_but_not_the_newest_ones() {
	start_server
	mkdir -p "$SAVE_DIR"
	local i
	for i in 1 2 3 4 5 6 7 8; do touch -t 202001010000 "$SAVE_DIR/tmux_resurrect_2020010${i}T000000.txt"; done
	save
	eq 5 "$(backups)" "number of files"
	[ -s "$(last_save)" ] || fail "the last save is gone"
}

# "save" and "restore" are common names for directories
test_other_files_in_the_save_directory_are_left_alone() {
	start_server
	mkdir -p "$HOME/save/mine" "$HOME/restore/mine"
	tm set -g @resurrect-dir "$HOME"
	tm set -g @resurrect-capture-pane-contents on
	run_in 0: "echo hello"
	SAVE_DIR="$HOME"
	save; restore; save
	[ -d "$HOME/save/mine" ] && [ -d "$HOME/restore/mine" ] || fail "a directory of the user is gone"
	[ -s "$(last_save)" ] || fail "nothing saved"
}

test_hooks() {
	start_server
	tm set -g @resurrect-hook-pre-save-all "echo pre >> '$T/log'"
	tm set -g @resurrect-hook-post-save-layout "layout() { grep -c ^pane \"\$1\" >> '$T/log'; }; layout"
	tm set -g @resurrect-hook-post-save-all "echo post >> '$T/log'"
	save
	eq "pre 1 post" "$(tr '\n' ' ' < "$T/log" | sed 's/ $//')"
}

test_other_save_command_strategies() {
	start_server
	run_in 0: "less /etc/hosts"
	expect_command 0: less
	local strategy
	for strategy in pgrep linux_procfs; do
		[ "$strategy" != linux_procfs ] || [ -r /proc/self/cmdline ] || continue
		tm set -g @resurrect-save-command-strategy "$strategy"
		save
		eq "less /etc/hosts" "$(saved_command 0 0 0 | sed 's/ $//')" "$strategy"
	done
}

test_line_break_in_a_directory() {
	mkdir -p "$T/work/a${NL:=$(printf '\nx')}b"
	start_server -s zero; tm new-session -d -s one
	run_in one: 'cd a*'; wait_for '[ "$(tm display-message -p -t one: "#{pane_current_path}" | head -n 1)" != "$T/work" ]'
	tm new-window -d -t one:
	save
	eq "" "$(grep -vE '^(pane|window|session|state|inexact)' "$(last_save)")" "stray lines in the save"
	eq "one one zero" "$(awk -F '\t' '$1 == "pane" { print $2 }' "$(last_save)" | sort | paste -sd ' ' -)" "sessions of the panes"
}
