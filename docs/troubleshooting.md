# Troubleshooting

Path resolution is described in `design.md`; this file is symptom-first.

## The actions are missing from the palette

1. Is the module in the config dir? `ls ~/.config/rex/rex_browser.lua`
2. Does `init.lua` pull it in? `grep -A2 '^-- rex-browser' ~/.config/rex/init.lua`
   should show the opening marker, `require("rex_browser")` and the closing
   marker. If the opening marker is stale, `scripts/install.sh` rewrites it in
   place.
3. `rex config check --json` — `errors` must be `null`. A Lua syntax error names
   the file and line.
4. `rex config reload`, then list them:

   ```sh
   rex actions --json | python3 -c 'import json,sys; print([a["name"] for a in json.load(sys.stdin)["actions"] if a["name"].startswith("browser_")])'
   ```

If `rex config reload` fails, the module file is already in place; fix the Lua
and reload again.

## An action behaves like an older version

Rex reads `~/.config/rex/rex_browser.lua`, the repo keeps the source in
`plugin/rex_browser.lua`. Copy or run `scripts/install.sh`, then
`rex config reload` — the server keeps the old module until reload. Confirm the
two files match with `cmp`.

## Open Here opens the wrong folder

The action anchors to the block that triggered it.

- From a terminal block, the **foreground process** cwd wins over the shell's, so
  an editor or `less` in that pane can report a different directory than the
  prompt shows.
- From a file browser block, a selected file opens its parent folder.
- `path=` bypasses resolution entirely: `rex do browser_open_pane path=/tmp --json`.

To see what the current block reports:

```sh
rex do -e '
local d = rex.session.describe_block{ block_id = rex.block_id }
local creator = d.block.flavor:match("^(.*)%.[^.]*$")
local p = rex.block.call(creator, "process", {})
return { fg = p.foreground and p.foreground.cwd,
         anc = (function() local t={} for _,a in ipairs(p.ancestors or {}) do t[#t+1]=a.cwd end return t end)() }
' --json
```

## Open Here says the server has no File Browser block

Rex 1.0.x (API revision 31) ships only the headless `com.superlogical.fs.fs`
flavor. The browser pane, `com.superlogical.fs.browser`, arrives with Rex
1.1.0. The plugin checks `block_creator.list` and raises a message instead of
sending a split the server would reject. Update the Rex server to 1.1.0 or
newer; `browser_reveal` works on 1.0.x.

## Reveal in Finder errors

- **"could not run `open` … needs macOS"** — `rex.exec` returned `nil`, so the
  program could not start. Reveal in Finder is macOS-only.
- **"this block runs on another host"** — the block's host differs from the
  server host, and `open -R` can only reveal local paths. Run it from a block on
  this machine, or pass a local `path=`.
- **Any other message** — it is `open`'s own stderr, passed through verbatim.
  The usual cause is a target that vanished between resolution and the call;
  re-run with an explicit existing `path=` to confirm.

## The palette action works but the CLI does not

The two are separate origins, and `rex.ui.pick`/`rex.ui.input` only work from the
first. This plugin uses no prompts, so both should return the same shape:
`{dir, block_id}` for Open Here, `{path, revealed}` for Reveal. If they differ,
the installed module is stale — reload.

## Install / uninstall

- `scripts/install.sh` is idempotent: a second run replaces the module and prints
  `init.lua already requires rex_browser`.
- `scripts/uninstall.sh` removes `rex_browser.lua` and the marked block, leaving
  other `require` lines alone. On an already-clean config it prints
  `nothing to uninstall` and exits 0.
- `REX_BROWSER_SKIP_RELOAD=1` skips `rex config reload`;
  `REX_CONFIG_DIR=/some/dir` targets another config directory.