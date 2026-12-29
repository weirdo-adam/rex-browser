# Design

Two actions, each a thin call into a capability Rex already has. The plugin adds
path resolution and pane placement, nothing else.

## Anchor: the calling block

Rex has no single "current directory": each terminal pane can be somewhere
different, and a file browser pane has a folder plus a selection. Both actions
resolve their path from `ctx.block_id`:

| Block flavor | Where am I |
| --- | --- |
| `com.superlogical.terminal.*` | `process.foreground.cwd` → first `ancestors[].cwd` → OSC 7 `pwd` |
| `com.superlogical.fs.browser` | selected entry (if it still exists) → the browser's OSC 7 `pwd` |
| anything else | the home directory |

Resolution order, highest first:

1. `path=` / `value=` — `~/` and relative paths are expanded.
2. The block's own data, as in the table above.
3. The home directory.

## Rex version tolerance

The plugin runs on both Rex 1.0.x (API revision 31) and the 1.1.0 line:

- **`rex.fs` is optional.** When the global is missing (1.0.x) `home()` falls
  back to `$HOME`, and `exists`/`stat` fall back to `rex.exec{ "test", "-e"|"-d",
  path }` (`/bin/test` if `test` is not on PATH).
- **Block calls do not use `rex.block(id)`.** On 1.0.x `rex.block` is a table
  with only `call(creator, method, args)`; on newer servers it is a callable
  handle. `block_method` takes the creator from
  `describe_block.flavor` and uses `rex.block.call`, falling back to
  `rex.call("block.method", {session_id, block_id, method, args})`.
- **The File Browser flavor is checked first.** `browser_open_pane` reads
  `block_creator.list` and raises a clear message when
  `com.superlogical.fs.browser` is absent (Rex 1.0.x), instead of sending a
  split the server rejects with `block flavor not found`. If the list cannot
  be read it proceeds and lets the server answer.

A path that no longer exists walks up to the nearest ancestor that does (at most
64 levels), so a stale shell cwd never errors. A browser's `selected` list can
be stale — the entry was moved while the browser stayed on the old folder —
so `browser_selection` only returns a path that still exists; otherwise
`block_dir` falls back to the browser's `pwd`, the folder actually on screen.
`url_to_path` turns OSC 7 `file://host/path` into `/path` (the host part is
non-empty on macOS).

Resolution reads block-native state (`block:call("process"|"pwd"|"selected")`)
rather than running `pwd` locally.

## Action 1: File Browser: Open Here

`browser_open_pane` calls `session.new_split` with a `rex.layout.block` of
flavor `com.superlogical.fs.browser`, anchored to the calling block: horizontal,
after, ratio 0.4, focused, `options.working_dir = dir`, label `basename(dir)`.

`session.new_split` is used instead of `session.open_items` because `open_items`
opens a directory as `com.superlogical.viewer.file`; `new_split` is the only
call that yields a placed file-browser pane with a working directory.

Returns `{dir, block_id}`; on failure `error(msg, 0)`.

## Action 2: File Browser: Reveal in Finder

`browser_reveal` runs `rex.exec{ "open", "-R", target }`.

- `target` is the selected entry exactly (a file stays a file), else the block's
  directory, else home; `path=` wins when given.
- `open -R` reveals and selects in Finder without opening the file. It lives at
  `/usr/bin/open`, which is on the minimal PATH a GUI-launched process sees.
- `rex.exec` runs on the server host, so a block from another host is refused
  (`describe_block.host_id` vs `server.status.host_id`) rather than revealing a
  same-named path on the wrong disk.
- `rex.exec` returns `nil` for a missing program (macOS-only action) and
  `{ok=false, code, stderr}` for a failing `open`; both become `error(msg, 0)`.

## Deliberately not done

- **Open Terminal Here.** Rex's native split already covers opening a terminal.
  (A File Browser pane does not pass its folder to a native split, so a new
  shell starts in the session default, but that gap is too small to justify an
  action.)
- **Git diff / PR / MR actions.** They are a different domain, need external CLIs
  and logins, and would force a non-`File Browser:` title on a plugin whose
  actions all describe one directory. A separate plugin if ever needed.
- **Prompts.** `rex.ui.pick` only works in an app-origin action body, not from
  `rex do`. Keeping every action non-interactive makes palette and CLI behave
  identically, with no fallback branch.
- **In-palette browsing, copying, a headless fs block.** The original larger
  design. A Rex-native pane already browses and drags files; a parallel palette
  UI adds surface without adding capability.
- **A second module.** One file, copied flat into the Rex config dir.

## Verified Rex behaviour this relies on

- `rex.session.describe_block{block_id}` → `{block={flavor, host_id, …}, api={…}}`;
  the `rex.call("session.describe_block", …)` form returns `{}`.
- `rex.block` is callable on 1.1.0+ and a table with `call` on 1.0.x;
  `rex.block.call(creator, method, args)` only reaches a block of that creator's
  flavors.
- `rex.fs` does not exist on Rex 1.0.x (API revision 31); `rex.exec{ "test", … }`
  does, and is the fallback for `exists`/`stat`.
- `block_creator.list` returns `{creators=[{name, flavors=[{flavor, …}]}]}`;
  `com.superlogical.fs.browser` is absent on 1.0.x.
- `block:call("process", {})` → `{foreground={cwd=…}, ancestors={{cwd=…}, …}}`.
- `block:call("pwd", {})` → `{pwd="file://<host>/<path>"}` or `{}`.
- `block:call("selected", {})` → `{items={{kind, name, path, …}}}`.
- `session.new_split` accepts `layout = rex.layout.block{...}` and returns
  `{block_id, split_ids}` (or `block_ids`).
- `rex.exec{argv…}` → `{ok, code, stdout, stderr}`; `nil` if not executable.
- `os.execute` is disabled in Rex Lua (`rex.exec` is the replacement).
- `package.path` is empty inside actions; `require` resolves from the config dir.