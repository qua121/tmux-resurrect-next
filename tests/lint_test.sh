# Checks of the code itself.

shell_files() { (cd "$PLUGIN_DIR" && ls resurrect.tmux bin/* scripts/*.sh strategies/*.sh save_command_strategies/*.sh); }

test_shellcheck() {
	command -v shellcheck >/dev/null || skip "shellcheck is not installed"
	cd "$PLUGIN_DIR" || fail "no $PLUGIN_DIR"
	# shellcheck disable=SC2046
	eq "" "$(shellcheck -x -S warning $(shell_files) 2>&1)"
}

# macOS comes with bash 3.2 of 2006. These features are newer.
test_no_features_of_newer_bash_versions() {
	cd "$PLUGIN_DIR" || fail "no $PLUGIN_DIR"
	# shellcheck disable=SC2046
	eq "" "$(grep -nE 'declare -[Aglnu]|local -[Agnu]|\b(mapfile|readarray|coproc)\b|\$\{[A-Za-z_]+(\[[^]]*\])?(,|\^|@)|\|&|&>>|printf -v [a-z_]+\[|EPOCHSECONDS|BASHPID|wait -n|;;&|;&' $(shell_files) | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#')"
}

test_scripts_are_executable() {
	cd "$PLUGIN_DIR" || fail "no $PLUGIN_DIR"
	local file
	for file in $(shell_files); do
		if head -1 "$file" | grep -q '^#!'; then [ -x "$file" ] || fail "$file is not executable"; fi
	done
}
