# shellcheck shell=bash disable=SC2154
# Finds out what runs in each pane.
#
# pane_commands reads the process ids of panes, one per line, and prints
# "PANE_PID<u>COMMAND LINE" for every pane that runs something.

SHELLS='^(sh|bash|dash|ash|zsh|fish|ksh|mksh|oksh|tcsh|csh|nu|elvish|xonsh|pwsh|osh|ysh)$'

# One table of all processes: PID PPID PGID TPGID STAT ARGS
process_table() {
	ps -A -ww -o pid= -o ppid= -o pgid= -o tpgid= -o stat= -o args= 2>/dev/null ||
		# busybox knows neither -A nor tpgid
		ps -o pid,ppid,args | awk 'NR > 1 { pid = $1; ppid = $2; $1 = $2 = ""; print pid, ppid, 0, 0, "S", substr($0, 3) }'
}

# Which process counts as "the command of the pane"?
#  - The pane's own process, unless that is a shell: `tmux new-window "htop"`.
#  - Otherwise the job in the foreground of that shell.
#  - Otherwise a job that was suspended with Ctrl-z.
# Jobs that run in the background do not count: they would come back in the
# foreground, and with some prompts there is always one (gitstatusd).
select_processes() {
	awk -v u="$u" -v shells="$SHELLS" '
		function name_of(command) {
			sub(/ .*/, "", command); sub(/.*\//, "", command); sub(/^-/, "", command)
			return command
		}
		function is_shell(pid) { return name_of(args[pid]) ~ shells }
		# Is the process, or something it started, in the foreground group of the pane?
		function in_foreground(pid, group, depth,   list, n, i) {
			if (pgid[pid] == group) return 1
			if (depth > 6) return 0
			n = split(children[pid], list, " ")
			for (i = 1; i <= n; i++) if (in_foreground(list[i], group, depth + 1)) return 1
			return 0
		}
		table {
			line = $0; sub(/^ +/, "", line)
			n = split(line, field, / +/)
			for (i = 1; i <= 5; i++) sub(/^[^ ]+ */, "", line)
			pid = field[1]
			if (line == "" || line ~ /<defunct>$/) next
			args[pid] = line; pgid[pid] = field[3]; tpgid[pid] = field[4]; stat[pid] = field[5]
			children[field[2]] = children[field[2]] " " pid
			next
		}
		{
			pane = $1; chosen = ""
			if (!(pane in args)) next
			if (!is_shell(pane)) chosen = pane
			else {
				n = split(children[pane], list, " ")
				for (i = 1; i <= n && chosen == ""; i++)
					if (tpgid[pane] <= 0 || in_foreground(list[i], tpgid[pane], 0)) chosen = list[i]
				for (i = 1; i <= n && chosen == ""; i++)
					if (stat[list[i]] ~ /^T/) chosen = list[i]
			}
			if (chosen != "") print pane u chosen u args[chosen]
		}
	' table=1 <(process_table) table=0 -
}

# Does the pane only wait for a command? With a default-command, its shell can be
# the child of another one.
is_idle() { # PANE PID
	local command name
	command="$(echo "$1" | select_processes)"
	[ -n "$command" ] || return 0
	name="${command##*"$u"}" name="${name%% *}" name="${name##*/}"
	[[ "${name#-}" =~ $SHELLS ]]
}

# Quotes one argument for bash, zsh and fish, only where it is needed.
# Sets QUOTED.
quote_argument() {
	case "$1" in
		"" | *[!A-Za-z0-9_@%+=:,./-]* | [=%]*)
			QUOTED="$1"
			[[ "$1" == *"'"* ]] && QUOTED="$(replace_all "$1" "'" "'\\''")"
			QUOTED="'$QUOTED'"
			;;
		*) QUOTED="$1" ;;
	esac
}

# `ps` prints the arguments with a space between them, so `less "my file"` looks
# like `less my file`. Linux tells where an argument ends.
exact_command() { # PID, COMMAND AS PRINTED BY ps
	local argument command="" empty="" first="" count=0
	if [ -r "/proc/$1/cmdline" ]; then
		while IFS= read -r -d '' argument; do
			if [ -z "$argument" ]; then
				empty="$empty ''"
				continue
			fi
			quote_argument "$argument"
			[ "$count" -eq 0 ] && first="$argument"
			command="$command$empty${command:+ }$QUOTED"
			empty=""
			count=$((count + 1))
		done 2>/dev/null < "/proc/$1/cmdline"
	fi
	# A program that renamed itself, like npm, leaves its new name as the first
	# argument and nothing after it.
	if [ "$count" -eq 0 ] || { [ "$count" -eq 1 ] && [[ "$first" == *" "* ]]; }; then
		printf '%s' "$2"
	else
		printf '%s' "$command"
	fi
}

ps_commands() {
	local pane_pid pid command
	select_processes |
		while IFS="$u" read -r pane_pid pid command; do
			command="$(exact_command "$pid" "$command")"
			# A line of a save cannot contain these. bash and zsh understand $'\n'
			# between the quotes, and is_exact finds it.
			command="$(replace_all "$command" "$NL" "'\$'\\n''")"
			command="$(replace_all "$command" "$d" "'\$'\\t''")"
			printf '%s\n' "$pane_pid$u$command"
		done
}

# The other strategies are scripts that get the process id of one pane.
script_commands() {
	local pane_pid command
	while read -r pane_pid; do
		command="$("$1" "$pane_pid" 2>/dev/null | head -n 1)"
		[ -n "$command" ] && printf '%s\n' "$pane_pid$u$command"
	done
}

pane_commands() {
	local strategy script
	strategy="$(get_tmux_option "$save_command_strategy_option" "$default_save_command_strategy")"
	script="$CURRENT_DIR/../save_command_strategies/$strategy.sh"
	# "linux_procfs" was a separate strategy before "ps" learned to read /proc.
	if [ "$strategy" != "ps" ] && [ "$strategy" != "linux_procfs" ] && [ -x "$script" ]; then
		script_commands "$script"
	else
		ps_commands
	fi
}

# Is this command line exactly what is running? Without /proc (macOS, BSD) the
# quotes are missing: `less "a;b"` becomes `less a;b`, which would run "b". So
# nothing outside of quotes may have a meaning for the shell. (The quote in "it's"
# is outside of quotes: 'it'\''s'.)
is_exact() {
	local text
	text="$(printf '%s' "$1" | sed -E "s/'[^']*'|\\\\'//g")"
	[[ "$text" != *[\;\&\|\<\>\$\`\(\)\{\}\*\?\[\]\!\#\"\'\\]* ]]
}

# Prints the commands of `pane_commands` that are not exact.
inexact_commands() {
	local pane_pid command
	while IFS="$u" read -r pane_pid command; do
		[ -n "$command" ] && ! is_exact "$command" && printf '%s\n' "$pane_pid$u$command"
	done
}
