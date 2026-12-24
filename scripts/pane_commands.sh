# shellcheck shell=bash disable=SC2154
# Finds out what runs in each pane.
#
# pane_commands reads the process ids of panes, one per line, and prints
# "PANE_PID<u>COMMAND LINE" for every pane that runs something.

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
	awk -v u="$u" '
		function name_of(command) {
			sub(/ .*/, "", command); sub(/.*\//, "", command); sub(/^-/, "", command)
			return command
		}
		function is_shell(pid) {
			return name_of(args[pid]) ~ /^(sh|bash|dash|ash|zsh|fish|ksh|mksh|oksh|tcsh|csh|nu|elvish|xonsh|pwsh|osh|ysh)$/
		}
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
	local argument command="" count=0
	if [ -r "/proc/$1/cmdline" ]; then
		while IFS= read -r -d '' argument; do
			quote_argument "$argument"
			command="$command${command:+ }$QUOTED"
			count=$((count + 1))
		done 2>/dev/null < "/proc/$1/cmdline"
	fi
	# A single argument with a space in it is a program that renamed itself.
	if [ "$count" -gt 1 ]; then printf '%s' "$command"; else printf '%s' "$2"; fi
}

ps_commands() {
	local pane_pid pid command
	select_processes |
		while IFS="$u" read -r pane_pid pid command; do
			case "$command" in
				*" "*) command="$(exact_command "$pid" "$command")" ;;
			esac
			printf '%s\n' "$pane_pid$u$(replace_all "$command" "$NL" " ")"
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
	if [ "$strategy" != "ps" ] && [ -x "$script" ]; then
		script_commands "$script"
	else
		ps_commands
	fi
}
