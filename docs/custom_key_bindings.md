# Key bindings

The default key bindings are:

- `prefix + Ctrl-s` - save
- `prefix + Ctrl-r` - restore

To change these, add to `.tmux.conf`:

    set -g @resurrect-save 'S'
    set -g @resurrect-restore 'R'

The [menu of closed sessions](restoring_sessions.md) has no key by default:

    set -g @resurrect-restore-session 'E'

An option can have several keys, with a space between them.
