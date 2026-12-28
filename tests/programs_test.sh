# Which programs are started again, and how.

# typed LIST COMMAND...: restores one window per saved command line, and prints
# what was typed into each of them.
typed() {
	local list="$1" command i=0
	shift
	conf "set -g @resurrect-processes '$list'"
	start_server
	mkdir -p "$SAVE_DIR"
	{
		for command; do
			printf 'pane\tp\t%s\t0\t:\t0\tt\t:%s\t1\tx\t:%s\n' "$i" "$T/work" "$command"
			printf 'window\tp\t%s\t:w\t0\t:\tb25d,200x50,0,0,0\t:\n' "$i"
			i=$((i + 1))
		done
	} > "$SAVE_DIR/tmux_resurrect_20260101T000000.txt"
	ln -sf tmux_resurrect_20260101T000000.txt "$(last_save)"
	restore
	eq "" "$RESTORE_OUT" "output"
	sleep 0.6
	i=0
	for command; do
		wait_for "screen 'p:$i' | sed -n 1p | grep -q '^\\$'" || fail "no prompt in window $i: $(screen "p:$i")"
		screen "p:$i" | sed -n '1s/^\$ *//p'
		i=$((i + 1))
	done
}

test_programs_on_the_list() {
	eq "echo a|echo|||echofoo b" "$(typed 'echo "~foo"' 'echo a' 'echo' 'printf x' 'my echo' 'echofoo b' | paste -sd '|' -)"
}

# #247 #353 #530
test_programs_started_with_their_full_path() {
	eq "/usr/bin/printf x|/nix/store/abc-1/bin/printf y" "$(typed 'printf' '/usr/bin/printf x' '/nix/store/abc-1/bin/printf y' | paste -sd '|' -)"
}

test_all_programs() { eq "echo a|printf b" "$(typed ':all:' 'echo a' 'printf b' | paste -sd '|' -)"; }

test_no_programs() { eq "|" "$(typed 'false' 'vim a' 'less b' | paste -sd '|' -)"; }

test_inline_strategies() {
	eq "echo two|echo start 1 2|echo top -d" \
		"$(typed '"one->echo two" "~bin/server->echo start *" "htop->echo top *"' 'one x' 'ruby bin/server 1 2' 'htop -d' | paste -sd '|' -)"
}

# #587 #588 #604
test_inline_strategy_keeps_the_arguments() {
	eq "echo app --cd /tmp/app-1,2/3/|echo app a/b" \
		"$(typed '"~app->echo app *"' 'app --cd /tmp/app-1,2/3/' 'app a/b' | paste -sd '|' -)"
}

test_the_entry_that_matches_most_counts() {
	eq "echo test-it|echo test|echo other" \
		"$(typed '"~yarn test->echo test" "~yarn test-it->echo test-it" "~yarn->echo other"' 'node yarn test-it' 'node yarn test' 'node yarn x' | paste -sd '|' -)"
}

test_file_name_patterns_in_the_list() {
	start_server
	touch "$T/work/a" "$T/work/b"
	tm set -g @resurrect-processes 'x->echo * less'
	run_in 0: "less /etc/hosts"
	expect_command 0: less
	save; reboot
	tm set -g @resurrect-processes 'x->echo * less'
	restore
	expect_command 0: less
}

# #378
test_vim_session_strategy() {
	mkdir -p "$T/work/with a space"
	touch "$T/work/with a space/Session.vim" "$T/work/other.vim"
	eq "vim -S" "$("$PLUGIN_DIR/strategies/vim_session.sh" "vim a b" "$T/work/with a space")"
	eq "vim a b" "$("$PLUGIN_DIR/strategies/vim_session.sh" "vim a b" "$T/work")"
	eq "nvim -S" "$("$PLUGIN_DIR/strategies/nvim_session.sh" "nvim -p x" "$T/work/with a space")"
	eq "nvim" "$("$PLUGIN_DIR/strategies/nvim_session.sh" "nvim -S" "$T/work")"
	eq "nvim -S other.vim" "$("$PLUGIN_DIR/strategies/nvim_session.sh" "nvim -S other.vim" "$T/work")"
	eq "vim -S other.vim" "$("$PLUGIN_DIR/strategies/vim_session.sh" "vim -S other.vim" "$T/work")"
	eq "vim -S" "$("$PLUGIN_DIR/strategies/vim_session.sh" "vim -S gone.vim" "$T/work/with a space")"
	eq "nvim my-Script.lua" "$("$PLUGIN_DIR/strategies/nvim_session.sh" "nvim my-Script.lua" "$T/work")"
}

test_mosh_strategy() {
	eq "mosh  charm tmux at " "$("$PLUGIN_DIR/strategies/mosh-client_default_strategy.sh" "mosh-client -# charm tmux at | 198.199.104.142 60001" /)"
}

# The strategy for irb is always on. It removes a variable that is not an argument.
test_strategy_option_applies_to_full_paths() {
	eq "/none/irb  x" "$(typed 'irb' '/none/irb RBENV_VERSION=1.9.3 x')"
}

# What the wiki of NixOS and many configurations have
test_hook_that_shortens_commands() {
	[ -r /proc/self/cmdline ] || skip "needs /proc"
	conf "set -g @resurrect-hook-post-save-all 'sed -i \"s| --cmd .*-vim-pack-dir||g\" \"\$(readlink -f ~/.local/share/tmux/resurrect/last)\"'"
	start_server
	fake_program nvim
	run_in 0: "nvim --cmd 'set packpath^=/nix/store/a-vim-pack-dir' notes.txt"; expect_command 0: nvim
	save
	lacks "$(cat "$(last_save)")" "vim-pack-dir"
	eq "nvim notes.txt" "$(saved_command 0 0 0)"
}

# Entries are written for what `ps` shows.
test_entry_for_arguments_with_spaces() {
	command -v watch >/dev/null || skip "watch is not installed"
	conf "set -g @resurrect-processes '\"~watch ls -l\"'"
	start_server
	run_in 0: "watch 'ls -l'"; expect_command 0: watch
	save; reboot; restore
	expect_command 0: watch
}

# python3 /usr/bin/xonsh
test_shell_written_in_python() {
	printf 'import subprocess, sys, time\nsubprocess.call(["less", "/etc/hosts"])\ntime.sleep(60)\n' > "$T/bin/xonsh"
	start_server -s work "python3 '$T/bin/xonsh'"
	wait_for 'ps -A -o args= | grep -q "^less /etc/hosts"' || fail "less did not start"
	save
	eq "less /etc/hosts" "$(saved_command work 0 0)"
}
