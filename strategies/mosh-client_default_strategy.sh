#!/usr/bin/env bash

# "mosh-client default strategy"
#
# Example mosh-client process:
#   mosh-client -# charm tmux at | 198.199.104.142 60001
#
# When executed, the above will fail. This strategy handles that.

ORIGINAL_COMMAND="$1"

mosh_command() {
	local args
	# "-# charm tmux at |" is a single argument, so there are backslashes in it
	args="$(printf '%s' "$ORIGINAL_COMMAND" | sed 's/\\\(.\)/\1/g')"

	args="${args#*-#}"
	args="${args%|*}"

	echo "mosh $args"
}

main() {
	echo "$(mosh_command)"
}
main
