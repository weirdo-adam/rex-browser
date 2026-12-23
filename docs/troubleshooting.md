# Troubleshooting

## The actions are missing from the palette

1. Is the module in the config dir? `ls ~/.config/rex/rex_browser.lua`.
2. Does `init.lua` pull it in?

   ```sh
   grep -A2 '^-- rex-browser' ~/.config/rex/init.lua
   ```

   Expected: the opening marker, `require("rex_browser")`, the closing marker.
3. Load check: `rex config check --json` — `errors` must be `null`. If it
   reports a Lua syntax error, the message names the file and line.
4. Reload and re-list:

   ```sh
   rex config reload
   rex actions --json | python3 -c \
     'import json,sys; print([a["name"] for a in json.load(sys.stdin)["actions"] if a["name"].startswith("browser_")])'
   ```

If `rex config reload` fails, the module file is already in place; fix the Lua
and reload again.

## `rex do browser_open_pane` says `os.execute` / unexpected result

You edited a different copy than the one Rex loads. Rex reads
`~/.config/rex/rex_browser.lua`; the repo keeps the source in
`plugin/rex_browser.lua`. Run `scripts/install.sh` (or copy the file) and reload.

## Open Here opens the wrong folder

The action anchors to the block that triggered it:

- From a terminal block it uses the **foreground process** cwd first, then the
  shell's cwd. An editor or `less` open in that pane can report a different
  cwd than the prompt you see.
- From a file browser block it uses the **selected entry**: a selected folder
  opens that folder, a selected file opens its parent. If the selection no
  longer exists, it falls back to the folder the browser is showing (its `pwd`).
- Pass `path=` to bypass resolution entirely:

  ```sh
  rex do browser_open_pane path=/tmp --json
  ```

To see what the block reports:

```sh
rex do -e '
local p = rex.block(rex.block_id):call("process", {})
return { fg = p.foreground and p.foreground.cwd,
         anc = (function() local t={} for _,a in ipairs(p.ancestors or {}) do t[#t+1]=a.cwd end return t end)() }
' --json
```

## Open Terminal Here starts in the wrong folder or the home directory

`browser_open_terminal` takes the same directory as Open Here. From a File
Browser block it uses the **selected entry**: a selected folder opens there, a
selected file opens its parent — so a browser with a file highlighted does not
land on the folder you are looking at. Pass `path=` to bypass resolution:

```sh
rex do browser_open_terminal path=/tmp --json
```

If the new shell shows the home directory, the anchor block reported nothing:
check `rex block ls --json` for the block id the action was called with, and
that it is still placed (`placement: placed`).

## Reveal in Finder does nothing / errors

- **`os.execute` / command not found**: non-macOS host, or a PATH without
  `/usr/bin` (the action runs `open` directly at `/usr/bin/open`; this error
  only appears on Linux).
- **"this block runs on another host"**: the block's host differs from the
  server host, and `open -R` can only reveal a local path. Run it from a block
  on this machine, or pass a local `path=`.
- **"The file … does not exist"**: the target vanished between resolution and
  the call. The action normally walks up to the nearest existing ancestor; pass
  an existing `path=` to confirm.

## Path resolution detail

`path=`/`value=` wins; then the block's selection/directory; then the home
directory. A file browser's selection is only used when that path still exists;
otherwise the browser's own `pwd` (`file://host/path`) is used. Missing leaves
walk up to the nearest existing ancestor (up to 64 levels). Relative paths
resolve against `rex.fs.home_dir()`.

## Install / uninstall

- Idempotent: running `scripts/install.sh` twice replaces the module and says
  `init.lua already requires rex_browser` the second time.
- `scripts/uninstall.sh` removes `rex_browser.lua` and the whole marked block,
  leaving other `require` lines alone; running it again prints
  `nothing to uninstall` and exits 0.
- `REX_BROWSER_SKIP_RELOAD=1` skips `rex config reload` (useful in tests).
- `REX_CONFIG_DIR=/some/dir` targets another config directory.

## The palette action works but the CLI returns nothing

The two are separate origins. Prompts (`rex.ui.pick`, `rex.ui.input`) only work
from the palette/key path; this plugin uses none, so both origins should return
the same shape: `{dir, block_id}` for Open Here / Open Terminal Here, `{path,
revealed}` for Reveal. If they differ, you are looking at a stale module —
reload.