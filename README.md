# rex-browser

A small Rex plugin with three actions for the directory you are working in:

- **File Browser: Open Here** — split a File Browser pane on the current folder.
- **File Browser: Open Terminal Here** — split a terminal pane in the current
  folder (useful from a File Browser pane, which the native split does not
  start in the folder you are looking at).
- **File Browser: Reveal in Finder** — show the selected item (or the folder) in
  Finder.

All three are thin wrappers over Rex's built-in capabilities: no binaries, one
Lua file.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/weirdo-adam/rex-browser/master/scripts/install.sh | sh
```

The script copies `plugin/rex_browser.lua` into `~/.config/rex/`, adds a marked
`require("rex_browser")` block to `init.lua` (`-- rex-browser` / `-- /rex-browser`)
and runs `rex config reload`. From a clone, run `scripts/install.sh`; it uses the
local file.

Uninstall:

```sh
curl -fsSL https://raw.githubusercontent.com/weirdo-adam/rex-browser/master/scripts/uninstall.sh | sh
```

## Use

- Palette: `File Browser: Open Here`, `File Browser: Open Terminal Here`,
  `File Browser: Reveal in Finder`
- CLI: `rex do browser_open_pane`, `rex do browser_open_terminal`,
  `rex do browser_reveal`, `rex do browser_open_terminal path=/tmp`

### File Browser: Open Here / Open Terminal Here

Both split a new pane next to the block the action ran in, showing the
directory that block is working in:

1. `path=…` / `value=…` if given (a file means its folder; `~` and relative
   paths are expanded),
2. for a terminal block: the foreground process cwd, then its shell's cwd, then
   the directory reported with OSC 7,
3. for a file browser block: the folder of the selected entry,
4. otherwise the home directory.

If a path no longer exists it walks up to the nearest folder that does.

They differ only in the pane they open: `com.superlogical.fs.browser` with
`options.working_dir`, or `com.superlogical.terminal.shell` with `options.cwd`.

### File Browser: Reveal in Finder

Runs `open -R` on the path the block points at:

1. `path=…` / `value=…` if given (file or folder),
2. the exact entry selected in a file browser block (a file stays a file), or
   the block's directory,
3. otherwise the home directory.

Missing paths walk up to the nearest entry that exists. It only works for paths
on the local machine: a block that lives on a remote host is refused, since
that path is not on this disk.

## Requirements

- Rex 1.1.0 or newer (uses `session.new_split` with `rex.layout.block`).
- Reveal in Finder needs macOS (`open -R`).

## Development

```
scripts/install.sh      # install (from a clone: uses plugin/rex_browser.lua)
scripts/uninstall.sh    # remove module + init.lua block
scripts/check.sh        # shell syntax + Lua loads with all actions registered
```

The module source lives in `plugin/rex_browser.lua` and is copied flat into the
Rex config directory on install (Rex resolves `require` from that directory).
See `docs/design.md` for the reasoning and `AGENTS.md` for conventions.
