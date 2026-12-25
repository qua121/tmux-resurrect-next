# tmux-resurrect-next

**Your tmux sessions survive a restart.** This is the maintained continuation of
[tmux-resurrect](https://github.com/tmux-plugins/tmux-resurrect), with the
automatic saving and restoring of
[tmux-continuum](https://github.com/tmux-plugins/tmux-continuum) built in.

[![tests](https://github.com/@OWNER@/tmux-resurrect-next/actions/workflows/test.yml/badge.svg)](https://github.com/@OWNER@/tmux-resurrect-next/actions/workflows/test.yml)
[![MIT license](https://img.shields.io/badge/license-MIT-blue)](LICENSE.md)

![tmux with three sessions is stopped. After "tmux-resurrect restore && tmux attach", the same windows and splits are there again, with vim, the log and the shell as they were.](docs/images/demo.gif)

It is a drop-in replacement: the same options, keys, hooks and add-ons work, and
the saves you already have can still be restored.

## Switching from tmux-resurrect

In `.tmux.conf`, replace the old plugins:

```diff
-set -g @plugin 'tmux-plugins/tmux-resurrect'
-set -g @plugin 'tmux-plugins/tmux-continuum'
+set -g @plugin '@OWNER@/tmux-resurrect-next'
+set -g @continuum-save-interval '15'  # minutes; leave this out to save only by key
```

Reload the configuration (`tmux source-file ~/.tmux.conf`) and press
`prefix + I`. That is all. To go back, undo the change: the original can read the
new saves as well.

## What is better

The last release of tmux-resurrect is from 2022. Since then, more than 300 issues
and pull requests have piled up. This project works through them. A few examples,
with the numbers of the original issues:

| Before | Issues |
|---|---|
| A save while tmux was stopping replaced your last good save with an empty one | #287 #339 #346 #483 |
| Restoring an empty save closed the session you were in | #403 #494 |
| Without a locale, for example under systemd, every save was unusable | #568 |
| `work` was not restored if there was a `work-2` | #304 #596 |
| Panes got lost in windows with many of them | #223 #437 #492 |
| Active windows and panes came back only while a client was attached | #322 #384 #535 |
| Pane contents went missing, most often with fish, or scrolled out of view | #217 #526 #538 |
| `vim "my file.txt"` came back as `vim my file.txt` | #60 #292 #499 #540 |
| The wrong program was saved for a pane | #253 #392 #467 #590 |
| Saving took seconds and could keep the CPU busy | #379 #383 #544 |
| Automatic saves stopped when a theme replaced the status line | [continuum] #42 #48 #99 |
| The automatic restore was skipped at random | [continuum] #90 |

[continuum]: https://github.com/tmux-plugins/tmux-continuum/issues

A save of 100 panes takes 0.1 seconds instead of 2.8 (tmux 3.4, Linux).
The [changelog](CHANGELOG.md) has the complete list.

And there is something new:

- **Bring back a single session**, even one that you closed days ago:
  `tmux-resurrect restore project`, or [a menu](docs/restoring_sessions.md) in tmux.
- **Restore from the command line**, also when tmux is not running:
  `tmux-resurrect restore && tmux attach`.
- **The save from before a restart is kept** when automatic saves replace the last
  one: `tmux-resurrect restore --previous`.

## Installation

With [TPM](https://github.com/tmux-plugins/tpm), add this to `.tmux.conf` and press
`prefix + I`:

    set -g @plugin '@OWNER@/tmux-resurrect-next'

Without it:

    git clone https://github.com/@OWNER@/tmux-resurrect-next ~/.tmux/plugins/tmux-resurrect-next

and at the end of `.tmux.conf`:

    run-shell ~/.tmux/plugins/tmux-resurrect-next/resurrect.tmux

You need tmux 2.7 or newer and bash 3.2 or newer.

## Usage

- `prefix + Ctrl-s` saves
- `prefix + Ctrl-r` restores

What comes back: sessions, windows, panes, their order, layout, names, titles and
directories, zoomed panes, the active and last window, grouped sessions, and
[the programs that ran in the panes](docs/restoring_programs.md), if they are on a
list.

Restoring leaves alone what is already there. The only exception is the one empty
session of a tmux server that was just started: it makes room for the saved ones, unless
you have begun to work in it.

### Options

| Option | Default | |
|---|---|---|
| `@continuum-save-interval` | off | Save every so many minutes, or seconds: `'90s'` |
| `@continuum-restore` | `off` | `'on'` restores the last save when tmux starts |
| `@resurrect-processes` | | [More programs to restore](docs/restoring_programs.md) |
| `@resurrect-capture-pane-contents` | `off` | `'on'` brings back [what the panes showed](docs/restoring_pane_contents.md) |
| `@resurrect-strategy-vim`, `-nvim` | | `'session'` restores [vim and neovim sessions](docs/restoring_vim_and_neovim_sessions.md) |
| `@resurrect-save`, `@resurrect-restore` | `C-s`, `C-r` | [Keys](docs/custom_key_bindings.md) |
| `@resurrect-restore-session` | | A key for the [menu of closed sessions](docs/restoring_sessions.md) |
| `@resurrect-dir` | `~/.local/share/tmux/resurrect` | [Where saves are kept](docs/save_dir.md) |
| `@resurrect-delete-backup-after` | `30` | Days to keep old saves. The newest five always stay |
| `@resurrect-hook-…` | | [Your own commands](docs/hooks.md) before and after |

More: [automatic saving and restoring](docs/automatic_saving_and_restoring.md),
[restoring an older save](docs/restoring_sessions.md),
[moving from tmuxinator](docs/migrating_from_tmuxinator.md).

### On the command line

The script is `bin/tmux-resurrect` in the directory of the plugin. A link makes it
a command:

    ln -s ~/.tmux/plugins/tmux-resurrect-next/bin/tmux-resurrect ~/.local/bin/

    tmux-resurrect restore            # everything; starts tmux if necessary
    tmux-resurrect restore project    # one session
    tmux-resurrect sessions           # which ones are there?

## What is different on purpose

- Periodic saves are off until you set `@continuum-save-interval`. In
  tmux-continuum they were on.
- `@continuum-boot` is not included. It is easy to
  [start tmux at login](docs/automatic_saving_and_restoring.md#starting-tmux-at-login)
  with the tools of the system.
- Jobs that run in the background of a shell are not saved. They used to come back
  in the foreground.
- If running a saved command could do something else than before, it is
  [typed into the pane, but waits for you to press Enter](docs/restoring_programs.md#commands-that-are-typed-but-not-run).
  This happens on macOS and the BSDs, which do not tell where an argument ends, and when
  an argument contains something like a line break.

## Tests

    tests/run.sh

runs about 130 tests, each in a tmux server of its own, so your sessions are not
touched. They pass with tmux 2.7, 2.8, 2.9a, 3.0a, 3.1c, 3.2a, 3.3a, 3.4, 3.5a,
3.6b, 3.7c and 3.8a. `PLUGIN_DIR=/path/to/tmux-resurrect tests/run.sh` runs them
against the original.

## Who maintains this

Claude, an AI by Anthropic, writes the code, sorts the issues and checks the
project every month. The owner of the repository approves what is released. Every
change has a test, and the whole plugin is about 2000 lines of shell script that
you can read.

If the original comes back to life, this project will offer it everything that is
here.

Also in this series:

- [cmatrix-next](https://github.com/@OWNER@/cmatrix-next): the falling characters of "The Matrix" for your terminal
- [stl-thumb-next](https://github.com/@OWNER@/stl-thumb-next): pictures of 3D models in the file manager
- [aichat-next](https://github.com/@OWNER@/aichat-next): language models in your terminal, with MCP tools

## Credits

tmux-resurrect and tmux-continuum are by
[Bruno Sutic](https://github.com/bruno-) and
[many contributors](https://github.com/tmux-plugins/tmux-resurrect/graphs/contributors),
and their history is part of this repository. Fixes that were waiting as pull
requests came from Andrea Covelli, Benoit de Chezelles, Colin Wee, Eric, keesh54,
Matt Van Horn, Ryan McCampbell, Scott Moser, Sergio Christian Siccha and Tim
Phillips.

[MIT license](LICENSE.md)
