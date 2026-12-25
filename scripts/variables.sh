# shellcheck shell=bash disable=SC2034
# Names and defaults of all options. Every script sources this file first.

# --- key bindings ---

default_save_key="C-s"
save_option="@resurrect-save"
save_path_option="@resurrect-save-script-path"

default_restore_key="C-r"
restore_option="@resurrect-restore"
restore_path_option="@resurrect-restore-script-path"

# Opens a menu of the sessions that are in a save but not running.
# There is no default key.
restore_session_option="@resurrect-restore-session"

# --- where saves are kept ---

resurrect_dir_option="@resurrect-dir"

delete_backup_after_option="@resurrect-delete-backup-after"
default_delete_backup_after="30" # days

# --- programs ---

# Programs that are always restored.
default_proc_list_option="@resurrect-default-processes"
default_proc_list='vi vim view nvim emacs man less more tail top htop irssi weechat mutt'

# Programs the user adds to that list.
#  'false' - nothing is restored
#  ':all:' - all programs are restored
#  'my_program foo another_program'
restore_processes_option="@resurrect-processes"
restore_processes=""

# Part of an option name. Example:
#   set -g @resurrect-strategy-vim "session"
restore_process_strategy_option="@resurrect-strategy-"

inline_strategy_token="->"
inline_strategy_arguments_token="*"

# How the command that runs in a pane is found. "ps" is built in, the others
# are the scripts in save_command_strategies/.
save_command_strategy_option="@resurrect-save-command-strategy"
default_save_command_strategy="ps"

# --- pane contents ---

pane_contents_option="@resurrect-capture-pane-contents"
# 'visible' - only what the pane shows
# 'full'    - the scrollback too
pane_contents_area_option="@resurrect-pane-contents-area"
default_pane_contents_area="full"

# --- other ---

# Set to 'on' to never replace a pane that exists.
overwrite_option="@resurrect-never-overwrite"

# Hooks are named ${hook_prefix}${name}, e.g. "@resurrect-hook-post-save-all".
hook_prefix="@resurrect-hook-"

# --- periodic save and automatic restore (the options of tmux-continuum) ---

# Minutes between two saves, or seconds with an "s": '15', '90s'. Unset or 0: off.
auto_save_interval_option="@continuum-save-interval"

# When the last save was made (unix time).
last_save_time_option="@continuum-save-last-timestamp"

# 'on' restores the last save when the tmux server starts.
auto_restore_option="@continuum-restore"
auto_restore_halt_file="$HOME/tmux_no_auto_restore"
# Seconds after the start of the server in which that may happen.
auto_restore_max_delay_option="@continuum-restore-max-delay"
default_auto_restore_max_delay="10"

# Text around the interval that "#{continuum_status}" shows in the status line,
# for example "#[fg=green]#{value}#[default]".
status_on_style_wrap_option="@continuum-status-on-wrap-style"
status_off_style_wrap_option="@continuum-status-off-wrap-style"

# --- internal state, kept in the tmux server ---

# Set in every session that came from a save.
restored_option="@resurrect-restored"
# Set when the automatic restore of this server has happened, or is not wanted.
auto_restore_done_option="@resurrect-auto-restore-done"
lock_option="@resurrect-lock"
background_pid_option="@resurrect-background-pid"
