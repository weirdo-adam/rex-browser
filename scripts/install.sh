#!/bin/sh
# Install the Rex Browser actions.
#
# From a clone:      scripts/install.sh
# From the network:  curl -fsSL https://raw.githubusercontent.com/weirdo-adam/rex-browser/master/scripts/install.sh | sh
#
# Environment:
#   REX_BROWSER_REPO       GitHub repo, default weirdo-adam/rex-browser
#   REX_BROWSER_VERSION    tag or branch to fetch, default master
#   REX_CONFIG_DIR         Rex config directory, default ${XDG_CONFIG_HOME:-~/.config}/rex
#   REX_BROWSER_SKIP_RELOAD  set to 1 to skip rex config check/reload
#
# It copies plugin/rex_browser.lua into the Rex config directory and adds a
# marked `require("rex_browser")` block to init.lua, leaving every other line
# alone.
set -eu

REPO="${REX_BROWSER_REPO:-weirdo-adam/rex-browser}"
VERSION="${REX_BROWSER_VERSION:-master}"

say() { printf '%s\n' "rex-browser: $*" >&2; }
die() { say "$*"; exit 1; }

CONFIG_DIR="${REX_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/rex}"
MARK_START='-- rex-browser: file browser actions (managed by scripts/install.sh)'
MARK_END='-- /rex-browser'
MODULE_NAME='rex_browser'

TMP=$(mktemp -d "${TMPDIR:-/tmp}/rex-browser-install.XXXXXX")
trap 'rm -rf "$TMP"' EXIT INT TERM

# From a clone, the module sits in ../plugin (or ./plugin next to the script).
# Otherwise fetch it from the same repo and revision as this script.
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd || true)
MODULE=''
if [ -n "${SCRIPT_DIR:-}" ]; then
  for candidate in "$SCRIPT_DIR/../plugin/$MODULE_NAME.lua" "$SCRIPT_DIR/plugin/$MODULE_NAME.lua"; do
    if [ -f "$candidate" ]; then MODULE="$candidate"; break; fi
  done
fi
if [ -z "$MODULE" ]; then
  command -v curl >/dev/null 2>&1 || die "required command not found: curl"
  MODULE="$TMP/$MODULE_NAME.lua"
  URL="https://raw.githubusercontent.com/$REPO/$VERSION/plugin/$MODULE_NAME.lua"
  say "downloading $URL"
  curl -fsSL "$URL" -o "$MODULE" || die "could not download $URL"
fi

mkdir -p "$CONFIG_DIR"
DEST="$CONFIG_DIR/$MODULE_NAME.lua"
cp "$MODULE" "$DEST"
say "installed $DEST"

# Put `require("rex_browser")` inside the marked block in init.lua, once.
INIT="$CONFIG_DIR/init.lua"
if [ -f "$INIT" ] && grep -q "require([\"']$MODULE_NAME[\"'])" "$INIT"; then
  say "init.lua already requires $MODULE_NAME"
  # Keep the opening marker in step with this script's wording.
  if grep -q '^-- rex-browser:' "$INIT" && ! grep -Fqx -e "$MARK_START" "$INIT"; then
    awk -v mark="$MARK_START" '/^-- rex-browser:/ { print mark; next } { print }' "$INIT" > "$INIT.tmp"
    mv "$INIT.tmp" "$INIT"
    say "updated the rex-browser marker in $INIT"
  fi
else
  if [ -f "$INIT" ] && [ -s "$INIT" ] && [ "$(tail -c 1 "$INIT" | wc -l | tr -d ' ')" = "0" ]; then
    printf '\n' >> "$INIT"
  fi
  {
    printf '%s\n' "$MARK_START"
    printf 'require("%s")\n' "$MODULE_NAME"
    printf '%s\n' "$MARK_END"
  } >> "$INIT"
  say "added require(\"$MODULE_NAME\") to $INIT"
fi

if [ "${REX_BROWSER_SKIP_RELOAD:-0}" = "1" ]; then
  exit 0
fi

if command -v rex >/dev/null 2>&1; then
  if rex config check >/dev/null 2>&1; then
    rex config reload >/dev/null 2>&1 || die "the files are in place, but 'rex config reload' failed"
    say "rex config reloaded"
  else
    say "the files are in place, but 'rex config check' reported problems:"
    rex config check >&2 || true
    die "fix the config, then run: rex config reload"
  fi
else
  say "note: rex is not on PATH; run 'rex config reload' when it is"
fi

say "done. In the Rex command palette: \"File Browser: Open Here\" and \"File Browser: Reveal in Finder\""
say "      (or: rex do browser_open_pane, rex do browser_reveal)"
