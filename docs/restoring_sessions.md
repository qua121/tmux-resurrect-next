# Restoring a session or an older save

All saves are kept for 30 days (see `@resurrect-delete-backup-after`), so more can
come back than what was open last.

### One session

A session that you closed is not in the last save any more, but it is in an older
one. This looks for the newest save that has it:

    tmux-resurrect restore project

`tmux-resurrect sessions` lists all sessions that can be restored, with the time of
the save they are in. The [README](../README.md#on-the-command-line) tells how to
set up the command.

In tmux, the same is possible with a menu of all closed sessions. It has no key by
default. This sets it to `prefix + Ctrl-e`:

    set -g @resurrect-restore-session 'C-e'

The menu needs tmux 3.0. Older versions ask for the name of the session.

### An older save

`tmux-resurrect list` shows all saves. Restore one of them with:

    tmux-resurrect restore --file ~/.local/share/tmux/resurrect/tmux_resurrect_20261224T210500.txt

What is already running stays as it is. To get exactly the state of the save, start
with a new tmux server.

The contents of the panes are only kept for the last save.

### The save from before a restart

If you save periodically and did not restore after a restart, the last save shows
the new, nearly empty tmux after a while. The one from before the restart is still
there:

    tmux-resurrect restore --previous
