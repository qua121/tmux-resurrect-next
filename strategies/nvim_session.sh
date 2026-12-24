#!/usr/bin/env bash

# "nvim session strategy"
#
# The same as the vim strategy, see 'vim_session.sh'.

PROGRAM=nvim exec "$(dirname "${BASH_SOURCE[0]}")/vim_session.sh" "$@"
