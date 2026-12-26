# Exchanging saves with the original tmux-resurrect. Set ORIGINAL_DIR to a copy of
# it to run the tests that need one.

test_save_of_the_original() {
	mkdir -p "$SAVE_DIR" "$T/work/a dir with spaces"
	sed "s|@WORK@|$T/work|g" "$HERE/fixtures/save_of_the_original.txt" > "$SAVE_DIR/tmux_resurrect_20230306T112022.txt"
	ln -s tmux_resurrect_20230306T112022.txt "$(last_save)"
	start_server -s 0
	restore
	eq "" "$RESTORE_OUT" "output"
	sleep 0.3
	eq "$(sed "s|@WORK@|$T/work|g" "$HERE/fixtures/state_of_the_original.txt" | comparable)" "$(state | comparable)"
	expect_command alpha:0.1 less
}

# The size of the windows depends on the client, and the title on the host.
comparable() { sed 's/ last=. / /; s/ title=.*//; s#dir=/private/#dir=/#'; } # /etc is a link on macOS

# A save without what differs: the layout depends on the client, the original also
# selects a "last" window where there was none, and escapes the first space.
lines_of() {
	awk 'BEGIN { FS = OFS = "\t" } /^state/ { next } $1 == "window" { $7 = "" } { sub(/-/, "", $($1 == "window" ? 6 : 5)); sub(/\\ /, " "); print }' "$1"
}

make_environment() {
	mkdir -p "$T/work/a dir with spaces"
	start_server -s alpha -n edit
	tm split-window -d -t alpha:0 -c "$T/work/a dir with spaces"
	run_in alpha:0.1 "less /etc/hosts"
	expect_command alpha:0.1 less
	tm new-window -d -t alpha:3 -n logs -c /usr
	tm new-session -d -s "beta two" -c /etc
	tm new-window -d -t "beta two:1"
	tm select-window -t "beta two:1"
	wait_for_names
}

# The fixtures are this environment, saved by the original.
test_our_saves_with_the_original_and_back() {
	[ -n "$ORIGINAL_DIR" ] || skip "ORIGINAL_DIR is not set"
	make_environment
	local before; before="$(state | comparable)"
	save
	grep -v '^session' "$(last_save)" > "$T/ours"
	stop_server
	tm new-session -d -s 0 -x 200 -y 50; attach 0
	tm run-shell "'$ORIGINAL_DIR/scripts/restore.sh'"
	sleep 0.5
	eq "$before" "$(state | comparable)" "restored by the original"
	expect_command alpha:0.1 less
	tm run-shell "'$ORIGINAL_DIR/scripts/save.sh' quiet"
	eq "$(lines_of "$T/ours")" "$(lines_of "$(last_save)")" "save of the original"
	detach; tm kill-server; wait_for '! tm list-sessions >/dev/null 2>&1'
	start_server -s 0
	restore
	sleep 0.3
	eq "$before" "$(state | comparable)" "restored from the save of the original"
	expect_command alpha:0.1 less
}
