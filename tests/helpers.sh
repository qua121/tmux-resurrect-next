# Test helpers. Every test runs in its own tmux server, HOME and save directory,
# so tests can run in parallel and never touch the real ones.

# --- environment -----------------------------------------------------------

setup() {
	T="$(mktemp -d "${TMPDIR:-/tmp}/trs.XXXXXX")"
	T="$(cd "$T" && pwd -P)"
	mkdir -p "$T/home" "$T/bin" "$T/sock" "$T/work"
	ln -s "$TMUX_BIN" "$T/bin/tmux"
	cd "$T/work" || exit
	export HOME="$T/home" TMUX_TMPDIR="$T/sock" PATH="$T/bin:$PATH"
	export LC_ALL="${TEST_LOCALE:-C.UTF-8}" SHELL=/bin/bash
	export BASH_SILENCE_DEPRECATION_WARNING=1 # macOS
	unset TMUX TMUX_PANE XDG_CONFIG_HOME XDG_DATA_HOME HISTFILE
	SAVE_DIR="$HOME/.local/share/tmux/resurrect"
	CONF="$T/tmux.conf"
	# Panes run a bare bash: fast, and with a prompt we know.
	cat > "$HOME/.bashrc" <<-'RC'
		PS1='$ '
		unset PROMPT_COMMAND HISTFILE
	RC
	cp "$HOME/.bashrc" "$HOME/.bash_profile"
	cat > "$CONF" <<-'RC'
		set -g default-shell /bin/bash
		set -g status-interval 0
		set -g history-limit 2000
	RC
}

teardown() {
	stop_server
	[ -z "$KEEP" ] && [ -n "$T" ] && rm -rf "$T"
}

# --- tmux ------------------------------------------------------------------

tm() { env -u TMUX -u TMUX_PANE tmux -f "$CONF" "$@"; }

conf() { printf '%s\n' "$@" >> "$CONF"; }

# start_server [new-session arguments...]
start_server() {
	if [ "$#" -eq 0 ]; then set -- -s 0; fi
	tm new-session -d -x 200 -y 50 -c "$T/work" "$@" || fail "could not start tmux"
	load_plugin
}

load_plugin() { tm run-shell "'$PLUGIN_DIR/resurrect.tmux'"; }

stop_server() {
	detach
	local pid; pid="$(tm display-message -p '#{pid}' 2>/dev/null)"
	tm kill-server 2>/dev/null
	[ -n "$pid" ] && wait_for "! kill -0 $pid 2>/dev/null"
	return 0
}

# The scripts are started the way a key binding starts them. Whatever they print
# would cover a pane, so it counts as output.
run_script() {
	tm run-shell "$1" 2>&1
	tm list-panes -a -F '#{pane_in_mode} #{pane_id}' 2>/dev/null | grep -q '^1' && echo "(something covers a pane)"
}
save() { SAVE_OUT="$(run_script "'$PLUGIN_DIR/scripts/save.sh' quiet")"; }
restore() { RESTORE_OUT="$(run_script "'$PLUGIN_DIR/scripts/restore.sh'")"; }

# Ends the server and starts a new one, as a reboot does. The new server has one
# fresh session, called 0 unless arguments say otherwise.
reboot() { stop_server; start_server "$@"; }

# attach [session]: attaches a real client on a pseudo terminal.
attach() {
	env -u TMUX -u TMUX_PANE TERM=xterm python3 -c '
import os, pty, sys, struct, fcntl, termios
pid, fd = pty.fork()
if pid == 0:
    os.execvp("tmux", ["tmux"] + sys.argv[1:])
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 50, 200, 0, 0))
try:
    while os.read(fd, 65536): pass
except OSError: pass
' attach-session ${1:+-t "$1"} >/dev/null 2>&1 &
	CLIENT_PID=$!
	wait_for '[ -n "$(tm list-clients 2>/dev/null)" ]' || fail "client did not attach"
}

detach() {
	[ -n "$CLIENT_PID" ] || return 0
	kill "$CLIENT_PID" 2>/dev/null; wait "$CLIENT_PID" 2>/dev/null
	CLIENT_PID=""
}

# run_in TARGET COMMAND: types a command into a pane.
run_in() { tm send-keys -t "$1" -l "$2"; tm send-keys -t "$1" Enter; }

wait_for() {
	local i=0
	while [ "$i" -lt "${2:-100}" ]; do
		eval "$1" && return 0
		sleep 0.05; i=$((i + 1))
	done
	return 1
}

pane_runs() { [ "$(tm display-message -p -t "$1" '#{pane_current_command}' 2>/dev/null)" = "$2" ]; }
expect_command() { wait_for "pane_runs '$1' '$2'" || fail "pane $1 runs '$(tm display-message -p -t "$1" '#{pane_current_command}' 2>&1)', expected '$2'"; }
screen() { tm capture-pane -p -t "$1"; }

# A program with this name that only waits, whatever its arguments are
fake_program() { # NAME
	command -v cc >/dev/null || skip "needs a C compiler"
	echo 'int sleep(int); int main(void) { return sleep(60); }' > "$T/program.c"
	cc -w -o "$T/bin/$1" "$T/program.c" || skip "cannot compile"
}

# --- state -----------------------------------------------------------------

sessions() { tm list-sessions -F '#{session_name}' | sort; }

# Everything a restore should bring back, without ids that change on every run.
state() {
	tm list-windows -a -F 'W #{session_name}:#{window_index} name=#{window_name} active=#{window_active} last=#{window_last_flag} zoom=#{window_zoomed_flag}' | sort
	tm list-panes -a -F 'P #{session_name}:#{window_index}.#{pane_index} active=#{pane_active} dir=#{pane_current_path} title=#{pane_title} at=#{pane_left},#{pane_top} size=#{pane_width}x#{pane_height}' | sort
}

last_save() { echo "$SAVE_DIR/last"; }
backups() { ls "$SAVE_DIR" 2>/dev/null | grep -c '^tmux_resurrect_.*\.txt$'; }
# saved_command PANE_FIELDS: the command stored for session, window and pane index
saved_command() { awk -F '\t' -v s="$1" -v w="$2" -v p="$3" '$1 == "pane" && $2 == s && $3 == w && $6 == p { print substr($11, 2) }' "$(last_save)"; }

# A window is called after tmux itself until its shell runs, or kernel_task on macOS.
wait_for_names() { wait_for '! tm list-windows -a -F "#{window_name}" | grep -qE "^(tmux|kernel_task)$"'; }

# --- assertions ------------------------------------------------------------

fail() { echo "    $*" >&2; exit 1; }
skip() { echo "    $*" >&2; exit 77; }
eq() { [ "$1" = "$2" ] || fail "$(printf '%s\n--- expected\n%s\n--- got\n%s' "${3:-values differ}" "$1" "$2" | sed 's/^/    /')"; }
contains() { case "$1" in *"$2"*) ;; *) fail "expected to find '$2' in: $1" ;; esac; }
lacks() { case "$1" in *"$2"*) fail "did not expect '$2' in: $1" ;; esac; }

# tmux_at_least MAJOR MINOR
tmux_at_least() {
	local v major minor
	v="$("$TMUX_BIN" -V | sed 's/^[^0-9]*//; s/[^0-9.].*$//')"
	major="${v%%.*}"; minor="${v#*.}"
	[ "$major" -gt "$1" ] || { [ "$major" -eq "$1" ] && [ "$minor" -ge "$2" ]; }
}
