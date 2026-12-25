# Where saves are kept

Saves are in `~/.tmux/resurrect` if that directory exists, and otherwise in
`~/.local/share/tmux/resurrect` (or under `$XDG_DATA_HOME`, if it is set). To use
another directory:

    set -g @resurrect-dir '/some/path'

`$HOME`, `$HOSTNAME` and a `~` at the start are replaced. Other variables are not.

| File | |
|---|---|
| `tmux_resurrect_<time>.txt` | A save |
| `last` | A link to the last save |
| `previous` | A link to the last save of the tmux server that ran before. Exists with periodic saves |
| `pane_contents.tar.gz` | What the panes showed, for the last save |
| `tmux_resurrect_save.log`, `tmux_resurrect_restore.log` | Error messages of the last save and restore |
| `.server` | The tmux server that saves periodically |

Only you can read new files, because the contents of a pane or the arguments of a
program can be secret.

### The format

A save is a text file with one item per line and a tab between the fields:

    pane     session  window  active  :flags  index  title  :directory  active  program  :command line
    window   session  window  :name  active  :flags  layout  automatic-rename, or ":" if it is not set
    grouped_session  name  original session  :last window  :active window
    state    session of the client  last session of the client
    session  name  :directory for new windows
    inexact  session  window  pane  :command line that is typed, but not run

The last two are new. The original skips them, so it can read these files, too.
