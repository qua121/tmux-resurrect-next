# Automatic saving and restoring

This used to be a plugin of its own, tmux-continuum. The options have kept their
names. You do not need tmux-continuum any more, but it does no harm if it is there.

### Saving

    set -g @continuum-save-interval '15'

saves every 15 minutes, `'90s'` every 90 seconds. `'0'` switches it off, also while
tmux is running. A state that did not change is not saved again.

A small script waits in the background for the next save. It depends neither on the
status line nor on a client being attached.

### Restoring

    set -g @continuum-restore 'on'

restores the last save when the tmux server starts. While the file
`~/tmux_no_auto_restore` exists, it does not.

By default this happens only in the first 10 seconds of the server, so that loading
the configuration again later does not restore anything. The option
`@continuum-restore-max-delay` changes that number.

### More than one tmux server

Servers that use the same directory would overwrite each other's saves. So only the
first one saves and restores automatically. To save another server as well, give it
a [directory](save_dir.md) of its own.

### Status line

`#{continuum_status}` in `status-right` or `status-left` shows the interval, or
`off`:

    set -g status-right 'Saving: #{continuum_status}'

These options add text or colors around it:

    set -g @continuum-status-on-wrap-style '#[fg=green]#{value}#[default]'
    set -g @continuum-status-off-wrap-style '#[fg=red]#{value}#[default]'

### Starting tmux at login

This is up to the system. With systemd, for example, put this into
`~/.config/systemd/user/tmux.service`:

```ini
[Unit]
Description=tmux

[Service]
Type=forking
ExecStart=/usr/bin/tmux new-session -d
ExecStop=%h/.tmux/plugins/tmux-resurrect-next/bin/tmux-resurrect save
ExecStop=/usr/bin/tmux kill-server

[Install]
WantedBy=default.target
```

and run `systemctl --user enable tmux`. With `@continuum-restore` set to `on`, your
sessions are there when you log in, and `ExecStop` saves them once more when you
log out. The tests of this project do not cover this file.
