# Design

Three actions, each a direct call into a capability Rex already has. The plugin
adds **finding the right path** and **putting the result where you are looking**
— nothing else.

## Anchor: the calling block, not a global cwd

Rex has no single "current directory": every terminal pane can be somewhere
different, and a file browser pane has a folder plus a selection. So both
actions resolve their path from `ctx.block_id`:

| Block flavor | "Where am I" |
| --- | --- |
| `com.superlogical.terminal.*` | `process.foreground.cwd` → first `ancestors[].cwd` → OSC 7 `pwd` |
| `com.superlogical.fs.browser` | the selected entry (if it still exists) → the browser's own OSC 7 `pwd` |
| anything else | `rex.fs.home_dir()` |

`path=` / `value=` overrides everything, expands `~/` and relative paths, and
is validated. A path that no longer exists walks up to the nearest ancestor
that does (`existing_path`, `resolve_dir`) — a stale shell cwd never errors.

A file browser's `selected` list can be stale (the entry was moved or renamed
while the browser stayed parked on the old folder). `browser_selection` only
returns an item whose path still exists, otherwise `block_dir` falls back to the
browser's own `pwd` (its OSC 7 report) — the folder actually on screen —
instead of walking up from a dead path. `url_to_path` turns
`file://host/path` into `/path`.

Resolution reads block-native state (`block:call("process"|"pwd"|"selected")`)
rather than running `pwd` locally, so the same code keeps working when a block
lives on another host.

## Action 1 and 2: File Browser: Open Here / Open Terminal Here

Both call `session.new_split` with a `rex.layout.block` anchored to the calling
block: horizontal, after, ratio 0.4, focused. Only the flavor and its option
differ — `split_pane(ctx, flavor, label, options)` does the work:

| Action | Flavor | Option |
| --- | --- | --- |
| `browser_open_pane` | `com.superlogical.fs.browser` | `working_dir = dir` |
| `browser_open_terminal` | `com.superlogical.terminal.shell` | `cwd = dir` |

Why `new_split` and not `session.open_items`: `open_items` opens a directory as
`com.superlogical.viewer.file`. `new_split` is the only call that yields a
placed file-browser pane with a working directory.

Why a terminal action at all: the native split (`pane.split`) inherits the
focused **terminal's** cwd, but from a File Browser pane it starts in the
session default (verified: browser showing `/tmp`, native split →
`/Users/<user>`). Passing `options.cwd` makes the new shell start where the
browser is looking (verified: `foreground.cwd == /private/tmp`, zsh). From a
terminal block the action degrades to a plain split, which is harmless.

Both return `{dir, block_id}`; on failure `error(msg, 0)`.

## Action 3: File Browser: Reveal in Finder

`browser_reveal` runs `rex.exec{ "open", "-R", target }`.

- `target` is the selected entry exactly (a file stays a file), else the block's
  directory, else home; `path=` wins when given.
- `open -R` reveals and selects in Finder without opening the file. It lives at
  `/usr/bin/open`, so the short PATH a GUI-launched process sees is enough.
- `rex.exec` runs on the **server host**, so a block from another host is
  refused (`describe_block.host_id` vs `server.status.host_id`) rather than
  revealing a same-named path on the wrong disk.
- `rex.exec` returns `nil` for a missing program (macOS-only action, non-macOS
  hosts) and `{ok=false, code, stderr}` for a failing `open`; both become
  `error(msg, 0)`.

## Deliberately not done

- **No prompts.** `rex.ui.pick` only works in an app-origin action body, not
  from `rex do`. Keeping every action non-interactive means palette and CLI
  behave the same, and no half-working fallback branch is needed.
- **No in-palette browsing / copying / headless fs block.** Those were the
  original larger design; a Rex-native pane already browses and drags files, so
  a parallel palette UI adds surface without adding capability.
- **No diff / PR / MR actions here.** They need a login shell for
  `gh`/`glab` and belong on the block's host; if added, they should follow that
  rule rather than assuming a local GUI PATH.
- **No second module.** One file, copied flat into the Rex config dir.

## Verified Rex behaviour this relies on

- `rex.session.describe_block{block_id}` → `{block={flavor, host_id, …}, api={…}}`;
  the plain `rex.call("session.describe_block", …)` form returns `{}`.
- `block:call("process", {})` → `{foreground={cwd=…}, ancestors={{cwd=…}, …}}`.
- `block:call("pwd", {})` → `{pwd="file://<host>/<path>"}` or `{}`; the host part
  is not empty on macOS (e.g. `file://MacBook-Pro.local/tmp`), so strip it
  rather than only the `file://` prefix.
- `block:call("selected", {})` → `{items={{kind, name, path, …}}}`.
- `session.new_split` accepts `layout = rex.layout.block{...}` and returns
  `{block_id, split_ids}` (or `block_ids`).
- Shell flavor options key for the start directory is `cwd` (not `working_dir`).
- `rex.exec{argv…}` → `{ok, code, stdout, stderr}`; `nil` if not executable.
- `os.execute` is disabled in Rex Lua (`rex.exec` is the replacement).
- `package.path` is empty inside actions; `require` resolves from the config dir.
