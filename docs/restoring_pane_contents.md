# Restoring pane contents

With

    set -g @resurrect-capture-pane-contents 'on'

a save includes what the panes show and what you can scroll back to. Restored panes
show it above a new prompt.

To save only what is visible, without the scrollback:

    set -g @resurrect-pane-contents-area 'visible'

Keep in mind that the contents can include passwords and other secrets. They are
stored in `pane_contents.tar.gz` in the [directory of the saves](save_dir.md), which
only you can read.
