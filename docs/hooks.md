# Hooks

A hook is a command of yours that runs during a save or a restore. Set it in
`.tmux.conf`:

| Option | When it runs |
|---|---|
| `@resurrect-hook-pre-save-all` | before a save |
| `@resurrect-hook-post-save-layout` | when the save file is written. Its path is the argument of the command, which may change the file |
| `@resurrect-hook-post-save-all` | after a save |
| `@resurrect-hook-pre-restore-all` | before a restore |
| `@resurrect-hook-pre-restore-pane-processes` | when all sessions, windows and panes are there, before the programs are started |
| `@resurrect-hook-post-restore-all` | after a restore |

Error messages of a hook go to `save.log` or `restore.log` in the
[directory of the saves](save_dir.md).

### Example

This saves and restores the position of the terminal window, for most terminals in
X11:

    set -g @resurrect-hook-post-save-all 'eval $(xdotool getwindowgeometry --shell $WINDOWID); echo 0,$X,$Y,$WIDTH,$HEIGHT > $HOME/.local/share/tmux/resurrect/geometry'
    set -g @resurrect-hook-pre-restore-all 'wmctrl -i -r $WINDOWID -e $(cat $HOME/.local/share/tmux/resurrect/geometry)'
