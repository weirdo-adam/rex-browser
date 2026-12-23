# AGENTS.md

Notes for anyone (human or agent) working on this repo.

## What this is

A pure-Lua Rex plugin. Three actions, thin wrappers over capabilities Rex
already has, for the directory the calling block is working in:

- **File Browser: Open Here** — split a `com.superlogical.fs.browser` pane.
- **File Browser: Open Terminal Here** — split a
  `com.superlogical.terminal.shell` pane in that directory.
- **File Browser: Reveal in Finder** — run `open -R` on the path.

No binaries, no UI of its own, one module (`plugin/rex_browser.lua`) copied to
`~/.config/rex/rex_browser.lua` and pulled in by a marked `require` block in
`init.lua`.

## Layout

| Path | Role |
| --- | --- |
| `plugin/rex_browser.lua` | The whole plugin: helpers + the three `rex.action` definitions |
| `scripts/install.sh` | Copy the module, patch `init.lua` (marked block), `rex config reload` |
| `scripts/uninstall.sh` | Remove the module and the marked block, reload |
| `scripts/check.sh` | Local checks: shell syntax, then Lua loads under a scratch config |
| `docs/design.md` | Why it is built this way, path resolution, verified Rex facts |
| `docs/troubleshooting.md` | Common failures and how to see what the action sees |
| `.github/workflows/ci.yml` | Runs `scripts/check.sh --shell` on push/PR |

`plugin/rex_browser.lua` is the only thing installed, and it references nothing
outside the Rex Lua API — do not add a second module, a bundled library, or a
binary.

## Install layout facts

- Rex looks for modules in the config directory itself (`~/.config/rex`), not in
  a subfolder: `require("rex_browser")` resolves to
  `~/.config/rex/rex_browser.lua`. That is why the module is copied flat while
  the repo keeps it under `plugin/`.
- `package.path` inside a Rex action is empty, so `require` resolves relative to
  the config dir only; there is no `package.path` to extend.
- The init.lua markers are `-- rex-browser: …` and `-- /rex-browser`. install
  writes them, uninstall removes everything between them. Both must stay in
  sync by wording (`scripts/uninstall.sh` matches the prefix `^-- rex-browser`),
  and uninstall must leave hand-written lines untouched.
- Install must be idempotent: a second run replaces the module but does not add
  a second `require` line. Uninstall must be safe on an already-clean config
  (prints "nothing to uninstall", exit 0).

## Conventions

- **`rex.ui.pick` / `rex.ui.input` may only be called directly in an action body,
  and only from an app origin (palette/key).** Never wrap them in `pcall` or
  `rex.invoke` — the action then yields `unsupported`. From the CLI (`rex do`,
  origin `api`/`cli`) prompts return `nil, "unsupported"`. This plugin does not
  use prompts at all; keep it that way, since every action must work from the
  CLI as well as the palette.
- **No `os.execute`.** It is disabled ("os.execute is not available in Rex").
  Run commands with `rex.exec{ "prog", "arg", … }` (synchronous; returns
  `{ok, code, stdout, stderr}`), or by starting a tab through
  `rex.session.new_window` / `rex.layout.block`. `rex.exec` returns `nil` when
  the program cannot be started.
- **Path resolution prefers block-native data over local disk.** Read the
  terminal's `process.foreground.cwd` first, then `ancestors[].cwd`, then the
  OSC 7 `pwd`, then a browser's `selected` item (only if it still exists, else
  the browser's `pwd`); only then fall back to `rex.fs.home_dir()`. This is what
  makes the same code work when blocks live on another host (a v2 concern) and
  what makes the action land on the *right* folder when several shells are open.
- **Always validate and walk up.** `rex.fs.stat`/`exists` return `nil`/`false`
  for missing paths. `existing_path`/`resolve_dir` walk up to the nearest
  existing ancestor so a stale cwd never errors.
- **Reveal in Finder is macOS- and local-only.** It runs `open -R` through
  `rex.exec` on the server host. Compare `describe_block.host_id` with
  `server.status.host_id` and refuse remote blocks instead of revealing a path
  that is not on this disk.
- **Terminal panes take `options.cwd`, browser panes take
  `options.working_dir`.** Both are passed to `session.new_split` via
  `split_pane`; do not assume one key works for both flavors. The native split
  does not inherit a file browser's folder (it falls back to the session
  default), which is the whole reason `browser_open_terminal` exists.
- **Actions return data, errors are `error(msg, 0)`.** Return a table describing
  what happened (`{dir, block_id}` / `{path, revealed}`); raise with a message a
  user can act on. No prompts, no notifications — that convention belongs to
  `rex-board`.
- **No new UI tech.** Only the documented Rex Lua API. Do not reach for
  `watch`/`events`/server plugins.
- **Categories, names, titles.** Category is always `Rex Browser`; palette titles
  start with `File Browser:`; action names start with `browser_`; the Lua file
  and module are `rex_browser`. This avoids the official
  `com.superlogical.fs.*` namespace.
- **`keywords` is a space-separated string**, never a Lua array. A table there
  makes `rex config reload` fail and silently drops the actions.

## Verified Rex facts (measured, not guessed)

- Browser flavor: `com.superlogical.fs.browser`; headless: `com.superlogical.fs.fs`.
- `session.new_split` with `{session_id, anchor_id, direction, side, ratio,
  focus, layout = rex.layout.block{flavor, label, options={working_dir=…}}}` is
  the way to open a placed pane. `session.open_items` opens directories as
  `com.superlogical.viewer.file`, so it is not used for panes.
- A shell block's start directory comes from `options.cwd`; `options.working_dir`
  is the browser flavor's key. Verified: shell with `cwd="/tmp"` reports
  `foreground.cwd == "/private/tmp"`.
- A native `pane.split` from a file browser pane does **not** inherit the folder
  the browser shows (it starts in the session default).
- `rex.session.describe_block{block_id}` returns `{block = {flavor, host_id,
  label, placement, …}, api = …}`. `rex.call("session.describe_block", …)`
  returns `{}` — always use the `rex.session` form (`flavor_of` does).
- Terminal blocks: `block:call("process", {})` gives `foreground.cwd` and
  `ancestors[].cwd`; `block:call("pwd", {})` may report a `file://` URL or `{}`.
- Browser blocks: `block:call("selected", {})` gives `{items = {{kind, name,
  path, size, mime, modified_at}}}`; `block:call("pwd", {})` can be `{}` until
  the program reports a directory, otherwise `file://<host>/<path>` (host part
  non-empty on macOS — strip it, don't just drop the `file://` prefix). A
  browser's selection can be stale (points at a path that no longer exists);
  `browser_selection` ignores those so `block_dir` falls back to the browser's
  `pwd`.
- `server.status` carries `host_id`; `block.host_id` comes from
  `describe_block`.
- `rex.exec{…}` returns `{ok, code, stdout, stderr}`, or `nil` if the program
  does not exist. `open` lives at `/usr/bin/open`, so it is on the minimal
  `/usr/bin:/bin:/usr/sbin:/sbin` PATH a GUI-launched process sees.
- `os.execute` is disabled in Rex Lua. `rex.session` is metatable-backed:
  `pairs(rex.session)` yields nothing.

## Traps

- **`rex config check` takes a path argument** (`rex config check <init.lua>`)
  and reads modules from the directory containing that file, not from
  `REX_CONFIG_DIR` or the current directory. `scripts/check.sh` copies the module
  into a scratch dir for exactly this reason.
- **Don't leave test artifacts in the user's Rex state.** Any block/split/session
  a manual test creates must be closed (`rex block close <block_id>`), and check
  `rex block ls --json` afterwards. Temp dirs under `/tmp` get removed too.
- **`rex config reload` reports a generation number.** After editing the module,
  reload before trusting `rex do browser_*`: the server keeps the old module
  loaded until then.
- **The module is copied at install time.** Editing `~/.config/rex/rex_browser.lua`
  by hand makes it drift from the repo; edit `plugin/rex_browser.lua`, then run
  `scripts/install.sh` (or copy it) and reload. `cmp` the two before committing.
- **`install.sh` from the network** fetches `plugin/rex_browser.lua` from the
  same repo+tier as the script; if you move the module again, update
  `LOCAL_MODULE` and `URL` in `scripts/install.sh` together.
- **`REX_BROWSER_VERSION` defaults to `master`.** A release tag only works after
  a `v*` tag exists containing `plugin/rex_browser.lua`.

## Checks before committing

1. `scripts/check.sh` — shell syntax (+shellcheck when installed) and the Lua
   module loads with all three actions registered in a scratch config.
2. `cmp ~/.config/rex/rex_browser.lua plugin/rex_browser.lua` — installed copy
   matches the repo.
3. Manual, in a scratch config dir (`REX_CONFIG_DIR=/tmp/… scripts/install.sh`):
   install twice (idempotent), `uninstall` twice (second says nothing to
   uninstall, exit 0), and init.lua keeps hand-written lines.
4. Live: `rex config reload`, then `rex do browser_open_pane path=/tmp --json`,
   `rex do browser_open_terminal path=/tmp --json` and
   `rex do browser_reveal path=/tmp --json`; close any block/split the test
   created.
5. `git diff` has no `/Users/…` home paths, tokens, or temp dirs.
