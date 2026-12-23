#!/bin/sh
# Local checks for rex-browser. Run from anywhere; it finds the repo root itself.
#
#   scripts/check.sh          shell syntax + Lua loads under a scratch config
#   scripts/check.sh --shell  only the shell scripts (no rex needed)
#
# The Lua check builds a throwaway config dir, so it never touches or reloads
# the user's ~/.config/rex.
set -eu

say() { printf '%s\n' "check: $*" >&2; }
die() { say "$*"; exit 1; }

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

for s in scripts/*.sh; do
  sh -n "$s" || die "shell syntax error in $s"
  if command -v shellcheck >/dev/null 2>&1; then
    shellcheck -s sh "$s" || die "shellcheck failed on $s"
  fi
done
say "shell scripts ok"

if [ "${1:-}" = "--shell" ]; then exit 0; fi

command -v rex >/dev/null 2>&1 || die "rex is not on PATH; run with --shell to skip the Lua check"

SCRATCH=$(mktemp -d "${TMPDIR:-/tmp}/rex-browser-check.XXXXXX")
trap 'rm -rf "$SCRATCH"' EXIT INT TERM

cp plugin/rex_browser.lua "$SCRATCH/"
printf 'require("rex_browser")\n' > "$SCRATCH/init.lua"

if ! rex config check "$SCRATCH/init.lua" --json > "$SCRATCH/check.json" 2> "$SCRATCH/check.err"; then
  cat "$SCRATCH/check.err" >&2
  die "rex config check failed to run"
fi

python3 - "$SCRATCH/check.json" <<'PY' || die "config check reported errors or missing actions"
import json, sys
raw = open(sys.argv[1]).read().strip()
d = json.loads(raw) if raw else {}
errs = d.get("errors") or []
if errs:
    print("errors:", errs, file=sys.stderr)
    sys.exit(1)
names = sorted(a["name"] for a in d.get("actions", []) if a["name"].startswith("browser_"))
want = ["browser_open_pane", "browser_open_terminal", "browser_reveal"]
missing = [w for w in want if w not in names]
if missing:
    print("missing actions:", missing, file=sys.stderr)
    sys.exit(1)
print("actions:", ", ".join(names), file=sys.stderr)
PY

say "lua module ok"
say "all checks passed"
