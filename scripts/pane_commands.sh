# shellcheck shell=bash disable=SC2154
# Finds out what runs in each pane.
#
# pane_commands reads the process ids of panes, one per line, and prints
# "PANE_PID<u>COMMAND LINE" for every pane that runs something.

# In these shells a "\" takes away the meaning of the next character.
SHELLS_WITH_BACKSLASH='sh|bash|dash|ash|zsh|fish|ksh|mksh|oksh|tcsh|csh|osh|ysh'
SHELLS="^($SHELLS_WITH_BACKSLASH|nu|elvish|xonsh|pwsh)\$"

# One table of all processes: PID PPID PGID TPGID STAT ARGS
process_table() {
	ps -A -ww -o pid= -o ppid= -o pgid= -o tpgid= -o stat= -o args= 2>/dev/null ||
		# busybox knows neither -A nor tpgid
		ps -o pid,ppid,args | awk 'NR > 1 { pid = $1; ppid = $2; $1 = $2 = ""; print pid, ppid, 0, 0, "S", substr($0, 3) }'
}

# awk functions that work on this table
PROCESSES='
	# The arguments of a shell with spaces around them, or nothing for other programs:
	# "zsh", "-bash", "/bin/fish -l", "python3 /usr/bin/xonsh"; "Python" on macOS
	function shell_arguments(pid,   command, name) {
		command = args[pid]
		if (command ~ /^[^ ]*[Pp]ython[0-9.]* [^ ]*xonsh/) sub(/^[^ ]* /, "", command)
		name = command; sub(/ .*/, "", name); sub(/.*\//, "", name); sub(/^-/, "", name)
		if (name !~ shells) return ""
		sub(/^[^ ]*/, "", command)
		return command " "
	}
	# A new pane is a copy of the tmux server for a moment, until its program starts.
	# macOS shows it as "(tmux)" then.
	function is_starting(pid) {
		return !(pid in args) || args[pid] == args[parent[pid]] || args[pid] ~ /^\(.*\)$/
	}
	# Is the process, or something it started, in the foreground group of the pane?
	function in_foreground(pid, group, depth,   list, n, i) {
		if (pgid[pid] == group) return 1
		if (depth > 6) return 0
		n = split(children[pid], list, " ")
		for (i = 1; i <= n; i++) if (in_foreground(list[i], group, depth + 1)) return 1
		return 0
	}
	# What runs in a shell: the job in the foreground, or one that was suspended with
	# Ctrl-z. Jobs in the background do not count: they would come back in the
	# foreground, and with some prompts there is always one (gitstatusd).
	function job_of(pid,   list, n, i) {
		n = split(children[pid], list, " ")
		for (i = 1; i <= n; i++) if (tpgid[pid] <= 0 || in_foreground(list[i], tpgid[pid], 0)) return list[i]
		for (i = 1; i <= n; i++) if (stat[list[i]] ~ /^T/) return list[i]
		return ""
	}
	table {
		line = $0; sub(/^ +/, "", line)
		split(line, field, / +/)
		for (i = 1; i <= 5; i++) sub(/^[^ ]+ */, "", line)
		sub(/ +$/, "", line) # programs that change their name leave spaces on macOS
		pid = field[1]
		if (line == "" || line ~ /<defunct>$/) next
		args[pid] = line; parent[pid] = field[2]; pgid[pid] = field[3]; tpgid[pid] = field[4]; stat[pid] = field[5]
		children[field[2]] = children[field[2]] " " pid
		next
	}
'

# Which process counts as "the command of the pane"? The pane's own process, as in
# `tmux new-window htop`, or if that is a shell, what runs in it.
select_processes() {
	awk -v u="$u" -v shells="$SHELLS" "$PROCESSES"'
		!is_starting($1) {
			chosen = (shell_arguments($1) == "") ? $1 : job_of($1)
			if (chosen != "") print $1 u chosen u args[chosen]
		}
	' table=1 <(process_table) table=0 -
}

# Does the pane only wait for a command? With a default-command, its shell can be the
# child of another one. A shell that runs a script is busy.
# Returns 1 if it is busy, and 2 if the pane does not have a shell at all.
is_idle() { # PANE PID
	echo "$1" | awk -v shells="$SHELLS" "$PROCESSES"'
		{
			pid = $1
			if (is_starting(pid)) exit 1
			for (depth = 0; depth < 8; depth++) {
				arguments = shell_arguments(pid)
				if (arguments == "") exit (depth ? 1 : 2)
				is_command = arguments ~ / -[A-Za-z]*c /
				if (!is_command && arguments ~ / [^- ]/) exit 1
				job = job_of(pid)
				if (job == "") exit is_command
				pid = job
			}
			exit 1
		}
	' table=1 <(process_table) table=0 -
}

# A shell that was just started is busy with its own files for a moment.
becomes_idle() { # PANE PID, SECONDS
	local end=$((SECONDS + $2)) status others=0
	while :; do
		is_idle "$1"
		status=$?
		[ "$status" -eq 0 ] && return 0
		# Another program than a shell stays one, but look twice.
		[ "$status" -eq 2 ] && others=$((others + 1))
		[ "$SECONDS" -lt "$end" ] && [ "$others" -lt 5 ] || return 1
		sleep 0.2
	done
}

# --- command lines ---------------------------------------------------------

# ASCII characters that mean something to a shell, as a pattern for bash and for sed.
SPECIAL='[][ !"#$&'"'"'()*;<>?\\^`{|}~]'

# Quotes one argument, only where it is needed. A backslash works in more shells than
# quotes do: fish does not take the last quote in 'a\' as the end. Sets QUOTED.
quote_argument() {
	local rest="$1" before
	QUOTED=""
	case "$rest" in
		"") QUOTED="''"; return ;;
		[=%]*) QUOTED="\\" ;; # these two only count at the start
	esac
	if [ "${#rest}" -gt 1000 ]; then
		rest="$(printf '%sx' "$rest" | sed "s/$SPECIAL/\\\\&/g")"
		rest="${rest%x}"
	else
		while [[ "$rest" == *$SPECIAL* ]]; do
			# shellcheck disable=SC2295 # it is a pattern
			before="${rest%%$SPECIAL*}"
			QUOTED="$QUOTED$before\\${rest:${#before}:1}"
			rest="${rest:${#before}+1}"
		done
	fi
	QUOTED="$QUOTED$rest"
}

# Is this command line exactly what is running? Without /proc (macOS, BSD) the
# quotes are missing: `less "a;b"` becomes `less a;b`, which would run "b". So
# nothing may have a meaning for the shell unless there is a backslash before it.
is_exact() {
	local text="$1"
	[[ "$text" == *\\* ]] && text="$(printf '%s' "$text" | sed "s/\\\\$SPECIAL/x/g; s/\\\\[=%]/x/g")"
	text=" $text "
	while [[ "$text" == *" '' "* ]]; do text="$(replace_all "$text" " '' " " ")"; done
	[[ "${text// /}" != *$SPECIAL* ]]
}

# The command line as `ps` prints it.
without_quotes() {
	case "$1" in
		*[\\\']*) printf '%s' "$1" | sed "s/ ''/ /g; s/\\\\\(.\)/\1/g" ;;
		*) printf '%s' "$1" ;;
	esac
}

# A line of a save cannot contain a line break or a tab, and typing any other control
# character into a pane would press a key, such as Enter. bash and zsh understand
# $'\n' instead, and is_exact finds it.
without_control_characters() {
	case "$1" in
		*[[:cntrl:]]*) ;;
		*) printf '%s' "$1"; return ;;
	esac
	printf '%s' "$1" | LC_ALL=C awk '
		{
			gsub(/\t/, "$\047\\t\047")
			for (i = 1; i <= 32; i++) {
				code = (i < 32) ? i : 127
				character = sprintf("%c", code)
				if (index($0, character)) gsub(character, sprintf("$\047\\%03o\047", code))
			}
			printf "%s%s", (NR > 1 ? "$\047\\n\047" : ""), $0
		}
	'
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
			printf '%s\n' "$pane_pid$u$(without_control_characters "$(exact_command "$pid" "$command")")"
		done
}

# The other strategies are scripts that get the process id of one pane.
script_commands() {
	local pane_pid command
	while read -r pane_pid; do
		command="$("$1" "$pane_pid" 2>/dev/null | head -n 1)"
		[ -n "$command" ] && printf '%s\n' "$pane_pid$u$(without_control_characters "$command")"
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

# Prints the commands of `pane_commands` that are not exact.
inexact_commands() {
	local pane_pid command
	while IFS="$u" read -r pane_pid command; do
		[ -n "$command" ] && ! is_exact "$command" && printf '%s\n' "$pane_pid$u$command"
	done
}
