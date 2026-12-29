# rex-browser

A small Rex plugin with two actions for the directory you are working in:

- **File Browser: Open Here** — split a File Browser pane on the current folder.
- **File Browser: Reveal in Finder** — show the selected item (or the folder) in
  Finder.

Both are thin wrappers over Rex's built-in capabilities: no binaries, one Lua
file.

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

- Palette: `File Browser: Open Here`, `File Browser: Reveal in Finder`
- CLI: `rex do browser_open_pane`, `rex do browser_reveal`

Both accept `path=…` (or `value=…`) to act on another file or folder:

```sh
rex do browser_open_pane path=/tmp
rex do browser_reveal path=~/Developer
```

### Path resolution

Both actions resolve their target the same way:

1. `path=` / `value=` if given (`~` and relative paths are expanded).
2. What the calling block reports:
   - terminal block — foreground process cwd, then the shell's cwd, then the
     directory reported with OSC 7,
   - file browser block — the folder of the selected entry, or the folder the
     browser is showing when the selection no longer exists.
3. Otherwise the home directory.

A path that no longer exists walks up to the nearest ancestor that does.

### File Browser: Open Here

Splits a `com.superlogical.fs.browser` pane next to the calling block at the
resolved folder. Returns `{dir, block_id}`.

### File Browser: Reveal in Finder

Runs `open -R` on the resolved path; a selected file stays a file, so Finder
reveals it without opening it. Returns `{path, revealed}`. It only works for
paths on the local machine: a block that lives on a remote host is refused,
since that path is not on this disk.

## Requirements

- Rex 1.0.x for Reveal in Finder; File Browser: Open Here needs the
  `com.superlogical.fs.browser` flavor, which Rex 1.1.0 and newer provide.
  On 1.0.x the action reports that the server has no File Browser block.
- The plugin uses `rex.fs` when present and falls back to `rex.exec` with
  `test` and `$HOME` on 1.0.x.
- Reveal in Finder needs macOS (`open -R`).

## Development

```
scripts/install.sh      # install (from a clone: uses plugin/rex_browser.lua)
scripts/uninstall.sh    # remove module + init.lua block
scripts/check.sh        # shell syntax + Lua loads with both actions registered
```

The module source lives in `plugin/rex_browser.lua` and is copied flat into the
Rex config directory on install (Rex resolves `require` from that directory).
See `docs/design.md` for the reasoning and `AGENTS.md` for conventions.