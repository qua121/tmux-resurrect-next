# Pane contents.

contents_come_back() { # SHELL, OPTION THAT SHOWS A LOGIN SHELL
	command -v "$1" >/dev/null || skip "$1 is not installed"
	conf "set -g default-shell $(command -v "$1")" "set -g @resurrect-capture-pane-contents on"
	printf 'PROMPT="$ "\nunset zle_bracketed_paste\n' > "$HOME/.zshrc"
	# not what a distribution does for all users, which can ask questions
	printf 'unsetopt global_rcs\n' > "$HOME/.zshenv"
	mkdir -p "$HOME/.config/fish"
	printf 'function fish_prompt; printf "$ "; end\nset -g fish_greeting ""\n' > "$HOME/.config/fish/config.fish"
	start_server -s "it's/a" -c "$T/work"
	local i
	for i in 1 2 3 4 5; do tm new-window -d -c "$T/work"; done
	for i in 0 1 2 3 4 5; do
		wait_for "screen :$i | grep -q '\\$'" || fail "no prompt: $(screen ":$i")"
		run_in ":$i" "echo marker-4$i"
	done
	for i in 0 1 2 3 4 5; do wait_for "screen :$i | grep -q '^marker-4$i'" || fail "nothing printed"; done
	save
	eq "" "$SAVE_OUT" "output of the save"
	reboot
	restore
	eq "" "$RESTORE_OUT" "output of the restore"
	for i in 0 1 2 3 4 5; do
		wait_for "screen :$i | grep -q '^marker-4$i'" || fail "the contents of window $i are gone: $(screen ":$i")"
	done
	run_in :0 "$2"
	wait_for 'screen :0 | grep -qi "^\(login\|yes\)"' || fail "not a login shell: $(screen :0)"
	[ ! -e "$SAVE_DIR/save" ] || fail "temporary files of the save"
	eq "" "$(find "$SAVE_DIR/restore" -type f)" "temporary files of the restore"
}

test_contents_with_bash() { contents_come_back bash 'shopt -q login_shell && echo login'; }

# #496 #497
test_contents_with_zsh() { contents_come_back zsh '[[ -o login ]] && echo login'; }

# #217 #526 #528 #538 #580
test_contents_with_fish() { contents_come_back fish 'status is-login; and echo login'; }

test_screens_look_the_same() {
	conf "set -g @resurrect-capture-pane-contents on"
	start_server -s s -x 104 -y 27
	tm split-window -h -l 42 -t s:0; tm split-window -v -l 13 -t s:0.1; tm split-window -v -l 5 -t s:0.2
	local i before
	for i in 0 1 2 3; do
		wait_for "screen s:0.$i | grep -q '\\$'"
		run_in "s:0.$i" "seq -f 'a line that is longer than the pane is wide: %g' 1 $((i * 4 + 3))"
		wait_for "screen s:0.$i | grep -q '$((i * 4 + 3))\$'" || fail "nothing printed"
	done
	before="$(for i in 0 1 2 3; do screen "s:0.$i"; done)"
	save; reboot; restore
	for i in 0 1 2 3; do wait_for "screen s:0.$i | grep . | tail -n 1 | grep -q '^\\$'" || fail "no prompt in pane $i"; done
	eq "$before" "$(for i in 0 1 2 3; do screen "s:0.$i"; done)"
}

# tmux-resurrect#98: a default-command with "&&" or "||"
test_contents_with_a_default_command() {
	conf "set -g @resurrect-capture-pane-contents on" "set -g default-command \"test -n 'a b' && export MARK=yes; bash --norc || false\""
	start_server
	wait_for 'screen 0: | grep -q "\$"'
	run_in 0: "echo before"
	wait_for 'screen 0: | grep -q "^before"' || fail "nothing printed"
	save; reboot; restore
	wait_for 'screen 0: | grep -q "^before"' || fail "the contents are gone"
	run_in 0: 'echo "mark: $MARK"'
	wait_for 'screen 0: | grep -q "^mark: yes"' || fail "default-command did not run: $(screen 0:)"
}

# #503 #549 #555
test_prompts_do_not_pile_up() {
	conf "set -g @resurrect-capture-pane-contents on"
	start_server
	run_in 0: "echo hello"
	wait_for 'screen 0: | grep -q "^hello"'
	local i
	for i in 1 2 3; do
		save; reboot; restore
		wait_for 'screen 0: | grep -q "^hello"' || fail "the contents are gone"
		wait_for 'screen 0: | tail -n +3 | grep -q "\\$"' || fail "no prompt"
	done
	eq '$ echo hello|hello|$' "$(screen 0: | grep . | paste -sd '|' - | sed 's/ $//')"
}

test_output_without_a_prompt_is_complete() {
	conf "set -g @resurrect-capture-pane-contents on"
	start_server
	run_in 0: "echo one; echo two; sleep 300"
	expect_command 0: sleep
	save
	tar xzf "$SAVE_DIR/pane_contents.tar.gz" -C "$T"
	eq "one two" "$(tail -n 2 "$T/pane_contents/pane-0:0.0" | sed 's/ *$//' | paste -sd ' ' -)"
}

test_visible_area_only() {
	conf "set -g @resurrect-capture-pane-contents on" "set -g @resurrect-pane-contents-area visible"
	start_server
	run_in 0: "seq 1 300"
	wait_for 'screen 0: | grep -q "^300"'
	save
	tar xzf "$SAVE_DIR/pane_contents.tar.gz" -C "$T"
	lacks "$(cat "$T/pane_contents/pane-0:0.0")" "100"
	contains "$(cat "$T/pane_contents/pane-0:0.0")" "300"
}
