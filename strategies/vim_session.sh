#!/usr/bin/env bash

# "vim session strategy"
#
# Restores a vim session from the 'Session.vim' file, if it exists.
# A session file that was named explicitly (`vim -S work.vim`) is kept.
# Without a session file, the original command is used again.

ORIGINAL_COMMAND="$1"
DIRECTORY="$2"
PROGRAM="${PROGRAM:-vim}"

session_file_of_the_command() {
	local regex=' -S (([^ \]|\\.)+)'
	[[ " $ORIGINAL_COMMAND " =~ $regex ]] && printf '%s' "${BASH_REMATCH[1]}" | sed 's/\\\(.\)/\1/g'
}

main() {
	local file
	file="$(session_file_of_the_command)"
	if [ -n "$file" ] && { [ -e "$file" ] || [ -e "$DIRECTORY/$file" ]; }; then
		echo "$ORIGINAL_COMMAND"
	elif [ -e "$DIRECTORY/Session.vim" ]; then
		echo "$PROGRAM -S"
	elif [[ " $ORIGINAL_COMMAND " == *" -S "* ]]; then
		# The session file is gone, so -S would fail.
		echo "$PROGRAM"
	else
		echo "$ORIGINAL_COMMAND"
	fi
}
main
