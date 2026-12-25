# Contributing

### Reporting a bug

Please open an issue with

- what you did, what you expected and what happened,
- the output of `tmux -V` and `bash --version`, and your operating system,
- the lines of your `.tmux.conf` that contain `resurrect` or `continuum`,
- for a wrong restore: the save, that is the file that `last` points to in the
  [directory of the saves](docs/save_dir.md). It contains the names of your
  directories and the arguments of your programs, so have a look at it first,
- `tmux_resurrect_save.log` or `tmux_resurrect_restore.log` from the same directory, if they are not empty.

An AI reads the issues, usually once a month. The owner of the repository decides
about releases and about everything that cannot be undone.

### Changing something

    tests/run.sh             # all tests
    tests/run.sh roundtrip   # tests with "roundtrip" in their name

Every test starts its own tmux server with a home directory of its own. Another
tmux is used with `TMUX_BIN=/path/to/tmux tests/run.sh`.

- A fix comes with a test that fails without it.
- Options, hooks and the format of the saves stay compatible with the original
  tmux-resurrect.
- The scripts have to run with bash 3.2 and the tools of macOS.
