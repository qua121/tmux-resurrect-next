# Restoring.

complex_environment() {
	start_server -s work -n "edit"
	tm split-window -d -t work:0 -c /usr
	tm split-window -d -h -t work:0.1 -c /etc
	tm new-window -d -t work:2 -n "logs" -c /var
	tm new-window -d -t work:7 -c /tmp
	tm split-window -d -t work:7 -c /
	tm select-pane -t work:7.1
	tm resize-pane -Z -t work:7.1
	tm select-pane -t work:0.2
	tm new-session -d -s "play" -n "one" -c /usr -x 180 -y 40
	tm new-window -d -t play:1 -n "two"
	tm new-window -d -t play:2 -n "three"
	tm select-window -t play:2; tm select-window -t play:1
	tm select-window -t work:7; tm select-window -t work:2
	tm select-pane -t work:0.0 -T "a title"
	wait_for_names
}

check_roundtrip() { # [client]
	local before
	complex_environment
	[ -n "$1" ] && attach work
	sleep 0.2
	before="$(state)"
	save
	reboot
	[ -n "$1" ] && attach 0
	restore
	eq "" "$RESTORE_OUT" "a restore prints nothing"
	sleep 0.3
	eq "$before" "$(state)" "state after the restore"
	eq "play work" "$(sessions | tr '\n' ' ' | sed 's/ $//')" "sessions"
	if [ -n "$1" ]; then eq "work" "$(tm list-clients -F '#{session_name}')" "session of the client"; fi
}

test_roundtrip_with_a_client() { check_roundtrip client; }

# #535 #322 #384 #139
test_roundtrip_without_a_client() { check_roundtrip; }

test_restore_twice_changes_nothing() {
	complex_environment
	save; reboot; restore
	local before; before="$(state)"
	restore
	eq "$before" "$(state)"
}

# #596 #304
test_session_name_that_starts_another_name() {
	start_server -s work-2
	tm new-session -d -s work -n mine
	save; reboot; restore
	eq "work work-2" "$(sessions | tr '\n' ' ' | sed 's/ $//')" "sessions"
	eq "mine" "$(tm list-windows -t '=work' -F '#{window_name}')" "windows of work"
}

# #575
test_window_name_that_is_a_number() {
	start_server -s 0 -n 5
	tm new-window -d -t 0:5 -n other
	tm split-window -d -t 0:5
	save; reboot; restore
	eq "0:5:1 5:other:2" "$(tm list-windows -t 0 -F '#{window_index}:#{window_name}:#{window_panes}' | tr '\n' ' ' | sed 's/ $//')"
}

# #597
test_dots_and_colons_in_session_names() {
	tmux_at_least 3 7 || skip "tmux before 3.7 does not allow them"
	start_server -s "a.b:c"
	tm new-window -d -n second
	save; reboot; restore
	eq "a.b:c" "$(sessions)"
	eq 2 "$(tm list-windows -a | wc -l | tr -d ' ')" "windows"
}

# #602 #415 #564 #581 #583
test_empty_pane_title() {
	start_server -s 0 -c /usr
	tm select-pane -t 0:0 -T ""
	[ -z "$(tm display-message -p -t 0: '#{pane_title}')" ] || skip "this tmux does not allow empty titles"
	run_in 0: "less /etc/hosts"
	expect_command 0: less
	save; reboot; restore
	eq "/usr" "$(tm display-message -p -t 0: '#{pane_current_path}')" "directory"
	expect_command 0: less
}

test_special_characters_in_names() {
	local names n i=0
	names=("two  spaces" "it's" 'say "hi"' 'C#Sharp #S' '$HOME `id`' 'semi;' '-dash' 'back\slash' '日本語' 'a*b[c]?' '%H #{pid}')
	start_server -s keep
	for n in "${names[@]}"; do
		tm new-session -d -s "$(plain "$n")" 2>/dev/null
		i=$((i + 1))
		tm new-window -d -t "keep:$i"
		tm rename-window -t "keep:$i" -- "$(plain "$n")"
	done
	wait_for_names
	local before; before="$(sessions; tm list-windows -t keep -F '#{window_index} #{window_name}')"
	contains "$before" 'C#Sharp #S'
	save; reboot; restore
	eq "$before" "$(sessions; tm list-windows -t keep -F '#{window_index} #{window_name}')"
	eq "" "$RESTORE_OUT" "output"
}

plain() { local s="${1//\#/##}"; [[ "$s" == *\; ]] && s="${s%;}\\;"; printf '%s' "$s"; }

# #526 #548 and names like "#Work", which tmux expands
test_special_characters_in_directories() {
	local dirs dir i=0
	dirs=("two  spaces" "it's" '#Work' '#{pid}' 'a$HOME' 'back\slash' '[id]' 'semi;' ' lead' 'ünï')
	start_server -s 0
	for dir in "${dirs[@]}"; do
		mkdir -p "$T/work/$dir/i"
		i=$((i + 1))
		tm new-window -d -t "0:$i" -c "$T/work"
		run_in "0:$i" "cd '$(printf '%s' "$dir" | sed "s/'/'\\\\''/g")'"
	done
	wait_for '[ "$(tm list-panes -a -F "#{pane_current_path}" | sort -u | wc -l)" -eq 11 ]' || fail "cd failed: $(tm list-panes -a -F '#{pane_current_path}')"
	local before; before="$(tm list-panes -a -F '#{window_index} #{pane_current_path}')"
	save; reboot; restore
	sleep 0.2
	eq "$before" "$(tm list-panes -a -F '#{window_index} #{pane_current_path}')"
}

# tmux runs #(command) in names and directories
test_names_do_not_run_commands() {
	mkdir -p "$T/work/x#(touch pwned)"
	start_server -s keep
	tm new-session -d -s 'n##(touch pwned)' -c "$T/work"
	run_in 'n#(touch pwned):' 'cd x*'
	tm rename-window -t keep:0 '##(touch pwned)'
	sleep 0.2
	save; reboot; restore; restore
	sleep 0.5
	eq "" "$(find "$T" -name pwned)" "files created by a name"
	eq "$T/work/x#(touch pwned)" "$(tm list-panes -a -F '#{pane_current_path}' | grep 'x#')"
}

# A file name is part of the command line that is typed into the shell.
test_file_names_do_not_run_commands() {
	start_server
	touch "$T/work/a;touch pwned"
	run_in 0: "less 'a;touch pwned'"
	expect_command 0: less
	save; reboot; restore
	if [ -r /proc/self/cmdline ]; then expect_command 0: less; else sleep 0.5; fi
	eq "" "$(find "$T" -name pwned)" "files created by a file name"
}

# The same where the arguments are not known exactly, as on macOS
test_uncertain_command_is_typed_but_not_run() {
	mkdir "$T/plugin" && cp -R "$PLUGIN_DIR"/{bin,resurrect.tmux,save_command_strategies,scripts,strategies} "$T/plugin/"
	PLUGIN_DIR="$T/plugin"
	printf '#!/bin/sh\n[ "$1" ] && echo "less a;touch pwned"\n' > "$PLUGIN_DIR/save_command_strategies/test.sh"
	chmod +x "$PLUGIN_DIR/save_command_strategies/test.sh"
	start_server
	tm set -g @resurrect-save-command-strategy "test"
	save
	reboot; restore
	wait_for 'screen 0: | grep -q "less a;touch pwned"' || fail "the command was not typed"
	sleep 0.3
	eq "" "$(find "$T" -name pwned)"
}

# Add-ons replace commands in the save with their own.
test_command_of_a_hook_is_run() {
	start_server
	run_in 0: "less /etc/hosts"
	expect_command 0: less
	cat > "$T/hook" <<-'SH'
		#!/usr/bin/env bash
		sed 's|less /etc/hosts|MARK=1 . /dev/null 2> /dev/null; touch done-by-hook|' "$1" > "$1.tmp" && mv "$1.tmp" "$1"
	SH
	chmod +x "$T/hook"
	tm set -g @resurrect-hook-post-save-layout "$T/hook"
	save; reboot
	tm set -g @resurrect-processes '"~^MARK=1 "'
	restore
	wait_for '[ -e "$T/work/done-by-hook" ]' || fail "the command did not run: $(screen 0:)"
}

test_quotes_in_file_names_come_back() {
	[ -r /proc/self/cmdline ] || skip "needs /proc"
	start_server
	echo found > "$T/work/it's; (a) \"file\" \$HOME"
	run_in 0: "less \"it's; (a) \\\"file\\\" \\\$HOME\""
	expect_command 0: less
	save; reboot; restore
	wait_for 'screen 0: | grep -q "^found"' || fail "$(screen 0:)"
}

test_changed_base_index() {
	start_server -s 0
	tm split-window -d -t 0:0; tm new-window -d -t 0:1
	run_in 0:0.1 "less /etc/hosts"
	expect_command 0:0.1 less
	save
	conf "set -g base-index 1" "setw -g pane-base-index 1"
	reboot; restore
	eq "0:2 1:1" "$(tm list-windows -t 0 -F '#{window_index}:#{window_panes}' | tr '\n' ' ' | sed 's/ $//')" "windows and panes"
	expect_command 0:0.2 less
}

# #223 #437 #492: "no space for new pane" when the window is small
test_many_panes_in_a_window() {
	start_server -s big
	local i
	for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14; do tm split-window -d -t big:0 -c "$T" && tm select-layout -t big:0 tiled >/dev/null; done
	tm select-layout -t big:0 even-vertical >/dev/null
	wait_for_names
	local before; before="$(state)"
	save; reboot; restore
	eq "$before" "$(state)"
}

# #403 #494 #578
test_empty_save_does_not_end_the_session() {
	start_server
	mkdir -p "$SAVE_DIR"
	: > "$SAVE_DIR/tmux_resurrect_20200101T000000.txt"
	ln -s tmux_resurrect_20200101T000000.txt "$(last_save)"
	restore
	eq "0" "$(sessions)"
}

# #477 #90 #336 #364
test_directory_for_new_windows() {
	tmux_at_least 3 2 || skip "tmux before 3.2 does not tell the directory of a session"
	start_server -s work -c "$T/home"
	run_in work: "cd /usr"
	wait_for '[ "$(tm display-message -p -t work: "#{pane_current_path}")" = /usr ]'
	save; reboot; restore
	eq "$T/home" "$(tm display-message -p -t work: '#{session_path}')" "directory of the session"
	eq "/usr" "$(tm display-message -p -t work: '#{pane_current_path}')" "directory of the pane"
}

# #476
test_order_of_sessions() {
	start_server -s zebra
	tm new-session -d -s mango; tm new-session -d -s apple
	save; reboot; restore
	eq "zebra mango apple" "$(tm list-sessions -F '#{session_id} #{session_name}' | sort -t '$' -k 2n | cut -d ' ' -f 2 | tr '\n' ' ' | sed 's/ $//')"
}

test_grouped_sessions() {
	start_server -s main -n a
	tm new-window -d -t main:1 -n b; tm new-window -d -t main:2 -n c
	tm new-session -d -s copy -t main
	tm select-window -t copy:1; tm select-window -t copy:2
	tm select-window -t main:0
	save; reboot; restore
	eq "copy main" "$(sessions | tr '\n' ' ' | sed 's/ $//')"
	eq "3 3" "$(tm list-sessions -F '#{session_windows}' | tr '\n' ' ' | sed 's/ $//')" "windows"
	eq "2 0" "$(tm display-message -p -t copy: '#{window_index}') $(tm display-message -p -t main: '#{window_index}')" "active windows"
	eq "main main" "$(tm list-sessions -F '#{session_group}' | tr '\n' ' ' | sed 's/ $//')" "group"
}

test_automatic_rename_is_kept() {
	start_server -s 0
	tm new-window -d -t 0:1 -n named
	tm new-window -d -t 0:2
	save; reboot; restore
	eq "0:1 1:0 2:1" "$(tm list-windows -t 0 -F '#{window_index}:#{automatic-rename}' | sed 's/on$/1/; s/off$/0/' | tr '\n' ' ' | sed 's/ $//')"
	eq "" "$(tm show-window-options -t 0:0 | grep automatic-rename)" "option of a window that had none"
}

test_renumber_windows() {
	conf "set -g renumber-windows on"
	start_server -s 0
	tm new-window -d -t 0:3; tm new-window -d -t 0:9
	save; reboot; restore
	eq "0 3 9" "$(tm list-windows -t 0 -F '#{window_index}' | tr '\n' ' ' | sed 's/ $//')"
	eq "renumber-windows on" "$(tm show-options -g renumber-windows)"
	eq "" "$(tm show-options -t 0 renumber-windows)" "option left in the session"
}

test_existing_windows_are_left_alone() {
	start_server -s 0 -n saved
	tm new-window -d -t 0:1 -n lost; tm split-window -d -t 0:0
	run_in 0:0.0 "less /etc/hosts"
	expect_command 0:0.0 less
	save
	tm kill-window -t 0:1
	tm rename-window -t 0:0 changed
	tm send-keys -t 0:0.0 q
	expect_command 0:0.0 bash
	restore
	sleep 0.3
	eq "0:changed:2 1:lost:1" "$(tm list-windows -t 0 -F '#{window_index}:#{window_name}:#{window_panes}' | tr '\n' ' ' | sed 's/ $//')"
	expect_command 0:0.0 bash
}

# An existing pane 1 is not pane 10 (#437)
test_existing_pane_with_a_similar_number() {
	start_server -s 0
	tm new-window -d -t 0:10
	run_in 0:10 "less /etc/hosts"
	expect_command 0:10 less
	save
	tm kill-window -t 0:10
	restore
	expect_command 0:10 less
}

test_lost_pane_comes_back() {
	start_server -s 0
	tm split-window -d -h -t 0:0 -c /usr; tm split-window -d -h -t 0:0 -c /etc
	tm new-window -d
	wait_for_names
	local before; before="$(state)"
	save
	tm kill-pane -t 0:0.2
	restore
	eq "$before" "$(state)"
}

# #600
test_restores_at_the_same_time() {
	complex_environment
	local before; before="$(state)"
	save; reboot
	tm run-shell -b "'$PLUGIN_DIR/scripts/restore.sh'"
	tm run-shell -b "'$PLUGIN_DIR/scripts/restore.sh'"
	restore
	sleep 0.5
	eq "$before" "$(state)"
}

# c#50
test_untouched_first_session_goes_away() {
	start_server -s 0 -n saved
	tm move-window -s 0:0 -t 0:4
	save; reboot; restore
	eq "0:4" "$(tm list-windows -a -F '#{session_name}:#{window_index}')"
}

test_first_session_with_a_name_stays() {
	start_server -s saved
	save; reboot -s mine
	attach mine
	restore
	eq "mine saved" "$(sessions | tr '\n' ' ' | sed 's/ $//')"
	eq "mine" "$(tm list-clients -F '#{session_name}')" "session of the client"
}

test_first_session_that_is_in_use_stays() {
	start_server -s saved
	save; reboot -s 0
	run_in 0: "less /etc/hosts"
	expect_command 0: less
	restore
	eq "0 saved" "$(sessions | tr '\n' ' ' | sed 's/ $//')"
	expect_command 0: less
}

# A hook can change what is restored.
test_hook_before_the_restore() {
	start_server -s one
	save; cp "$(last_save)" "$T/one"
	tm new-session -d -s two; save
	reboot
	tm set -g @resurrect-hook-pre-restore-all "cp '$T/one' '$SAVE_DIR/last'"
	restore
	eq "one" "$(sessions)"
}

test_never_overwrite() {
	conf "set -g @resurrect-never-overwrite on"
	start_server -s 0 -n saved -c /usr
	save; reboot; restore
	lacks "$(tm list-windows -t 0 -F '#{window_name}')" "saved"
}

test_restore_hooks() {
	start_server
	save
	local hook
	for hook in pre-restore-all pre-restore-pane-processes post-restore-all; do
		tm set -g "@resurrect-hook-$hook" "echo $hook >> '$T/log'"
	done
	restore
	eq "pre-restore-all pre-restore-pane-processes post-restore-all" "$(tr '\n' ' ' < "$T/log" | sed 's/ $//')"
}

# tmux 3.3a crashes if it gets one of these.
test_damaged_layouts() {
	start_server -s work; tm split-window -d -t work:
	save
	local layout good; good="$(awk -F '\t' '$1 == "window" { print $7 }' "$(last_save)")"
	for layout in "" "x" "0000,${good#*,}" "$(printf '%s' "$good" | tr 0-9 1-90)" "${good%?????}" \
		'{"V":2,"L":{"t":"v","w":200,"h":50,"x":0,"y":0,"c":[]}}' '5dd6,200x50,0,0{100x50,0,0,0,99x50,101,0,1}'; do
		LAYOUT="$layout" awk 'BEGIN { FS = OFS = "\t" } $1 == "window" { $7 = ENVIRON["LAYOUT"] } { print }' "$(last_save)" > "$T/new"
		cat "$T/new" > "$(last_save)"
		reboot; restore
		eq "work 2" "$(tm list-windows -a -F '#{session_name} #{window_panes}')" "session and panes with the layout '$layout'"
	done
}
