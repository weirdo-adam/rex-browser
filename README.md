# rex-browser

A small Rex plugin that opens a File Browser pane on the current directory.

It is a thin wrapper over Rex's built-in `com.superlogical.fs.browser` flavor:
no binaries, one Lua file, one action.

## What it does

In the command palette: **File Browser: Open Here** (category `Rex Browser`).

It splits a `com.superlogical.fs.browser` pane next to the block the action ran
in, showing the directory that block is working in:

1. `path=…` / `value=…` if given (a file means its folder; `~` and relative
   paths are expanded),
2. for a terminal block: the foreground process cwd, then its shell's cwd, then
   the directory reported with OSC 7,
3. for a file browser block: the folder of the selected entry,
4. otherwise the home directory.

If a path no longer exists it walks up to the nearest folder that does.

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

- Palette: `File Browser: Open Here`
- CLI: `rex do browser_open_pane`, `rex do browser_open_pane path=/tmp`

## Requirements

- Rex 1.1.0 or newer (uses `session.new_split` with `rex.layout.block`).