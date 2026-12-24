#!/usr/bin/env bash
#
# Runs the tests: tests/run.sh [-v] [name pattern]
#
#   TMUX_BIN=/path/to/tmux     test with another tmux (default: the one in PATH)
#   PLUGIN_DIR=/path/to/plugin test another copy of the plugin
#   JOBS=n                     tests to run at the same time (default 8)
#   KEEP=1                     keep the temporary directories

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export TMUX_BIN="${TMUX_BIN:-$(command -v tmux)}" PLUGIN_DIR="${PLUGIN_DIR:-$(dirname "$HERE")}" KEEP HERE
[ "$1" = "-v" ] && { export VERBOSE=1; shift; }
PATTERN="${1:-.}"

run_one() {
	local file="${1%%:*}" name="${1##*:}" out status
	out="$( (
		source "$HERE/helpers.sh"
		source "$file"
		trap teardown EXIT
		setup
		"$name"
	) 2>&1 </dev/null )"
	status=$?
	case "$status" in
		0) echo "ok    $name" ;;
		77) echo "skip  $name:$out" ;;
		*) echo "FAIL  $name"; printf '%s\n' "$out" ;;
	esac
	return 0
}
export -f run_one

results="$(mktemp "${TMPDIR:-/tmp}/trs-results.XXXXXX")"
grep -hoE '^test_[a-z0-9_]+' /dev/null "$HERE"/*_test.sh >/dev/null || { echo "no tests found"; exit 1; }
for file in "$HERE"/*_test.sh; do
	grep -oE '^test_[a-z0-9_]+' "$file" | grep -E "$PATTERN" | sed "s|^|$file:|"
done | xargs -P "${JOBS:-8}" -I{} bash -c 'run_one "$1"' _ {} | tee "$results" | { [ -n "$VERBOSE" ] && cat || grep -v '^ok '; }

ok="$(grep -c '^ok ' "$results")"; bad="$(grep -c '^FAIL ' "$results")"; skipped="$(grep -c '^skip ' "$results")"
rm -f "$results"
echo "$("$TMUX_BIN" -V): $ok passed, $bad failed, $skipped skipped"
[ "$bad" -eq 0 ] && [ "$ok" -gt 0 ]
