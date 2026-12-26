# shellcheck shell=bash disable=SC2154
# Functions used by all scripts. They have to work with bash 3.2 and the BSD
# tools of macOS, so: no associative arrays, no mapfile, no ${x,,}, no sed '\t'.

SUPPORTED_VERSION="2.7"

RESURRECT_FILE_PREFIX="tmux_resurrect"
RESURRECT_FILE_EXTENSION="txt"

# shellcheck disable=SC2034 # used by the scripts
NL=$'\n'
d=$'\t'   # separates the fields in a save file
u=$'\037' # separates fields inside the scripts: `read` merges empty fields at a tab

# Saves can hold passwords that were typed or shown in a pane. Hooks and a tmux
# server that we start get the umask of the user.
USER_UMASK="${RESURRECT_UMASK:-$(umask)}"
umask 077

# The server to talk to, if it is not the one we were started in. Hooks and what
# they start have to use the same one.
if [ -n "$RESURRECT_SOCKET" ] && [ "${TMUX%%,*}" != "$RESURRECT_SOCKET" ]; then
	export TMUX="$RESURRECT_SOCKET,0,0"
	unset TMUX_PANE
	# shellcheck disable=SC2034 # used by restore.sh
	OTHER_SERVER=1
fi

# These two are for our own scripts only. In the environment of a tmux server they
# would get into every pane.
export -n RESURRECT_SOCKET RESURRECT_UMASK

run_script() { # NAME, ARGUMENTS
	local script="$CURRENT_DIR/$1"
	shift
	RESURRECT_SOCKET="$RESURRECT_SOCKET" RESURRECT_UMASK="$USER_UMASK" "$script" "$@"
}

# Always talk UTF-8 to tmux. A server that was started without a locale (systemd,
# launchd, cron) otherwise turns tabs and all non-ASCII characters into "_".
tmux() {
	# not with ${RESURRECT_SOCKET:+-S "$RESURRECT_SOCKET"}: with another IFS, which bash
	# 3.2 also uses in `IFS=x read ... < <(tmux ...)`, that is a single word
	if [ -n "$RESURRECT_SOCKET" ]; then
		command tmux -u -S "$RESURRECT_SOCKET" "$@"
	else
		command tmux -u "$@"
	fi
}

# Runs a tmux command that prints fields with a tab between them, the only control
# character that tmux prints as it is, and puts <u> between them instead.
query() {
	if [ "$TMUX_VERSION" = "3.4" ]; then
		tmux "$@" | tr "$d" "$u" | sed 's/\\\$/$/g' # this version prints "$" as "\$"
	else
		tmux "$@" | tr "$d" "$u"
	fi
}

# --- text ------------------------------------------------------------------

# replace_all TEXT SEARCH REPLACEMENT, all literal. ${x//a/b} treats special
# characters differently from one bash version to the next.
replace_all() {
	local rest="$1" out=""
	while [[ "$rest" == *"$2"* ]]; do
		out="$out${rest%%"$2"*}$3"
		rest="${rest#*"$2"}"
	done
	printf '%s' "$out$rest"
}

# tmux takes a ";" at the end of an argument as the end of the command.
argument() {
	case "$1" in
		*\;) printf '%s' "${1%;}\\;" ;;
		*) printf '%s' "$1" ;;
	esac
}

# tmux expands "#S", "#{...}" and even "#(shell command)" in names and
# directories. This makes it take the text as it is.
literal() { argument "$(replace_all "$1" "#" "##")"; }

# --- tmux version and options ----------------------------------------------

# "3.4" for "tmux 3.4a". Development builds count as the newest version.
read_tmux_version() {
	local version
	version="$(command tmux -V)"
	version="${version#tmux }"
	version="${version#next-}"
	case "$version" in
		[0-9]*.[0-9]*) TMUX_VERSION="${version%%[!0-9.]*}" ;;
		*) TMUX_VERSION="99.0" ;;
	esac
}
read_tmux_version

# tmux_at_least MAJOR.MINOR
tmux_at_least() {
	local major="${TMUX_VERSION%%.*}" minor="${TMUX_VERSION#*.}"
	[ "$major" -gt "${1%%.*}" ] || { [ "$major" -eq "${1%%.*}" ] && [ "$minor" -ge "${1#*.}" ]; }
}

supported_tmux_version_ok() {
	tmux_at_least "$SUPPORTED_VERSION" && return 0
	say "tmux-resurrect needs tmux $SUPPORTED_VERSION or newer, this is $TMUX_VERSION."
	return 1
}

get_tmux_option() {
	local value
	value="$(tmux show-option -gqv "$1" 2>/dev/null)"
	# see query
	[ "$TMUX_VERSION" = "3.4" ] && value="$(replace_all "$value" '\$' '$')"
	printf '%s\n' "${value:-$2}"
}

# --- messages --------------------------------------------------------------

# Without a client, tmux prints a message over the contents of a pane.
is_anybody_watching() { [ -n "$(tmux list-clients 2>/dev/null)" ]; }

# Tells the user something: in the status line after a key press, in the
# terminal when a script was started there.
say() {
	if [ "$OUTPUT" = "quiet" ] || { [ -z "$OUTPUT" ] && ! is_anybody_watching; }; then
		return
	elif [ "$OUTPUT" = "terminal" ]; then
		printf '%s\n' "$1"
	elif tmux_at_least 3.2; then
		tmux display-message -d 5000 "$(literal "$1")"
	else
		tmux display-message "$(literal "$1")"
	fi
}

# tmux prints "... returned 1" over a pane when a script fails that it started.
# Only a terminal gets the real status.
finish() { # STATUS
	[ "$OUTPUT" = "terminal" ] || exit 0
	exit "$1"
}

# Error messages of tmux and of hooks would cover the pane after a key press.
# They go to a file next to the saves instead.
keep_errors_in() { # NAME
	[ -d "$RESURRECT_DIR" ] && [ -w "$RESURRECT_DIR" ] && exec 2> "$RESURRECT_DIR/${RESURRECT_FILE_PREFIX}_$1.log"
}

# --- one save or restore at a time -----------------------------------------

# The lock is an option of the tmux server, which runs one command at a time.
# It is gone when the server is gone, so a crash cannot leave it behind.
lock() { # SECONDS TO WAIT
	local holder tries=$(($1 * 10))
	while :; do
		tmux if-shell -F "#{$lock_option}" '' "set-option -gq $lock_option $$" 2>/dev/null
		holder="$(tmux show-option -gqv "$lock_option" 2>/dev/null)"
		[ "$holder" = "$$" ] && return 0
		if [ -n "$holder" ] && ! kill -0 "$holder" 2>/dev/null; then
			# The script that held it was killed.
			tmux if-shell -F "#{==:#{$lock_option},$holder}" "set-option -gqu $lock_option"
			continue
		fi
		[ "$tries" -le 0 ] && return 1
		tries=$((tries - 1))
		sleep 0.1
	done
}

unlock() { tmux if-shell -F "#{==:#{$lock_option},$$}" "set-option -gqu $lock_option" 2>/dev/null; }

# --- files -----------------------------------------------------------------

host_name() { printf '%s' "${HOSTNAME:-$(uname -n)}"; }

# Sets RESURRECT_DIR.
find_resurrect_dir() {
	local dir default="${XDG_DATA_HOME:-$HOME/.local/share}/tmux/resurrect"
	[ -d "$HOME/.tmux/resurrect" ] && default="$HOME/.tmux/resurrect"
	dir="$(get_tmux_option "$resurrect_dir_option" "$default")"
	# shellcheck disable=SC2088 # a "~" that tmux did not expand
	case "$dir" in "~" | "~/"*) dir="$HOME${dir#\~}" ;; esac
	dir="$(replace_all "$dir" '$HOSTNAME' "$(host_name)")"
	RESURRECT_DIR="$(replace_all "$dir" '$HOME' "$HOME")"
}

last_resurrect_file() { printf '%s' "$RESURRECT_DIR/last"; }

# The last save of the tmux server that ran before this one.
previous_resurrect_file() { printf '%s' "$RESURRECT_DIR/previous"; }

# Both are links. Replacing a link in one step makes sure that it always points
# to a complete save.
point_to() { # LINK, SAVE
	ln -s "${2##*/}" "$1.$$" && mv -f "$1.$$" "$1"
}

target_of() { [ -L "$1" ] && printf '%s' "$RESURRECT_DIR/$(readlink "$1")"; } # LINK

# All saves, newest first. Their names contain the time.
all_resurrect_files() {
	local name
	# shellcheck disable=SC2010 # the names are ours, and a glob can get too long
	ls "$RESURRECT_DIR" 2>/dev/null |
		grep "^${RESURRECT_FILE_PREFIX}_.*\.${RESURRECT_FILE_EXTENSION}\$" |
		LC_ALL=C sort -r |
		while IFS= read -r name; do printf '%s\n' "$RESURRECT_DIR/$name"; done
}

# Every session that is in one of the saves, with the newest save it is in:
# "SESSION<u>FILE<u>NUMBER OF WINDOWS"
saved_sessions() {
	{
		target_of "$(last_resurrect_file)"
		echo
		all_resurrect_files | head -n 1000
	} | awk -v u="$u" '
		BEGIN { FS = "\t" }
		$0 != "" && !($0 in read_already) {
			read_already[$0]; file = $0; count = 0; split("", windows)
			while ((getline < file) > 0) {
				if ($1 != "window" || ($2 in seen)) continue
				if (!($2 in windows)) order[++count] = $2
				windows[$2]++
			}
			close(file)
			for (i = 1; i <= count; i++) { seen[order[i]]; print order[i] u file u windows[order[i]] }
		}
	'
}

# When a save was made, from its name: "2026-12-24 21:05"
time_of() { # FILE
	local t="${1##*"${RESURRECT_FILE_PREFIX}_"}"
	printf '%s' "${t:0:4}-${t:4:2}-${t:6:2} ${t:9:2}:${t:11:2}"
}

# A save without a pane is useless: tmux was starting, stopping or not answering.
has_panes() { grep -q "^pane$d" "$1" 2>/dev/null; }

capture_pane_contents_option_on() { [ "$(get_tmux_option "$pane_contents_option" "off")" = "on" ]; }

pane_contents_archive_file() { printf '%s' "$RESURRECT_DIR/pane_contents.tar.gz"; }

# The name of a pane's file in the archive. A session name can contain a slash.
pane_contents_name() { printf '%s' "pane-$(replace_all "$1" "/" "%2F"):$2.$3"; }

# --- hooks -----------------------------------------------------------------

# execute_hook NAME [ARGUMENT...]
execute_hook() {
	local hook args=""
	hook="$(get_tmux_option "$hook_prefix$1" "")"
	shift
	[ -n "$hook" ] || return 0
	[ "$#" -gt 0 ] && printf -v args '%q ' "$@"
	umask "$USER_UMASK"
	eval "$hook $args"
	umask 077
}
