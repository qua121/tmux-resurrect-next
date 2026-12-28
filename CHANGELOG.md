# Changelog

Numbers with a `#` are issues and pull requests of
[tmux-plugins/tmux-resurrect](https://github.com/tmux-plugins/tmux-resurrect/issues),
with `c#` of
[tmux-plugins/tmux-continuum](https://github.com/tmux-plugins/tmux-continuum/issues).

### v5.0.0, 2026-12-26

The first release of tmux-encore, which is built on tmux-resurrect v4.0.0 and
tmux-continuum. Options, keys, hooks and the format of the saves are the same. The file to
run without TPM is `encore.tmux`.

**Saving**

- A save that is empty or incomplete never replaces the last one. (#115, #287, #339,
  #346, #483, #576, #578)
- Two saves in the same second no longer leave `last` pointing to nothing. (#598, #599)
- Only one save or restore runs at a time. (#379, #383, #600, c#169)
- A save looks at the list of processes once instead of once per pane. 100 panes take
  0.1 instead of 2.8 seconds. (#544, #595)
- The command of a pane is the program in the foreground: no more commands of other
  panes, several commands at once, or background jobs. (#253, #392, #433, #467, #590,
  #591, #603)
- Programs that tmux started itself, as in `tmux new-window htop`, are saved. (#338,
  #517)
- On Linux, arguments with spaces and quotes are saved correctly, with a backslash where
  the shell needs one. (#60, #162, #292, #499, #540)
- Saves work when tmux was started without a locale. (#568)
- Empty pane titles no longer mix up the fields of a save. (#415, #564, #581, #583,
  #602)
- Only the user can read saves and pane contents. (#561, #562)
- `@resurrect-dir` can contain spaces, and `$HOME` with tmux 3.4. (#529, #548)
- New hook `@resurrect-hook-pre-save-all`. (#574)

**Restoring**

- Sessions, windows and panes are found by their exact name and number. `work` is
  restored even if there is a `work-2`. (#304, #575, #596, #597)
- An empty save is not restored. It used to close the running session. (#403, #494,
  #578)
- Active windows and panes come back without a client, too. (#322, #384, #535)
- All panes come back in windows with many of them. (#223, #437, #492)
- Directories and names with special characters come back unchanged, for example two
  spaces, `#` or a `;` at the end. They are never taken for a command.
- New windows of a restored session start in the directory of the session, not in the
  one of its first pane. (#90, #336, #364, #477)
- Sessions keep their order. (#476)
- `base-index` can change between a save and a restore.
- A pane whose contents are restored looks exactly as before. They do not get lost
  with fish and slow shells, the first lines do not scroll out of view, prompts of one
  line do not pile up, zsh and fish are login shells, and `default-command` can contain
  `&&`. (#98,
  #217, #496, #497, #503, #526, #528, #538, #549, #555, #580)
- Programs are recognized when they were started with their full path. (#247, #353,
  #530)
- Arguments of `->` commands with `*` are kept as they were. (#587, #588, #604)
- A command line that could do something else than before is typed, but not run. File
  names with special characters are never taken for a command.
- When several `->` entries match, the longest match counts.
- `vim -S file` keeps its session file. (#378)
- What exists is not renamed or resized, and does not lose the focus.
- A first session with a name that you gave it stays, and so does one that is in use.
- An untouched first window no longer remains next to the restored ones. (c#50)

**New**

- The command `tmux-resurrect`: save, restore and list from a terminal. It starts tmux
  if necessary. (#139, #213, #270, #491, #509, #524)
- Restoring a single session, also from an older save. (#181, #243, #261, #447)
- A menu of closed sessions: `@resurrect-restore-session`.

**From tmux-continuum**

- Periodic saves (`@continuum-save-interval`) and automatic restores
  (`@continuum-restore`) are built in. Periodic saves are off by default.
- They do not depend on the status line or on a client. (c#22, c#42, c#48, c#99, c#145)
- Another tmux server is recognized reliably, so that the automatic restore is not
  skipped at random. (c#90, c#170)
- The last save from before a restart is kept as `previous`. (c#159)
- `#{continuum_status}` shows the right value. (c#24, c#31)
- The interval can be given in seconds.

**Removed**

- Support for tmux before 2.7.
- The save command strategy `linux_procfs`. The default does the same now. The option
  still accepts the name.
- The deprecated "restoring shell history" feature.

### v4.0.0, 2022-04-10
- Proper handling of `automatic-rename` window option.
- save and restore tmux pane title (breaking change: you have to re-save to be
  able to properly restore!)

### v3.0.0, 2021-08-30
- save and restore tmux pane contents (@laomaiweng)
- update tmux-test to solve issue with recursing git submodules in that project
- set options quietly in `encore.tmux` script
- improve pane contents restoration: `cat <file>` is no longer shown in pane
  content history
- refactoring: drop dependency on `paste` command
- bugfix for pane contents restoration
- expand tilde char `~` if used with `@resurrect-dir`
- do not save empty trailing lines when pane content is saved
- do not save pane contents if pane is empty (only for 'save pane contents'
  feature)
- "save pane contents" feature saves files to a separate directory
- archive and compress pane contents file
- make archive & compress pane contents process more portable
- `mutt` added to the list of automatically restored programs
- added guide for migrating from tmuxinator
- fixed a bug for restoring commands on tmux 2.5 (and probably tmux 2.4)
- do not create another resurrect file if there are no changes (credit @vburdo)
- allow using '$HOSTNAME' in @resurrect-dir
- add zsh history saving and restoring
- delete resurrect files older than 30 days, but keep at least 5 files
- add save and restore hooks
- always use `-ao` flags for `ps` command to detect commands
- Deprecate restoring shell history feature.
- `view` added to the list of automatically restored programs
- Enable vim session strategy to work with custom session files,
  e.g. `vim -S Session1.vim`.
- Enable restoring command arguments for inline strategies with `*` character.
- Kill session "0" if it wasn't restored.
- Add `@resurrect-delete-backup-after` option to specify how many days of
  backups to keep - default is 30.

### v2.4.0, 2015-02-23
- add "tmux-test"
- add test for "resurrect save" feature
- add test for "resurrect restore" feature
- make the tests work and pass on travis
- add travis badge to the readme

### v2.3.0, 2015-02-12
- Improve fetching proper window_layout for zoomed windows. In order to fetch
  proper value, window has to get unzoomed. This is now done faster so that
  "unzoom,fetch value,zoom" cycle is almost unnoticable to the user.

### v2.2.0, 2015-02-12
- bugfix: zoomed windows related regression
- export save and restore script paths so that 'tmux-resurrect-save' plugin can
  use them
- enable "quiet" saving (used by 'tmux-resurrect-save' plugin)

### v2.1.0, 2015-02-12
- if restore is started when there's only **1 pane in the whole tmux server**,
  assume the users wants the "full restore" and overrwrite that pane.

### v2.0.0, 2015-02-10
- add link to the wiki page for "first pane/window issue" to the README as well
  as other tweaks
- save and restore grouped sessions (used with multi-monitor workflow)
- save and restore active and alternate windows in grouped sessions
- if there are no grouped sessions, do not output empty line to "last" file
- restore active and alternate windows only if they are present in the "last" file
- refactoring: prefer using variable with tab character
- remove deprecated `M-s` and `M-r` key bindings (breaking change)

### v1.5.0, 2014-11-09
- add support for restoring neovim sessions

### v1.4.0, 2014-10-25
- plugin now uses strategies when fetching pane full command. Implemented
  'default' strategy.
- save command strategy: 'pgrep'. It's here only if fallback is needed.
- save command strategy: 'gdb'
- rename default strategy name to 'ps'
- create `expect` script that can fully restore tmux environment
- fix default save command strategy `ps` command flags. Flags are different for
  FreeBSD.
- add bash history saving and restoring (@rburny)
- preserving layout of zoomed windows across restores (@Azrael3000)

### v1.3.0, 2014-09-20
- remove dependency on `pgrep` command. Use `ps` for fetching process names.

### v1.2.1, 2014-09-02
- tweak 'new_pane' creation strategy to fix #36
- when running multiple tmux server and for a large number of panes (120 +) when
  doing a restore, some panes might not be created. When that is the case also
  don't restore programs for those panes.

### v1.2.0, 2014-09-01
- new feature: inline strategies when restoring a program

### v1.1.0, 2014-08-31
- bugfix: sourcing `variables.sh` file in save script
- add `Ctrl` key mappings, deprecate `Alt` keys mappings.

### v1.0.0, 2014-08-30
- show spinner during the save process
- add screencast script
- make default program running list even more conservative

### v0.4.0, 2014-08-29
- change plugin name to `tmux-resurrect`. Change all the variable names.

### v0.3.0, 2014-08-29
- bugfix: when top is running the pane `$PWD` can't be saved. This was causing
  issues during the restore and is now fixed.
- restoring sessions multiple times messes up the whole environment - new panes
  are all around. This is now fixed - pane restorations are now idempotent.
- if pane exists from before session restore - do not restore the process within
  it. This makes the restoration process even more idempotent.
- more panes within a window can now be restored
- restore window zoom state

### v0.2.0, 2014-08-29
- bugfix: with vim 'session' strategy, if the session file does not exist - make
  sure vim does not contain `-S` flag
- enable restoring programs with arguments (e.g. "rails console") and also
  processes that contain program name
- improve `irb` restore strategy

### v0.1.0, 2014-08-28
- refactor checking if saved tmux session exists
- spinner while tmux sessions are restored

### v0.0.5, 2014-08-28
- restore pane processes
- user option for disabling pane process restoring
- enable whitelisting processes that will be restored
- expand readme with configuration options
- enable command strategies; enable restoring vim sessions
- update readme: explain restoring vim sessions

### v0.0.4, 2014-08-26
- restore pane layout for each window
- bugfix: correct pane ordering in a window

### v0.0.3, 2014-08-26
- save and restore current and alternate session
- fix a bug with non-existing window names
- restore active pane for each window that has multiple panes
- restore active and alternate window for each session

### v0.0.2, 2014-08-26
- saving a new session does not remove the previous one
- make the directory where sessions are stored configurable
- support only Tmux v1.9 or greater
- display a nice error message if saved session file does not exist
- added README

### v0.0.1, 2014-08-26
- started a project
- basic saving and restoring works
