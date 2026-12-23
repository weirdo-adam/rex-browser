#!/bin/sh
# Remove the Rex Browser actions.
#
#   scripts/uninstall.sh
#   curl -fsSL https://raw.githubusercontent.com/weirdo-adam/rex-browser/master/scripts/uninstall.sh | sh
#
# Deletes rex_browser.lua from the Rex config directory and removes the marked
# `require("rex_browser")` block from init.lua, leaving everything else alone.
set -eu

say() { printf '%s\n' "rex-browser: $*" >&2; }

CONFIG_DIR="${REX_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/rex}"
MODULE="$CONFIG_DIR/rex_browser.lua"
INIT="$CONFIG_DIR/init.lua"

removed_any=0

if [ -f "$MODULE" ]; then
  rm -f "$MODULE"
  say "removed $MODULE"
  removed_any=1
fi

if [ -f "$INIT" ] && grep -q '^-- rex-browser' "$INIT"; then
  awk '
    /^-- rex-browser/ { skipping = 1; next }
    skipping && /^-- \/rex-browser[[:space:]]*$/ { skipping = 0; next }
    !skipping { print }
  ' "$INIT" > "$INIT.tmp"
  mv "$INIT.tmp" "$INIT"
  say "removed require(\"rex_browser\") from $INIT"
  removed_any=1
fi

if [ "$removed_any" = "0" ]; then
  say "nothing to uninstall: no rex-browser files in $CONFIG_DIR"
  exit 0
fi

if [ "${REX_BROWSER_SKIP_RELOAD:-0}" = "1" ]; then
  exit 0
fi
if command -v rex >/dev/null 2>&1; then
  rex config reload >/dev/null 2>&1 || say "the files are gone, but 'rex config reload' failed"
  say "rex config reloaded"
else
  say "note: rex is not on PATH; run 'rex config reload' when it is"
fi
