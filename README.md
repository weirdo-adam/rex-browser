# rex-browser

A small Rex plugin with two actions for the directory you are working in:

- **File Browser: Open Here** — split a File Browser pane on the current folder.
- **File Browser: Reveal in Finder** — show the selected item (or the folder) in
  Finder.

Both are thin wrappers over Rex's built-in capabilities: no binaries, one Lua
file.

## What it does

### File Browser: Open Here

Splits a `com.superlogical.fs.browser` pane next to the block the action ran in,
showing the directory that block is working in:

1. `path=…` / `value=…` if given (a file means its folder; `~` and relative
   paths are expanded),
2. for a terminal block: the foreground process cwd, then its shell's cwd, then
   the directory reported with OSC 7,
3. for a file browser block: the folder of the selected entry,
4. otherwise the home directory.

If a path no longer exists it walks up to the nearest folder that does.

### File Browser: Reveal in Finder

Runs `open -R` on the path the block points at:

1. `path=…` / `value=…` if given (file or folder),
2. the exact entry selected in a file browser block (a file stays a file), or
   the block's directory,
3. otherwise the home directory.

Missing paths walk up to the nearest entry that exists. It only works for paths
on the local machine: a block that lives on a remote host is refused, since
that path is not on this disk.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/weirdo-adam/rex-browser/master/install.sh | sh
```

The script copies `rex_browser.lua` into `~/.config/rex/`, adds a marked
`require("rex_browser")` block to `init.lua` (`-- rex-browser` / `-- /rex-browser`)
and runs `rex config reload`. From a clone, just run `./install.sh`; it uses the
local file.

Uninstall:

```sh
curl -fsSL https://raw.githubusercontent.com/weirdo-adam/rex-browser/master/uninstall.sh | sh
```

## Use

- Palette: `File Browser: Open Here`, `File Browser: Reveal in Finder`
- CLI: `rex do browser_open_pane`, `rex do browser_reveal`,
  `rex do browser_reveal path=/tmp`

## Requirements

- Rex 1.1.0 or newer (uses `session.new_split` with `rex.layout.block`).
- Reveal in Finder needs macOS (`open -R`).