# AGENTS.md

Notes for anyone (human or agent) working on this repo.

## What this is

A pure-Lua Rex plugin: two actions, thin wrappers over capabilities Rex already
has, for the directory the calling block is working in.

- **File Browser: Open Here** — split a `com.superlogical.fs.browser` pane.
- **File Browser: Reveal in Finder** — run `open -R` on the path.

No binaries, no UI of its own, one module (`plugin/rex_browser.lua`) copied to
`~/.config/rex/rex_browser.lua` and pulled in by a marked `require` block in
`init.lua`.

## Layout

| Path | Role |
| --- | --- |
| `plugin/rex_browser.lua` | The whole plugin: helpers + two `rex.action` definitions |
| `scripts/install.sh` | Copy the module, patch `init.lua` (marked block), reload |
| `scripts/uninstall.sh` | Remove the module and the marked block, reload |
| `scripts/check.sh` | Shell syntax, then Lua loads under a scratch config |
| `docs/design.md` | Why it is built this way, path resolution, verified Rex facts |
| `docs/troubleshooting.md` | Symptom-first failures |
| `.github/workflows/ci.yml` | `check.sh --shell` on Linux, full check on macOS if `rex` exists |

`plugin/rex_browser.lua` is the only thing installed and references nothing
outside the Rex Lua API — no second module, no bundled library, no binary.

## Install layout facts

- Rex resolves `require("rex_browser")` in the config directory itself
  (`~/.config/rex`), not a subfolder. The module is therefore copied flat while
  the repo keeps it under `plugin/`.
- `package.path` inside a Rex action is empty, so there is nothing to extend.
- `init.lua` markers are `-- rex-browser: …` and `-- /rex-browser`. install
  writes them, uninstall removes everything from a line matching `^-- rex-browser`
  to the closing marker, and must leave hand-written lines untouched. The opening
  marker text lives in `MARK_START`; on an existing install, install rewrites
  just that line when it differs, so changing the wording reaches old configs
  without duplicating the `require`.
- Install is idempotent (second run replaces the module, no duplicate `require`);
  uninstall is safe on a clean config (`nothing to uninstall`, exit 0).

## Conventions

- **No prompts.** `rex.ui.pick` / `rex.ui.input` only work directly in an action
  body and only from an app origin (palette/key); never wrap them in `pcall` or
  `rex.invoke`, and from the CLI they return `nil, "unsupported"`. Every action
  must work from `rex do` as well as the palette, so keep them out.
- **No `os.execute`** (disabled in Rex). Use `rex.exec{ "prog", "arg", … }`
  (synchronous, `{ok, code, stdout, stderr}`, `nil` if the program cannot
  start), or start a tab with `rex.session.new_window` / `rex.layout.block`.
- **Path resolution prefers block-native data over local disk**: terminal
  `process.foreground.cwd` → `ancestors[].cwd` → OSC 7 `pwd` → browser
  `selected` (only if the path still exists) → browser `pwd` → home. This is
  what makes an action land on the right folder when several shells are open.
- **Always validate and walk up.** `rex.fs.stat`/`exists` (or the
  `rex.exec{ "test", "-e"|"-d" }` fallback on Rex 1.0.x) return `nil`/`false`
  for missing paths; `existing_path`/`resolve_dir` walk up to the nearest
  existing ancestor.
- **Never call `rex.block(id)`.** On Rex 1.0.x `rex.block` is a table with only
  `call(creator, method, args)`; on 1.1.0+ it is a callable handle. Use the
  plugin's `block_method(block_id, method, args)` helper, which takes the
  creator from `describe_block.flavor` and falls back to `block.method`.
- **Check the server before splitting.** `browser_open_pane` reads
  `block_creator.list` and raises a clear message when
  `com.superlogical.fs.browser` is missing (Rex 1.0.x, API revision 31).
- **Reveal in Finder is macOS- and local-only.** It runs `open -R` through
  `rex.exec` on the server host. Compare `describe_block.host_id` with
  `server.status.host_id` and refuse remote blocks.
- **Stay inside the plugin's domain.** Do not add actions Rex already covers
  (an Open Terminal Here action was rejected for that reason) or actions from
  another domain (git diff, PR/MR diffs). Keep the list to directory-location
  actions.
- **Actions return data, errors are `error(msg, 0)`.** Return what happened
  (`{dir, block_id}` / `{path, revealed}`) and raise a message a user can act on.
  No notifications — that convention belongs to `rex-board`.
- **No new UI tech.** Only the documented Rex Lua API; no `watch`/`events`/
  server plugins.
- **Naming.** Category `Rex Browser`; titles start with `File Browser:`; action
  names start with `browser_`; module `rex_browser`. This avoids the official
  `com.superlogical.fs.*` namespace.
- **`keywords` is a space-separated string**, never a Lua table — a table makes
  `rex config reload` fail and silently drops the actions.

## Verified Rex facts (measured, not guessed)

- Flavors: `com.superlogical.fs.browser` (browser pane),
  `com.superlogical.fs.fs` (headless), `com.superlogical.terminal.shell`,
  `com.superlogical.viewer.file`.
- `session.new_split` with `{session_id, anchor_id, direction, side, ratio,
  focus, layout = rex.layout.block{flavor, label, options={working_dir=…}}}` is
  the way to open a placed pane. `session.open_items` opens directories as
  `com.superlogical.viewer.file`, so it is not used.
- `rex.session.describe_block{block_id}` → `{block={flavor, host_id, …}, api=…}`;
  `rex.call("session.describe_block", …)` returns `{}` — use the `rex.session`
  form (`flavor_of` does).
- `rex.block` is a table with only `call(creator, method, args)` on 1.0.x
  (`rex.block(id)` raises "attempt to call a non-function object"); a callable
  handle on 1.1.0+. `rex.fs` does not exist on 1.0.x.
- `block_creator.list` → `{creators=[{name, flavors=[{flavor, …}]}]}`;
  `com.superlogical.fs.browser` is absent on 1.0.x, present on 1.1.0+.
- Terminal blocks: `block.call(creator, "process", {})` gives
  `foreground.cwd` and `ancestors[].cwd`; `pwd` may report `{}` or a `file://`
  URL.
- Browser blocks: `block:call("selected", {})` gives `{items={{kind, name, path,
  size, mime, modified_at}}}`; `block:call("pwd", {})` can be `{}` until the
  program reports a directory, otherwise `file://<host>/<path>` (host part
  non-empty on macOS). A selection can point at a path that no longer exists;
  `browser_selection` ignores those.
- `server.status` carries `host_id`; `block.host_id` comes from `describe_block`.
- `rex.exec{…}` → `{ok, code, stdout, stderr}`, or `nil` if the program does not
  exist. `open` is at `/usr/bin/open`, on the minimal PATH a GUI-launched
  process sees.
- `rex.session` is metatable-backed: `pairs(rex.session)` yields nothing.
- The native split of a File Browser pane does not inherit the browser's folder
  (the new shell starts in the session default); a shell block's start directory
  comes from `options.cwd`, a browser's from `options.working_dir`.
- `session.new_split` has no host parameter (only `session.new_block` does), so
  a split pane always runs on the server host.

## Traps

- **`rex config check` takes a path argument** (`rex config check <init.lua>`)
  and reads modules from that file's directory, not from `REX_CONFIG_DIR` or the
  cwd. `scripts/check.sh` copies the module into a scratch dir for this reason.
- **Don't leave test artifacts in the user's Rex state.** Close every
  block/split/session a manual test creates (`rex block close <block_id>`), check
  `rex block ls --json` afterwards, and remove temp dirs under `/tmp`.
- **`rex config reload` reports a generation number.** Reload before trusting
  `rex do browser_*`.
- **The module is copied at install time.** Editing
  `~/.config/rex/rex_browser.lua` by hand makes it drift; edit
  `plugin/rex_browser.lua`, run `scripts/install.sh`, and `cmp` before
  committing.
- **`install.sh` from the network** fetches `plugin/rex_browser.lua` from the
  same repo and revision as the script; if the module moves, update
  `MODULE_NAME` handling in `scripts/install.sh`. `REX_BROWSER_VERSION` defaults
  to `master`; a release tag only works after such a tag exists.

## Checks before committing

1. `scripts/check.sh` — shell syntax (+shellcheck) and the module loads with both
   actions registered in a scratch config.
2. `cmp ~/.config/rex/rex_browser.lua plugin/rex_browser.lua`.
3. In a scratch config dir (`REX_CONFIG_DIR=/tmp/… scripts/install.sh`): install
   twice (idempotent), uninstall twice (second says nothing to uninstall, exit
   0), and `init.lua` keeps hand-written lines.
4. Live: `rex config reload`, then `rex do browser_open_pane path=/tmp --json`
   and `rex do browser_reveal path=/tmp --json`; close any block/split created.
5. `git diff` has no `/Users/…` home paths, tokens, or temp dirs.